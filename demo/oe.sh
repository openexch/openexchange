#!/bin/bash
# SPDX-License-Identifier: Apache-2.0
# Starts one process of the local demo: oe.sh <role> [member]. Every process shares one network namespace,
# so members sit on 127.0.0.1 and differ by port (base + 100 x member). Settings here are for a laptop, not production.
set -euo pipefail
role=$1
n=${2:-0}
H=127.0.0.1
K=/keys/keys.env
wait_for() { until [ -e "/keys/$1" ]; do sleep 0.5; done; }

if [ "$role" = keys ]; then
    [ -e "$K" ] && exit 0
    hex() { od -An -tx1 -N32 /dev/urandom | tr -d ' \n'; }
    core="" me=""
    add() { # variable, cluster table, key id, class
        local secret; secret=$(hex)
        echo "$1=$3:$4:$secret"
        printf -v "$2" '%s' "${!2:+${!2};}$3:$4:$secret::users=*"
    }
    {
        for i in 0 1 2; do add "K_CORE_$i" core $((61 + i)) REPLICA; add "K_ME_$i" me $((141 + i)) REPLICA; done
        add K_CORE_ADMIN core 12 ADMIN; add K_CORE_TOOL core 13 TOOL
        add K_CORE_FWD core 21 FORWARDER; add K_CORE_BRIDGE core 31 BRIDGE
        add K_CORE_GW core 51 GATEWAY; add K_CORE_STREAM core 53 GATEWAY
        add K_CORE_TREASURY core 55 TREASURY; add K_CORE_HIST core 57 GATEWAY
        add K_ME_ADMIN me 112 ADMIN; add K_ME_FWD me 121 FORWARDER
        add K_ME_BRIDGE me 151 GATEWAY; add K_ME_MD me 131 GATEWAY
        echo "K_CORE_TABLE='$core'"
        echo "K_ME_TABLE='$me'"
    } > "$K.new"
    for u in $(seq 900001 900050) 900999; do echo "$(hex):$u"; done > /keys/sim-keys
    (. "$K.new"; printf %s "$K_CORE_HIST" > /keys/history-key)
    echo unused > /keys/pg-password
    mv "$K.new" "$K"
    exit 0
fi

. "$K"
CORE_IN="0=$H:9302,1=$H:9402,2=$H:9502"
ME_IN="0=$H:9002,1=$H:9102,2=$H:9202"
CORE_HTTP="0=$H:9306,1=$H:9406,2=$H:9506"
ME_HTTP="0=$H:9006,1=$H:9106,2=$H:9206"
ME_JOURNAL="$H:9010,$H:9110,$H:9210"
CORE_ARCHIVE="$H:9301,$H:9401,$H:9501"
CH='term-length=4m|mtu=8192'
export CLUSTER_PORT_STRIDE=100

java_flags=(-XX:+UseZGC -XX:+ZGenerational -XX:+PerfDisableSharedMem -Xms256m "-Xmx${JAVA_HEAP:-512m}"
    --add-opens java.base/jdk.internal.misc=ALL-UNNAMED --add-opens java.base/sun.nio.ch=ALL-UNNAMED
    --add-opens java.base/java.util.zip=ALL-UNNAMED)

# A member answers /health on a CPU of its own: reserve the first core (and its hyper-thread) for that, the JVM gets the rest.
split_cpus() {
    local allowed siblings part c
    declare -A left
    expand() { for part in ${1//,/ }; do for ((c = ${part%-*}; c <= ${part#*-}; c++)); do echo "$c"; done; done; }
    allowed=$(awk '/^Cpus_allowed_list:/ {print $2}' /proc/self/status)
    HTTP_CPU=${allowed%%[,-]*}
    siblings=$(cat "/sys/devices/system/cpu/cpu$HTTP_CPU/topology/thread_siblings_list" 2>/dev/null || echo "$HTTP_CPU")
    for c in $(expand "$allowed"); do left[$c]=1; done
    for c in $(expand "$siblings"); do unset "left[$c]"; done
    JVM_CPUS=$(printf '%s\n' "${!left[@]}" | sort -n | paste -sd,)
    [ -n "$JVM_CPUS" ] || { echo "oe.sh: the demo needs at least two CPU cores" >&2; exit 78; }
}
run_member() {
    split_cpus
    export NODE_HTTP_CPU_SET=$HTTP_CPU
    exec taskset -c "$JVM_CPUS" java "${java_flags[@]}" -jar "$@"
}

process_env() {
    export ENGINE_SHUTDOWN_TIMEOUT_MS=4000 ENGINE_FATAL_EXIT_GRACE_MS=5000 TRANSPORT_EXTERNAL_DRIVER_TIMEOUT_MS=30000
}
member_env() {
    process_env
    export CLUSTER_NODE=$n CLUSTER_ADDRESSES=$H,$H,$H BASE_DIR=/state/cluster CLUSTER_TIME_UNIT=us \
        TRANSPORT_DRIVER_MODE=embedded TRANSPORT_IDLE_MODE=sleep TRANSPORT_LOG_TERM_LENGTH=8m \
        TRANSPORT_TERM_LENGTH=1m TRANSPORT_SNAPSHOT_TERM_LENGTH=1m \
        ARCHIVE_FILE_SYNC_LEVEL=0 ARCHIVE_HOST_RESTART_VERIFY=recent ARCHIVE_HOST_RESTART_MIN_SEGMENTS=2 \
        ARCHIVE_EVIDENCE_MAX_BYTES=268435456 \
        ENGINE_QUORUM_WAIT_MS=120000 ENGINE_REJOIN_WAIT_MS=60000 ENGINE_REJOIN_PEER_WINDOW_MS=10000 \
        ENGINE_LEADER_ELECT_WAIT_MS=300000 ENGINE_REJOIN_PROBE_TERM_LENGTH=65536 ENGINE_REJOIN_PROBE_STREAM_ID=4306 \
        ENGINE_CATCHUP_REFUSALS=3 ENGINE_CATCHUP_REFUSAL_WAIT_MS=30000 \
        RETENTION_FLOOR=apply RETENTION_MEMBER_WAIT_MS=1800000 RETENTION_MEMBER_WAIT_BYTES=2147483648 \
        RETENTION_PROBE_TIMEOUT_MS=5000 RETENTION_RECHECK_MAX_MS=60000 RETENTION_OFFBOX=off \
        RETENTION_OFFBOX_ALARM_BYTES=2147483648 RETENTION_OFFBOX_STALE_MS=3600000 \
        JOURNAL_RETENTION_POLL_MS=60000 JOURNAL_RETENTION_PASS_TIMEOUT_MS=10000 \
        JOURNAL_RETENTION_ALARM_BYTES=2147483648 JOURNAL_RETENTION_STALE_MS=3600000
}

case "$role" in
match)
    member_env
    v=K_ME_$n
    export CLUSTER_PORT_BASE=9000 ME_AUTH_KEYS=$K_ME_TABLE ME_AUTH_CREDENTIAL=${!v} \
        SETTLEMENT_JOURNAL_ENABLED=true SETTLEMENT_JOURNAL_DIR=/state/journal SETTLEMENT_JOURNAL_ARCHIVE_BIND=$H \
        SETTLEMENT_JOURNAL_READER_KEY_IDS=131,151 \
        JOURNAL_RETENTION_SETTLEMENT=off JOURNAL_RETENTION_REQUIRED_READERS_SETTLEMENT=ct-bridge,oe-marketdata
    run_member /oe/match-cluster.jar
    ;;
core)
    member_env
    v=K_CORE_$n
    export CLUSTER_PORT_BASE=9300 AERON_DIR=/dev/shm/aeron-core CORE_AUTH_KEYS=$K_CORE_TABLE CORE_AUTH_CREDENTIAL=${!v} \
        CORE_ARCHIVE_REPLAY_PROBE_STREAM=4302 \
        TRANSPORT_LOG_RCV_WINDOW=128k TRANSPORT_LOG_SO_RCVBUF=128k TRANSPORT_LOG_SO_SNDBUF=128k \
        TRANSPORT_DRIVER_CLIENT_LIVENESS_MS=5000 TRANSPORT_DRIVER_PUBLICATION_UNBLOCK_MS=10000 \
        JOURNAL_RETENTION_MONEY=off JOURNAL_RETENTION_ORDER=off \
        JOURNAL_RETENTION_REQUIRED_READERS_MONEY=money-projector JOURNAL_RETENTION_REQUIRED_READERS_ORDER=oe-projector
    run_member /oe/core-cluster.jar member
    ;;
genesis)
    [ -e /keys/ready ] && exit 0
    export GENESIS_DRIVER_MODE=embedded GENESIS_DRIVER_DIR=/dev/shm GENESIS_CORE_INGRESS=$CORE_IN GENESIS_ME_INGRESS=$ME_IN \
        GENESIS_CORE_NODE_ENDPOINTS=$CORE_HTTP GENESIS_ME_NODE_ENDPOINTS=$ME_HTTP \
        GENESIS_RESPONSE_CHANNEL="aeron:udp?endpoint=$H:0" GENESIS_CORE_ADMIN_CREDENTIAL=$K_CORE_ADMIN \
        GENESIS_CORE_TOOL_CREDENTIAL=$K_CORE_TOOL GENESIS_ME_ADMIN_CREDENTIAL=$K_ME_ADMIN \
        GENESIS_ACTIVATION_RECORD=/keys/activation.json
    unset CLUSTER_PORT_STRIDE
    phase() { echo "== $1"; /oe/ct-genesis "$1" /oe/genesis.json; }
    # An interrupted start continues at the phase it had not finished.
    step() { [ -e "/keys/done-$1" ] || { phase "$1"; touch "/keys/done-$1"; }; }
    step me_genesis
    step arm_money_journal
    touch /keys/armed
    step core_genesis
    step configure_risk
    step fund
    step verify_funded
    touch /keys/funded
    step activate
    touch /keys/ready
    ;;
money-projector)
    wait_for armed
    process_env
    unset CLUSTER_PORT_STRIDE
    export PROJECTOR_POSTGRES_URL=jdbc:postgresql://$H:5432/money PROJECTOR_POSTGRES_USER=core \
        PROJECTOR_CORE_JOURNAL_ARCHIVES=$CORE_ARCHIVE PROJECTOR_CORE_ARCHIVE_CONTROL_STREAM_ID=10 \
        PROJECTOR_LOCAL_HOST=$H PROJECTOR_METRICS_PORT=9601 PROJECTOR_DRIVER_MODE=embedded PROJECTOR_IDLE_MODE=sleep
    exec java "${java_flags[@]}" -jar /oe/core-projector.jar
    ;;
bridge)
    wait_for armed
    export BRIDGE_ME_JOURNAL_ARCHIVES=$ME_JOURNAL BRIDGE_JOURNAL_CONTROL_STREAM=4010 BRIDGE_JOURNAL_STREAM=4001 \
        BRIDGE_JOURNAL_CHANNEL=aeron:ipc BRIDGE_REPLAY_STREAM=4012 BRIDGE_JOURNAL_MTU=1408 BRIDGE_LOCAL_HOST=$H \
        BRIDGE_DRIVER_MODE=embedded BRIDGE_DRIVER_DIR=/dev/shm BRIDGE_DRIVER_TIMEOUT_MS=10000 BRIDGE_IDLE_MODE=sleep \
        BRIDGE_CORE_CLUSTER_ADDRESSES=$H,$H,$H BRIDGE_CORE_PORT_BASE=9300 BRIDGE_CORE_EGRESS_ENDPOINT=$H:9611 \
        CORE_AUTH_CREDENTIAL=$K_CORE_BRIDGE ME_JOURNAL_READER_CREDENTIAL=$K_ME_BRIDGE BRIDGE_INSTANCE_ID=31 \
        BRIDGE_HTTP_BIND=$H:9602
    exec /oe/ct-bridge
    ;;
forwarder)
    wait_for funded
    unset CLUSTER_PORT_STRIDE
    export FWD_CORE_INGRESS=$CORE_IN FWD_CORE_RESPONSE_CHANNEL="aeron:udp?endpoint=$H:0" CORE_AUTH_CREDENTIAL=$K_CORE_FWD \
        FWD_ME_INGRESS=$ME_IN FWD_ME_RESPONSE_CHANNEL="aeron:udp?endpoint=$H:0" ME_AUTH_CREDENTIAL=$K_ME_FWD \
        FWD_INGRESS_CHANNEL="aeron:udp?$CH" FWD_DRIVER_MODE=embedded FWD_DRIVER_DIR=/dev/shm FWD_DRIVER_TIMEOUT_MS=10000 \
        FWD_IDLE_MODE=sleep FWD_INSTANCE_ID=21 FWD_HTTP_BIND=$H:9603
    exec /oe/ct-forwarder
    ;;
gateway)
    wait_for ready
    unset CLUSTER_PORT_STRIDE
    export GATEWAY_DRIVER_MODE=embedded GATEWAY_DRIVER_DIR=/dev/shm GATEWAY_IDLE=sleep GATEWAY_CORE_INGRESS=$CORE_IN \
        GATEWAY_CORE_INGRESS_CHANNEL="aeron:udp?$CH" GATEWAY_CORE_RESPONSE_CHANNEL="aeron:udp?endpoint=$H:9612|$CH" \
        CORE_AUTH_CREDENTIAL=$K_CORE_GW GATEWAY_INSTANCE_ID=51 GATEWAY_AUTH_MODES=demo,api-key \
        GATEWAY_API_KEYS_FILE=/keys/sim-keys GATEWAY_HTTP_BIND=$H:8080 GATEWAY_ADMIN_BIND=$H:9604 \
        GATEWAY_PG_URL=postgresql://oe_gateway@$H:5432/gateway GATEWAY_MONEY_PG_URL=postgresql://oe_gateway@$H:5432/money \
        GATEWAY_TRUSTED_PROXIES=127.0.0.1 GATEWAY_CORS_ORIGINS=http://localhost:3000,http://127.0.0.1:3000 \
        GATEWAY_ALLOW_TREASURY_LANE=1 GATEWAY_FAUCET_RATE=20/s GATEWAY_TREASURY_CREDENTIAL=$K_CORE_TREASURY \
        GATEWAY_FAUCET_MAX_AMOUNT=0:100000,1:1,2:20,3:400,4:20000,5:200000
    exec /oe/oe-gateway
    ;;
stream)
    wait_for ready
    unset CLUSTER_PORT_STRIDE
    export STREAM_DRIVER_MODE=embedded STREAM_DRIVER_DIR=/dev/shm STREAM_IDLE=sleep STREAM_CORE_INGRESS=$CORE_IN \
        STREAM_CORE_INGRESS_CHANNEL="aeron:udp?$CH" STREAM_CORE_RESPONSE_CHANNEL="aeron:udp?endpoint=$H:9613|$CH" \
        CORE_AUTH_CREDENTIAL=$K_CORE_STREAM STREAM_INSTANCE_ID=53 STREAM_AUTH_MODES=demo,api-key \
        GATEWAY_API_KEYS_FILE=/keys/sim-keys GATEWAY_PG_URL=postgresql://oe_gateway@$H:5432/gateway \
        STREAM_WS_BIND=$H:8084 STREAM_ADMIN_BIND=$H:9605 STREAM_TRUSTED_PROXIES=127.0.0.1 \
        STREAM_CORE_NODE_ENDPOINTS=${CORE_HTTP//=/@} STREAM_ME_NODE_ENDPOINTS=${ME_HTTP//=/@}
    exec /oe/oe-stream
    ;;
history)
    wait_for ready
    unset CLUSTER_PORT_STRIDE
    export HISTORY_PROJECTOR_DRIVER_MODE=embedded HISTORY_PROJECTOR_DRIVER_DIR=/dev/shm HISTORY_PROJECTOR_IDLE=sleep \
        HISTORY_PROJECTOR_INSTANCE_ID=57 HISTORY_PROJECTOR_ADMIN_BIND=$H:9606 HISTORY_PROJECTOR_LOCAL_HOST=$H \
        HISTORY_PROJECTOR_JOURNAL_ARCHIVES=$CORE_ARCHIVE HISTORY_PROJECTOR_JOURNAL_NODE_ENDPOINTS=$H:9306,$H:9406,$H:9506 \
        HISTORY_PROJECTOR_JOURNAL_CONTROL_STREAM=10 HISTORY_PROJECTOR_JOURNAL_STREAM=4102 \
        HISTORY_PROJECTOR_JOURNAL_CHANNEL=aeron:ipc HISTORY_PROJECTOR_JOURNAL_MTU=1408 HISTORY_PROJECTOR_REPLAY_STREAM=4302 \
        HISTORY_PROJECTOR_CLUSTER_MEMBERS=$CORE_IN HISTORY_PROJECTOR_CLUSTER_KEY_FILE=/keys/history-key \
        HISTORY_PROJECTOR_CORE_INGRESS_CHANNEL="aeron:udp?$CH" \
        HISTORY_PROJECTOR_CORE_RESPONSE_CHANNEL="aeron:udp?endpoint=$H:9614|$CH" \
        HISTORY_PROJECTOR_PG_URL=postgresql://oe_projector@$H:5432/gateway
    exec /oe/oe-projector
    ;;
marketdata)
    wait_for ready
    export MD_DRIVER_MODE=embedded MD_DRIVER_DIR=/dev/shm MD_IDLE=sleep MD_INSTANCE_ID=131 \
        MD_ME_CLUSTER_ADDRESSES=$H,$H,$H MD_ME_PORT_BASE=9000 MD_ME_EGRESS_ENDPOINT=$H:9615 ME_AUTH_CREDENTIAL=$K_ME_MD \
        MD_ME_JOURNAL_ARCHIVES=$ME_JOURNAL MD_JOURNAL_CONTROL_STREAM=4010 MD_JOURNAL_STREAM=4001 \
        MD_JOURNAL_CHANNEL=aeron:ipc MD_REPLAY_STREAM=4014 MD_JOURNAL_MTU=1408 MD_LOCAL_HOST=$H \
        MD_PUBLIC_BIND=$H:8081 MD_ADMIN_BIND=$H:9607 MD_PG_URL=postgresql://$H:5432/marketdata \
        MD_PG_USER=oe_marketdata_writer MD_PG_PASSWORD_FILE=/keys/pg-password MD_CORS_ORIGINS=http://localhost:3000,http://127.0.0.1:3000 \
        MD_TRUSTED_PROXIES=127.0.0.1 MD_EXPECTED_MARKETS=1,2,3,4,5
    exec /oe/oe-marketdata
    ;;
sim)
    wait_for ready
    # The bots trade around a random walk, so the demo needs no internet access once it is built.
    common=(-gateway-url=http://$H:3000 -api-keys-file=/keys/sim-keys
        -faucet-interval=50ms -faucet-max=0:100000,1:1,2:20,3:400,4:20000,5:200000)
    /oe/market-sim -mode=seed "${common[@]}"
    exec /oe/market-sim -mode=run -source=gbm "${common[@]}" -stream-url=ws://$H:3000/ws/v2 -market-ws-url=ws://$H:3000/ws \
        -cors-origin=http://localhost:3000
    ;;
*)
    echo "oe.sh: unknown role '$role'" >&2
    exit 64
    ;;
esac

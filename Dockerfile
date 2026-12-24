# syntax=docker/dockerfile:1
# SPDX-License-Identifier: Apache-2.0
#
# The demo image: the published v1.0.0-rc.1 release files on a Java 21 runtime. Nothing is compiled here.
# Every download is pinned by its sha256, so a changed file fails the build.

FROM scratch AS jars
ADD --checksum=sha256:6b6b5d224ec76654862c78910f128f8b99a9468c53ea79ab5e6c900044a83d9b https://github.com/openexch/match/releases/download/v1.0.0-rc.1/match-cluster.jar-linux-all /oe/match-cluster.jar
ADD --checksum=sha256:4a97b8919efd75adb290611e4b2268f1f1f796aeb74d05f19d93ffa10ed88cf7 https://github.com/openexch/core/releases/download/v1.0.0-rc.1/core-cluster.jar-linux-all /oe/core-cluster.jar
ADD --checksum=sha256:1faf6c15fad9e88c2e1b4f4f318e8a6d2f528a6b984b1bbb3962046f1217b7b0 https://github.com/openexch/core/releases/download/v1.0.0-rc.1/core-projector.jar-linux-all /oe/core-projector.jar

FROM scratch AS bin-amd64
ADD --checksum=sha256:8ce0843623df827a23d80d26a651ec45e934cbc66313a811edb9df5d859881a9 https://github.com/openexch/cluster-tools/releases/download/v1.0.0-rc.1/ct-genesis-linux-amd64 /oe/ct-genesis
ADD --checksum=sha256:64e5c480b0e4204ad01be5908b68d063a75680de3002a12e4ce165596e31fad5 https://github.com/openexch/cluster-tools/releases/download/v1.0.0-rc.1/ct-bridge-linux-amd64 /oe/ct-bridge
ADD --checksum=sha256:ff663a95f875c25cb6ce6d9ee447e5c6076568985a9127a6c0af6277c28ed0d9 https://github.com/openexch/cluster-tools/releases/download/v1.0.0-rc.1/ct-forwarder-linux-amd64 /oe/ct-forwarder
ADD --checksum=sha256:850e13f6156bb45c19f595532208ae143fb427b8751340001db260c78dd9804e https://github.com/openexch/gateway/releases/download/v1.0.0-rc.1/oe-gateway-linux-amd64 /oe/oe-gateway
ADD --checksum=sha256:ccb5e482cb88efea13a2cb9eebb1b7ab0b42b72a0ad5e8bf793ba256577a8f0a https://github.com/openexch/gateway/releases/download/v1.0.0-rc.1/oe-stream-linux-amd64 /oe/oe-stream
ADD --checksum=sha256:497e6a913acbe7911380d3bc08244b8e747fd23f2d5b6886eb48a24db9eb04cf https://github.com/openexch/gateway/releases/download/v1.0.0-rc.1/oe-marketdata-linux-amd64 /oe/oe-marketdata
ADD --checksum=sha256:b62780be60cda2f054206137bb41254b09e203d0d513cf42ecab8e1de69bcd1b https://github.com/openexch/gateway/releases/download/v1.0.0-rc.1/oe-projector-linux-amd64 /oe/oe-projector
ADD --checksum=sha256:44450ea86ed2de322949f6d6a34a0f057527736531dc1199b66376c9042b60d6 https://github.com/openexch/tools/releases/download/v1.0.0-rc.1/market-sim-linux-amd64 /oe/market-sim

FROM scratch AS bin-arm64
ADD --checksum=sha256:28da8095d4a9f42d4c0728df3853aecfabaeab707927b2c4d8bf558bd7003380 https://github.com/openexch/cluster-tools/releases/download/v1.0.0-rc.1/ct-genesis-linux-arm64 /oe/ct-genesis
ADD --checksum=sha256:6a1704fd9898167f488e9b80c6a59357a5aa638bdea7e40c2e7cd6ebbb5cb9fb https://github.com/openexch/cluster-tools/releases/download/v1.0.0-rc.1/ct-bridge-linux-arm64 /oe/ct-bridge
ADD --checksum=sha256:bf0b81f6820a8a0c1f9fd48d249659ca0bbc10ea548182146e20b4245b0e3a8a https://github.com/openexch/cluster-tools/releases/download/v1.0.0-rc.1/ct-forwarder-linux-arm64 /oe/ct-forwarder
ADD --checksum=sha256:ad9a5ad81d9bcc3ce10660fa6767ceeae2d3343a92f4d8aa61fee7c6e988815b https://github.com/openexch/gateway/releases/download/v1.0.0-rc.1/oe-gateway-linux-arm64 /oe/oe-gateway
ADD --checksum=sha256:c29a9607faf1aa7aeba6c454c24815de227e0bfe6584eeba032d4fa1b76a2cdb https://github.com/openexch/gateway/releases/download/v1.0.0-rc.1/oe-stream-linux-arm64 /oe/oe-stream
ADD --checksum=sha256:32fdb4559825e904daa4028cb182cd69b6a561eeaf87a217639a6529f346fa23 https://github.com/openexch/gateway/releases/download/v1.0.0-rc.1/oe-marketdata-linux-arm64 /oe/oe-marketdata
ADD --checksum=sha256:6bfba62477362cba9d4cea14d0ddc2cbb6cd9b59050c8c3341a3e2be50817110 https://github.com/openexch/gateway/releases/download/v1.0.0-rc.1/oe-projector-linux-arm64 /oe/oe-projector
ADD --checksum=sha256:0a2417d6067397831efa7f769a70080a4c6cb22b937d84a02899b0c01c922972 https://github.com/openexch/tools/releases/download/v1.0.0-rc.1/market-sim-linux-arm64 /oe/market-sim

ARG TARGETARCH
FROM bin-${TARGETARCH} AS bin

FROM eclipse-temurin:21-jre-noble
COPY --from=jars --chmod=0755 /oe /oe
COPY --from=bin --chmod=0755 /oe /oe
COPY --chmod=0755 demo/oe.sh /oe/oe.sh
COPY --chmod=0644 demo/genesis.json /oe/genesis.json
RUN useradd --uid 10001 --no-create-home oe && mkdir -p /state /keys && chown oe /state /keys
USER oe
ENTRYPOINT ["/oe/oe.sh"]

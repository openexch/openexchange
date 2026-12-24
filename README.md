# Open Exchange

**The open-source core of an exchange.** It takes orders, checks them against risk rules, holds the funds, matches buyers with sellers and keeps every balance exact, on replicated clusters that keep working when one server is lost.

[Website](https://openexchange.dev) · [Documentation](https://openexchange.dev/docs) · [Live demo](https://trade.openexchange.dev)

![The trading screen of the local demo](docs/trading-screen.png)

## Run it locally

You need Docker with Compose, about 8 GB of free memory and 4 CPU cores.

```bash
git clone https://github.com/openexch/openexchange
cd openexchange
docker compose up -d
```

Open http://localhost:3000, create a demo account and place an order. After the images are built, the exchange takes about half a minute to open.

The demo runs the published `v1.0.0-rc.1` release files: two three-node Raft clusters, the gateway, PostgreSQL, the trading screen and bots that trade against you. All balances and prices are made up. Only port 3000 is open, and only to your own machine.

### Take a server down

The top of the screen shows which node leads each cluster. Stop the leader of the core, for example node 2, and keep trading:

```bash
docker compose kill core-2
docker compose up -d core-2    # bring it back
```

### Check the balances

`demo/check.py` opens two accounts, trades against the bots and compares the balances with the fills:

```bash
python3 demo/check.py
```

`docker compose stop` keeps your accounts and orders for next time. `docker compose down -v` deletes everything.

## What you get

- **Matching engine.** Price-time priority on a three-node Raft cluster.
- **Risk checks before every order.** Seven checks and the hold on funds are one replicated decision.
- **A ledger that stays exact.** Fills settle once and in order. If that cannot be guaranteed, settlement halts.
- **APIs.** REST, WebSocket streams, market data and order history.
- **Your code, your servers.** Apache 2.0, free to run, read and modify.

## How an order travels

```mermaid
flowchart LR
  A[Trading UI or API client] --> B[gateway]
  B --> C[core: risk, holds, ledger]
  C --> D[match: order book]
  D --> C
  C --> E[(PostgreSQL history)]
```

## Repositories

| Repository | What it does |
|---|---|
| [match](https://github.com/openexch/match) | Matching engine (Java) |
| [core](https://github.com/openexch/core) | Orders, risk checks, holds and ledger (Java) |
| [gateway](https://github.com/openexch/gateway) | REST, WebSocket and market data (C++) |
| [cluster-tools](https://github.com/openexch/cluster-tools) | Forwarder and settlement bridge between core and match (C++) |
| [cluster-kit](https://github.com/openexch/cluster-kit) | Cluster machinery shared by both engines (Java) |
| [trading-ui](https://github.com/openexch/trading-ui) | Web trading screen (React, TypeScript) |
| [tools](https://github.com/openexch/tools) | Fault drills, money checks and test tooling |

## Status

Prerelease (`v1.0.0-rc.1`). There has been no external security audit yet, so do not use it with real funds.
You connect banking, custody, KYC and reporting yourself. See the [documentation](https://openexchange.dev/docs) for the current scope.

## Get involved

Try it, then [open an issue](https://github.com/openexch/openexchange/issues) with what broke or what was unclear.
If the project is useful to you, a star helps other people find it.

## License

[Apache 2.0](LICENSE)

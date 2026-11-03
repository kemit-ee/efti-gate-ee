# Run two gates locally

One command builds, migrates, seeds and starts both gates:

```bash
local/two-gate/gate.sh up
```

What it does, in order:

1. **`prepare.py` writes the per-gate config** to `local/two-gate/.build/{ee,lv}/`. This folder is
   git-ignored.
   - `constants.ini`: the repo's copy with `OWN_GATE_ID` set to `EU-EE` or `EU-LV`.
   - `registry/`: the repo's `registry/` with `gates/` replaced by the two gates of this stack. Each
     gate entry carries its AS4 address on the shared network and its public certificate (see
     [chapter 4](./certificates.md)).
2. **It creates the Docker network `efti-g2g`** if it doesn't exist yet.
3. **For each gate it runs `docker compose up --build --wait`** as its own project, `efti-ee` and
   then `efti-lv`. Compose reads the repo's `compose.yml`, the overlay
   `local/two-gate/compose.two-gate.yml`, and the env files `.env` and `local/two-gate/<gate>.env`.
   Startup within each gate:
   1. PostgreSQL starts.
   2. `liquibase` creates the schema.
   3. `liquibase-seed` loads the sample data ([chapter 3](./sample-data.md)).
   4. ReSql, the registry, Ruuter, Ruuter-xroad, edelivery and xml-mapper start.

   `--wait` returns only when every service is healthy, with a 10-minute limit.

The first run builds every image and takes several minutes. Later runs reuse the images.

## Check that it's up

```bash
local/two-gate/gate.sh ps
```

Each gate lists ten services. `liquibase` and `liquibase-seed` are one-shot jobs and must show
**`Exited (0)`**; everything else is `Up`:

```text
== efti-lv
SERVICE            STATUS                          PORTS
archive-database   Up About an hour (healthy)      5432/tcp
database           Up About an hour (healthy)      127.0.0.1:28032->5432/tcp
edelivery          Up About a minute               127.0.0.1:28081->8081/tcp
liquibase          Exited (0) About a minute ago
liquibase-seed     Exited (0) About a minute ago
registry           Up About a minute (healthy)     80/tcp, 127.0.0.1:28080->8080/tcp
resql              Up About an hour (healthy)      8080/tcp, 127.0.0.1:28090->8090/tcp
ruuter             Up About a minute (healthy)     8080/tcp, 127.0.0.1:28086->8086/tcp
ruuter-xroad       Up About a minute (healthy)     8080/tcp, 127.0.0.1:28087->8087/tcp
xml-mapper         Up About an hour                127.0.0.1:28082->8082/tcp
```

Three quick probes per gate (EU-EE shown; EU-LV is the same on 28xxx):

```bash
curl http://127.0.0.1:27086/efti/health/ready      # "OK"  - Ruuter, and its database through ReSql
curl http://127.0.0.1:27087/xroad/health/ready     # "OK"  - the X-Road provider API
curl http://127.0.0.1:27081/services/msh           # eDelivery MSH endpoint is up, please send POST requests
```

Check that each gate knows the other: the registry lists both gates, at the other's AS4 address on
`efti-g2g`.

```bash
curl -s http://127.0.0.1:27080/gates.json | python3 -c \
  "import json,sys; [print(g['id'], g['eDeliveryUrl'], g['status']) for g in json.load(sys.stdin)]"
```

```text
EU-EE http://ee-edelivery:8081/services/msh ONLINE
EU-LV http://lv-edelivery:8081/services/msh ONLINE
```

Only the two edelivery containers are on the shared network:

```bash
docker network inspect efti-g2g --format '{{range .Containers}}{{.Name}} {{end}}'
# efti-ee-edelivery-1 efti-lv-edelivery-1
```

## What is not started

The stack runs only what Gate-to-Gate, Authority-to-Gate and Platform-to-Gate traffic needs. The
overlay puts these services in the profile `not-in-two-gate`:

- the admin UI and its login (`ui`, `tim`, `tara-mock`)
- the X-Road and Turvis mocks
- CronManager, on purpose: its hourly `expire-identifiers` job would turn the road sample data
  `INACTIVE` 14 days after its acceptance date
- observability (Prometheus, Alertmanager, Grafana)

## Day-to-day commands

| Command | Effect |
|---|---|
| `gate.sh up [ee\|lv\|all]` | Build what changed and (re)start. Also regenerates `.build/` |
| `gate.sh down [ee\|lv\|all]` | Stop and remove the containers; **data volumes stay** |
| `gate.sh reset [ee\|lv\|all]` | Stop and **delete the data volumes**; the next `up` migrates and seeds again |
| `gate.sh seed [ee\|lv\|all]` | Run only the sample-data pipeline again |
| `gate.sh ps [ee\|lv\|all]` | Container status |
| `gate.sh logs <ee\|lv> [service…]` | Follow the logs, e.g. `gate.sh logs lv edelivery` |
| `gate.sh smoke` | Run the Postman collection with Newman ([chapter 6](./newman.md)) |

All commands live in `local/two-gate/gate.sh`. The default target is `all`.

Next: [Load the sample data](./sample-data.md).

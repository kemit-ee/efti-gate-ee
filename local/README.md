# Local gate network

A network of eFTI gates on one machine, each gate its own Docker Compose project, talking to each
other over AS4. Setup needs Docker with Compose 2.24 or newer and nothing else: no Python, no shell
scripts. It runs the same on Linux, macOS and Windows (Docker Desktop).

The full guide, with every endpoint and sample request, is the mdBook in `docs/book`
(`Getting started` > `Run two gates locally`).

## Layout

| Path | What it is |
|---|---|
| `compose.yaml` | One gate. Every gate runs this same file. |
| `gates/<gate>.env` | Everything that differs per gate: project name, gate id, country, AS4 keystore, sample data, host port prefix. |
| `network/<GATE_ID>.yml` | The registry entry of each gate (id, AS4 URL, certificate). Every gate's registry is built from all of them. |
| `certs/<gate>/` | AS4 keystores of the extra gates. EU-EE uses the repository's dev keystore in `code/certs/`. |
| `registry.Dockerfile` | Builds a gate's registry image from `registry/` with `gates/` replaced by `network/`. |
| `test-scheduler.Dockerfile` | Newman plus CronManager, for scheduled test runs. |
| `postman/` | The Postman collection (gate-agnostic), one environment per gate, and the known-issues collection. |

Two gates come configured: EU-EE (ports `27xxx`) and EU-LV (ports `28xxx`).

## Initial setup

Run from `local/`:

```sh
docker compose --env-file gates/ee.env up -d --wait
docker compose --env-file gates/lv.env up -d --wait
docker compose --env-file gates/ee.env run --rm newman
docker compose --env-file gates/lv.env run --rm newman
```

The first `up` builds edelivery, xml-mapper and the registry from source (a few minutes) and pulls
the rest from Docker Hub. Each Newman run ends with 0 failed assertions. Run Newman after both gates
are up, because the collection tests EU-EE ↔ EU-LV.

The second gate prints `a network with name efti-g2g exists but was not created for project
"efti-lv"`. That is expected: the first gate creates the shared network and the others join it.

## Everyday commands

Every command takes the gate's env file. Replace `ee` with the gate you mean.

| Task | Command |
|---|---|
| Start or update | `docker compose --env-file gates/ee.env up -d --wait` |
| Status | `docker compose --env-file gates/ee.env ps` |
| Logs | `docker compose --env-file gates/ee.env logs -f ruuter edelivery` |
| Stop, keep data | `docker compose --env-file gates/ee.env down` |
| Stop, delete data | `docker compose --env-file gates/ee.env down -v` |
| Test once | `docker compose --env-file gates/ee.env run --rm newman` |
| Test one folder | `docker compose --env-file gates/ee.env run --rm newman --folder "0. Health"` |
| Restart edelivery | `docker compose --env-file gates/ee.env up -d --wait --force-recreate edelivery` |

Use `up -d --wait --force-recreate` rather than `restart`: `restart` returns before the service is
healthy, and a request in that window fails.

## Scheduled tests

The `test-scheduler` service runs the collection on a CronManager schedule and writes JUnit reports
to the volume `test-reports`. It is not started by a plain `up`.

```sh
docker compose --env-file gates/ee.env --profile test-schedule up -d --wait test-scheduler
```

- Schedule: `TEST_SCHEDULE`, Quartz cron with seconds, default `0 0 * * * ?` (hourly). Set it in the
  shell or in the gate env file, e.g. `TEST_SCHEDULE="0 */15 * * * ?"`.
- Run now: `curl -X POST -H 'Authorization: Bearer dev-test-scheduler-token'
  http://127.0.0.1:27089/execute/newman/run_collection`
- Results: `docker compose --env-file gates/ee.env logs test-scheduler`, and the JUnit files in the
  `test-reports` volume.

## Add a gate

Example: EU-FI with ports `29xxx`, no sample data.

1. Copy an env file and change every value:

   ```sh
   cp gates/lv.env gates/fi.env
   ```

   `COMPOSE_PROJECT_NAME=efti-fi`, `GATE_ID=EU-FI`, `GATE_COUNTRY=FI`, `GATE_SLUG=fi`,
   `GATE_CERTS_DIR=./certs/fi`, `PORT_PREFIX=29`, and `COMPOSE_PROFILES=` (empty) for no sample data.
2. Create its key pair and registry entry:

   ```sh
   docker compose --env-file gates/fi.env run --rm keygen
   ```

   This writes `certs/fi/own.{key,crt,p12}` and `network/EU-FI.yml`. On Linux, if your user id is not
   1000, add `-e HOST_UID=$(id -u) -e HOST_GID=$(id -g)` so the files are yours.
3. Start it, then run `up -d --wait` on every existing gate so their registries learn the new gate:

   ```sh
   docker compose --env-file gates/fi.env up -d --wait
   docker compose --env-file gates/ee.env up -d --wait
   docker compose --env-file gates/lv.env up -d --wait
   ```

The Postman collection expects a seeded peer, so it needs a `postman/EU-FI.postman_environment.json`
before Newman can test the new gate.

## Rotate a gate's key

Delete the gate's `own.*` files, run `keygen`, then `up -d --wait` on every gate. Until a peer's
registry is rebuilt, AS4 between the two fails (`EBMS:0101 SIG_CRYPTO_FAIL` one way,
`EBMS:0004` the other).

## Ports

All on `127.0.0.1`, `<prefix>` from the env file (`27` EU-EE, `28` EU-LV):

| Port | Service |
|---|---|
| `<prefix>086` | ruuter (authority, platform, admin, auth, ops APIs) |
| `<prefix>087` | ruuter-xroad (X-Road provider API) |
| `<prefix>088` | ruuter-xroad-mock (developer mock) |
| `<prefix>081` | edelivery |
| `<prefix>082` | xml-mapper |
| `<prefix>090` | resql |
| `<prefix>080` | registry |
| `<prefix>032` | postgres (`efti` / `01234`) |
| `<prefix>089` | test-scheduler (profile `test-schedule`) |

Tokens and passwords are dev values, public in the repository; see the book's
`Reference` > `Ports and credentials`.

## Not in the local stack

- **TARA.** There is no TARA or TARA mock, so `POST /auth/callback` cannot succeed. Use
  `POST /auth/dev-login`.
- **The ops CronManager, Turvis, the UI and monitoring.** These are in the repository's
  `compose.yml`. Call the `/ops/v1/*` jobs by hand.

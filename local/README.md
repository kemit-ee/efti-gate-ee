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
| `network/<GATE_ID>.yml` | The registry entry of each gate (id, AS4 URL, certificate). Every gate's `registry-build` mounts all of them as `gates/`. |
| `certs/<gate>/` | Each gate's AS4 keystore (dev keys, created by `keygen`). |
| `test-scheduler.Dockerfile` | Newman plus CronManager, for scheduled test runs. |
| `postman/` | The Postman collection (gate-agnostic), one environment per gate, and the known-issues collection. |

Two gates come configured: G1 (ports `27xxx`) and G2 (ports `28xxx`). Their registry country codes
are `XA` and `XB`, ISO 3166 user-assigned codes that no country has, so the demo names no country.

## Initial setup

Run from `local/`:

```sh
docker compose --env-file gates/g1.env up -d --wait
docker compose --env-file gates/g2.env up -d --wait
docker compose --env-file gates/g1.env run --rm newman
docker compose --env-file gates/g2.env run --rm newman
```

The first `up` builds edelivery, xml-mapper and `registry-build` from source (a few minutes) and pulls
the rest from Docker Hub. Each Newman run ends with 0 failed assertions. Run Newman after both gates
are up, because the collection tests G1 ↔ G2.

The second gate prints `a network with name efti-g2g exists but was not created for project
"efti-g2"`. That is expected: the first gate creates the shared network and the others join it.

## Everyday commands

Every command takes the gate's env file. Replace `g1` with the gate you mean.

| Task | Command |
|---|---|
| Start or update | `docker compose --env-file gates/g1.env up -d --wait` |
| Status | `docker compose --env-file gates/g1.env ps` |
| Logs | `docker compose --env-file gates/g1.env logs -f ruuter edelivery` |
| Stop, keep data | `docker compose --env-file gates/g1.env down` |
| Stop, delete data | `docker compose --env-file gates/g1.env down -v` |
| Test once | `docker compose --env-file gates/g1.env run --rm newman` |
| Test one folder | `docker compose --env-file gates/g1.env run --rm newman --folder "0. Health"` |
| Restart edelivery | `docker compose --env-file gates/g1.env up -d --wait --force-recreate edelivery` |

Use `up -d --wait --force-recreate` rather than `restart`: `restart` returns before the service is
healthy, and a request in that window fails.

## Scheduled tests

The `test-scheduler` service runs the collection on a CronManager schedule and writes JUnit reports
to the volume `test-reports`. It is not started by a plain `up`.

```sh
docker compose --env-file gates/g1.env --profile test-schedule up -d --wait test-scheduler
```

- Schedule: `TEST_SCHEDULE`, Quartz cron with seconds, default `0 0 * * * ?` (hourly). Set it in the
  shell or in the gate env file, e.g. `TEST_SCHEDULE="0 */15 * * * ?"`.
- Run now: `curl -X POST -H 'Authorization: Bearer dev-test-scheduler-token'
  http://127.0.0.1:27089/execute/newman/run_collection`
- Results: `docker compose --env-file gates/g1.env logs test-scheduler`, and the JUnit files in the
  `test-reports` volume.

## Add a gate

Example: G3 with ports `29xxx`, no sample data.

1. Copy an env file and change every value:

   ```sh
   cp gates/g2.env gates/g3.env
   ```

   `COMPOSE_PROJECT_NAME=efti-g3`, `GATE_ID=G3`, `GATE_COUNTRY=XC`, `GATE_SLUG=g3`,
   `GATE_CERTS_DIR=./certs/g3`, `PORT_PREFIX=29`, and `COMPOSE_PROFILES=` (empty) for no sample data.
2. Create its key pair and registry entry:

   ```sh
   docker compose --env-file gates/g3.env run --rm keygen
   ```

   This writes `certs/g3/own.{key,crt,p12}` and `network/G3.yml`. On Linux, if your user id is not
   1000, add `-e HOST_UID=$(id -u) -e HOST_GID=$(id -g)` so the files are yours.
3. Start it, then re-run `registry-build` on every existing gate so their registries learn the new gate
   (no image is rebuilt; `edelivery` picks the change up within `REGISTRY_REFRESH_SECONDS`):

   ```sh
   docker compose --env-file gates/g3.env up -d --wait
   docker compose --env-file gates/g1.env up -d registry-build
   docker compose --env-file gates/g2.env up -d registry-build
   ```

The Postman collection expects a seeded peer, so it needs a `postman/G3.postman_environment.json`
before Newman can test the new gate.

## Rotate a gate's key

Delete the gate's `own.*` files, run `keygen`, then `up -d registry-build` on every gate. Until a peer's
registry has been republished, AS4 between the two fails (`EBMS:0101 SIG_CRYPTO_FAIL` one way,
`EBMS:0004` the other).

## Ports

All on `127.0.0.1`, `<prefix>` from the env file (`27` G1, `28` G2):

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

## Registry

No image contains registry data. Per gate, the one-shot `registry-build` (the repo's `docker/registry-build`
image) mounts `../registry/{authorities,platforms,trust-anchors}` and `network/` (as `gates/`), derives this
gate's `mock-edelivery` platform from `network/<GATE_ID>.yml`, validates everything with
`scripts/registry-to-json.py` and writes the documents into the volumes `registry-data` and
`turvis-trust-data`; `registry` is stock nginx serving `registry-data`. A change in `network/` or `registry/`
applies with `docker compose --env-file gates/<gate>.env up -d registry-build`. A bad file makes
`registry-build` exit non-zero (its log names file and field) and the dependants do not start. The Turvis
container (profile `turvis`) mounts `../docker/turvis/turvis.yaml`, the `turvis-trust-data` volume and the
gate's `own.p12`; reload it after a registry change with `docker compose --env-file gates/<gate>.env kill -s HUP turvis`.

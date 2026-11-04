# Ports and credentials

## Ports

Every port is bound to `127.0.0.1` only. A gate's ports are its `PORT_PREFIX` (from
`local/gates/<gate>.env`) followed by a fixed suffix: EU-EE has prefix `27`, EU-LV `28`.

| Service | Paths you call | Suffix | EU-EE | EU-LV | Inside the gate |
|---|---|---|---|---|---|
| ruuter | core `/efti/**`, platforms `/platforms/v1/**`, admin `/admin/v1/**`, login `/auth/**`, ops `/ops/v1/**`, mock platform `/mock-platform/v1/**`, AS4 edge `/services/msh` | `086` | 27086 | 28086 | `ruuter:8086` |
| ruuter-xroad | X-Road provider `/xroad/provide/**`, `/xroad/health/ready` | `087` | 27087 | 28087 | `ruuter-xroad:8087` |
| ruuter-xroad-mock | developer mock `/developer/**` | `088` | 27088 | 28088 | `ruuter-xroad-mock:8088` |
| edelivery | send API `/api/v1/send/{party}`, MSH `/services/msh`, `/health`, `/metrics` | `081` | 27081 | 28081 | `edelivery:8081`; on `efti-g2g`: `<GATE_SLUG>-edelivery` |
| xml-mapper | FTI XML ↔ JSON | `082` | 27082 | 28082 | `xml-mapper:8082` |
| resql | SQL endpoints `/efti/*` | `090` | 27090 | 28090 | `resql:8090` |
| registry | `/gates.json`, `/gates/<id>.json`, `/platforms…`, `/authorities…` (ids lower-case) | `080` | 27080 | 28080 | `registry:8080` |
| postgres | database `efti` | `032` | 27032 | 28032 | `database:5432` |
| test-scheduler | CronManager admin API (only with profile `test-schedule`) | `089` | 27089 | 28089 | `test-scheduler:8080` |
| tim, tim-database | login for the admin API; no host port (reached through ruuter) | – | – | – | `tim:8085` |

To change a gate's ports, change `PORT_PREFIX` in its env file, run `up -d --wait` again, and update
the base URLs in its Postman environment (`local/postman/<GATE_ID>.postman_environment.json`).

## Credentials

These are development values that are already public in the repository. **Never** use them outside
your machine.

| What | Value | Used by |
|---|---|---|
| Internal service token | `X-Internal-Service-Token: dev-internal-service-token-change-me` | gate-internal APIs: edelivery send, `/efti/api/v1/**` |
| Platform API key | `X-Api-Key: mock-secret-key` (platform `mock`) | `/platforms/v1/**`, `/mock-platform/v1/**` |
| X-Road client, EU01 | `X-Road-Client: EE/GOV/70000099/testSubsystem` → `auth-xroad-test` | X-Road provider API |
| X-Road client, EU01 + EU02 | `X-Road-Client: EE/GOV/70000093/ants` → `auth-xroad-tm` | X-Road provider API, transport means |
| Ops token | `Authorization: Bearer dev-archive-ops-token-change-me` | `/ops/v1/**` |
| ReSql token | `Authorization: Bearer dev-resql-internal-token-change-me` | resql `/efti/*` |
| Admin JWT | `POST /auth/dev-login` with `{"personalCode":"60001019906","firstName":"Super","lastName":"Admin"}` → `{"token":"eyJ…"}`; send `Authorization: Bearer <token>` (valid 60 min) | `/admin/v1/**`, `/auth/user` |
| Test scheduler | `Authorization: Bearer dev-test-scheduler-token` | the test-scheduler's CronManager admin API |
| PostgreSQL | user `efti`, password `01234`, database `efti` | `psql -h 127.0.0.1 -p 27032 -U efti efti` |
| AS4 keystores | `own.p12`, password `changeit`, alias = gate id | edelivery ([certificates](../getting-started/certificates.md)) |

The tokens Ruuter reads come from the repository's `constants.ini` and `constants-xroad.ini`; the
same values are the defaults in `local/compose.yaml`.

## Gates

| | EU-EE | EU-LV |
|---|---|---|
| Env file | `local/gates/ee.env` | `local/gates/lv.env` |
| Compose project | `efti-ee` | `efti-lv` |
| Containers, volumes | `efti-ee-*`, `efti-ee_*` | `efti-lv-*`, `efti-lv_*` |
| Port prefix | `27` | `28` |
| Keystore folder | `code/certs/` | `local/certs/lv/` |
| Registry entry | `local/network/EU-EE.yml` | `local/network/EU-LV.yml` |
| Seed changelog | `test/db.changelog-test.yaml` | `test/db.changelog-test-lv.yaml` |
| Postman environment | `local/postman/EU-EE.postman_environment.json` | `local/postman/EU-LV.postman_environment.json` |
| Alias on `efti-g2g` | `ee-edelivery` | `lv-edelivery` |

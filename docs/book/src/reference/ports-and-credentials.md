# Ports and credentials

## Ports

Every port is bound to `127.0.0.1` only. They are set in `local/two-gate/ee.env` and `lv.env`.

| Service | Paths you call | EU-EE | EU-LV | Inside the gate |
|---|---|---|---|---|
| ruuter | core `/efti/**`, platforms `/platforms/v1/**`, admin `/admin/v1/**`, login `/auth/**`, ops `/ops/v1/**`, mock platform `/mock-platform/v1/**`, AS4 edge `/services/msh` | 27086 | 28086 | `ruuter:8086` |
| ruuter-xroad | X-Road provider `/xroad/provide/**`, `/xroad/health/ready` | 27087 | 28087 | `ruuter-xroad:8087` |
| ruuter-xroad-mock | developer mock `/developer/**` | 27088 | 28088 | `ruuter-xroad-mock:8088` |
| edelivery | send API `/api/v1/send/{party}`, MSH `/services/msh` | 27081 | 28081 | `edelivery:8081`; on `efti-g2g`: `ee-edelivery` / `lv-edelivery` |
| xml-mapper | FTI XML ↔ JSON | 27082 | 28082 | `xml-mapper:8082` |
| resql | SQL endpoints `/efti/*` | 27090 | 28090 | `resql:8090` |
| registry | `/gates.json`, `/gates/<id>.json`, `/platforms…`, `/authorities…` (ids lower-case) | 27080 | 28080 | `registry:8080` |
| postgres | database `efti` | 27032 | 28032 | `database:5432` |
| tim, tim-database, tara-mock | login for the admin API; no host port (reached through ruuter) | – | – | `tim:8085` |

To change a port, edit the env file, run `gate.sh up` again, and update the matching `*_ruuter`,
`*_xroad` or `*_edelivery` variable in the Postman environment (or the `GATES` table in
`postman/build.py`).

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
| PostgreSQL | user `efti`, password `01234`, database `efti` | `psql -h 127.0.0.1 -p 27032 -U efti efti` |
| AS4 keystores | `own.p12`, password `changeit`, alias = gate id | edelivery ([certificates](../getting-started/certificates.md)) |

## Gates

| | EU-EE | EU-LV |
|---|---|---|
| Compose project | `efti-ee` | `efti-lv` |
| Containers | `efti-ee-*` | `efti-lv-*` |
| Env file | `local/two-gate/ee.env` | `local/two-gate/lv.env` |
| Keystore folder | `code/certs/` | `local/two-gate/certs/lv/` |
| Seed changelog | `test/db.changelog-test.yaml` | `test/db.changelog-test-lv.yaml` |
| Generated config | `local/two-gate/.build/ee/` | `local/two-gate/.build/lv/` |

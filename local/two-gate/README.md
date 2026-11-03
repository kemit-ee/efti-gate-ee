# Local two-gate stack (EU-EE + EU-LV)

Two complete eFTI Gates on one machine that talk to each other over AS4, with sample data, so every
endpoint of the gate (Gate-to-Gate, competent authority, platform, admin, operations) can be tested
on localhost, from Postman or with Newman.

The step-by-step guide and the full API reference are the mdBook in `docs/book/`
(`mdbook serve docs/book`).

Both gates are built from this working copy. They differ only in their gate id, registry, AS4 key
and sample data.

## Prerequisites

- Docker with Compose v2, and about 4 GB of free RAM (each gate runs 13 long-lived containers).
- The `tara-mock` submodule (`git submodule update --init`): TIM's login helper is built from it.
- `python3` (standard library only) for `prepare.py` and the Postman generator.
- Postman (desktop or web with a local agent) to test by hand. Newman runs from Docker, so it doesn't
  need installing.

## Commands

```bash
local/two-gate/gate.sh up            # build, migrate, seed and start both gates (first run: several minutes)
local/two-gate/gate.sh smoke         # run the Postman collection with Newman (every folder but "9.")
local/two-gate/gate.sh ps            # container status
local/two-gate/gate.sh logs lv edelivery   # follow one gate's logs
local/two-gate/gate.sh down          # stop; the data volumes stay
local/two-gate/gate.sh reset         # stop and delete the data volumes; the next `up` re-seeds
local/two-gate/gate.sh seed          # re-run only the sample-data pipeline
```

Each command takes an optional gate: `ee`, `lv` or `all` (the default), e.g. `gate.sh up lv`.

`up` first runs `prepare.py`, which writes the per-gate config into `.build/{ee,lv}/` (git-ignored).
- `constants.ini`: a copy of the repo's, with `OWN_GATE_ID` set.
- `registry/`: a copy of `registry/`, with both gates in `gates/`, pointing their `eDeliveryUrl` at
  `http://<slug>-edelivery:8081/services/msh`.

## Ports

Every port is bound to `127.0.0.1`. None of them is a standard Ruuter, ReSql or PostgreSQL port, so
the stack runs next to other local Ruuter/ReSql/Postgres containers. 27xxx is EU-EE, 28xxx is EU-LV.

| Service | What you call there | EU-EE | EU-LV |
|---|---|---|---|
| ruuter | core API `/efti/api/v1/**`, platforms `/platforms/v1/**`, admin `/admin/v1/**`, login `/auth/**`, ops `/ops/v1/**`, AS4 edge `/services/msh` | 27086 | 28086 |
| ruuter-xroad | CA API `/xroad/provide/**` (X-Road provider) | 27087 | 28087 |
| ruuter-xroad-mock | X-Road developer mock `/developer/**` | 27088 | 28088 |
| edelivery | gate-internal send API `/api/v1/send/{party}` | 27081 | 28081 |
| xml-mapper | FTI XML <-> JSON | 27082 | 28082 |
| resql | SQL endpoints | 27090 | 28090 |
| registry | `/gates`, `/platforms`, `/authorities` JSON | 27080 | 28080 |
| postgres | user `efti`, password `01234` | 27032 | 28032 |

To change a port, edit `ee.env` / `lv.env`, then `gate.sh up` again and update the Postman
environment.

## How it is put together

- **Two Compose projects, `efti-ee` and `efti-lv`.** Both are built from `compose.yml` plus the
  overlay `compose.two-gate.yml`, with `--env-file .env --env-file local/two-gate/<gate>.env`.
- **Each gate keeps its own default network.** Inside a gate the service names (`ruuter`, `resql`,
  …) resolve as usual, so `constants.ini` needs no other change.
- **Only edelivery joins the shared network `efti-g2g`,** with the alias `ee-edelivery` or
  `lv-edelivery`. That is the only way the two gates can reach each other: AS4 from one edelivery to
  the other's `/services/msh`.
- **Services that run:** `database`, `archive-database`, `liquibase`, `liquibase-seed`, `resql`,
  `registry`, `ruuter`, `ruuter-xroad`, `edelivery`, `xml-mapper`, plus `tim`, `tim-database`,
  `tim-init` and `tara-mock` (login for the admin API: `POST /auth/dev-login`, no host port) and
  `ruuter-xroad-mock` (the X-Road developer mock).
- **Services that don't:** the admin UI, the Turvis mocks, CronManager and observability. They sit in
  the profile `not-in-two-gate`. CronManager is left out on purpose: its `expire-identifiers` job
  would turn the road sample data `INACTIVE` 14 days after its acceptance date. Call the
  `/ops/v1/*` jobs by hand (Postman folder 7).
- **AS4 keys:**
  - EU-EE uses the repo's dev keystore `code/certs`.
  - EU-LV uses `certs/lv/` (`CN=EU-LV`, alias `EU-LV`, password `changeit`, valid until
    2029-11-02). That key is for local testing only and is kept out of every image by
    `.dockerignore`.
- **Registry images:** the registry image is built per gate from the generated folder, via the build
  arg `REGISTRY_SOURCE` of `docker/registry/Dockerfile`.

## Sample data (Liquibase seed pipeline)

The data is loaded by a separate Liquibase run: the compose service `liquibase-seed`.
- It runs after the schema migration (`liquibase`), and ReSql waits for it.
- It uses the gate's own test changelog, `GATE_SEED_CHANGELOG` in the env file.
- `db.changelog-master.yaml` never includes these changelogs, so a normal migration loads no test
  data.
- A re-run applies nothing: Liquibase records the changeset.

| Gate | Changelog | Changeset |
|---|---|---|
| EU-EE | `DSL/Liquibase/test/db.changelog-test.yaml` | `test-consignments.sql`, 6 datasets `11111111-0000-4000-8000-00000000000{1..6}` ([table](../../docs/test-cases/data/README.md)) |
| EU-LV | `DSL/Liquibase/test/db.changelog-test-lv.yaml` | `test-consignments-lv.sql`, 4 datasets, below |

| EU-LV datasetId | Main transport means | Mode | Route | Equipment |
|---|---|---|---|---|
| `22222222-0000-4000-8000-000000000001` | `LV-AB123` | road | LV → EE | — |
| `22222222-0000-4000-8000-000000000002` | `TST-001` (also at EU-EE) | road, dangerous goods `1` | LV → LT | — |
| `22222222-0000-4000-8000-000000000003` | `LT-XY987` | road | LT → LV | used `CONT-300` |
| `22222222-0000-4000-8000-000000000004` | `IMO9876543` | sea | LV → EE | carried `CONT-400`, `CONT-401` |

All rows use platform `mock` and status `ACTIVE`. Identifiers that exist at only one gate are what
the tests use to prove a cross-gate hit:
- only at EU-LV: `LV-AB123`, `IMO9876543`
- only at EU-EE: `TST-002`, `IMO9321483`

Both SQL files are generated by `docs/test-cases/data/generate.py`; edit `CASES` / `CASES_LV` there.

Uploads from Postman (folder 5) add rows. To get back to only the seed data, run
`gate.sh reset && gate.sh up`.

## Postman

Files in `postman/`, all generated by `postman/build.py`:
- `eFTI-Gate-two-gate.postman_collection.json`
- `two-gate.postman_environment.json`
- the request list of the book, `docs/book/src/reference/collection.md`

A step-by-step guide (setup, sample data, certificates, Postman) is the mdBook in `docs/book/`,
published at <https://kemit-ee.github.io/efti-gate-ee/>. Build it locally with `mdbook serve docs/book`.

To change requests, edit the script, run `python3 local/two-gate/postman/build.py`, and re-import.
The ids are fixed, so a re-import replaces the old version.

1. Postman → **Import** → select both files.
2. Select the environment **eFTI two-gate (local)** (top right).
3. Send requests from any folder. The collection pre-request script gives every request a fresh
   UUID in `{{rid}}`, used as `X-Road-Id` / `X-Request-Id` and as the XML message id.

| Folder | What it tests |
|---|---|
| 0. Health | Ruuter (with DB), Ruuter-xroad and edelivery of both gates |
| 1a / 1b. CA -> Gate | X-Road provider API of EU-EE / EU-LV: identity guard, subsets, search, transport means, dataset and follow-up, locally and at the peer gate over AS4, plus the 400/401/403 cases |
| 2a / 2b. G2G | edelivery send API: FTI019 search, FTI009 dataset, FTI025 follow-up EE -> LV and LV -> EE, plus no token / unknown party |
| 3a / 3b. G2G inbound | what edelivery calls on its own Ruuter after unpacking an AS4 message (`search-xml`, `dataset-xml`, `follow-up-xml`), and the AS4 edge `/services/msh` |
| 4a / 4b. Core authority API | gate-internal `/efti/api/v1/authority/**`, `follow-up`, `status` |
| 5a / 5b. Platform -> Gate | REST upload (short criteria and full FTI004), wrong gate, missing or wrong API key, the eDelivery upload path `consignments-xml`, the mock platform |
| 6. Administrators | dev-login, `auth/user`, logout, users, read-only registries, consignments, read models, audit (EU-EE) |
| 7. Operations | health probes of every service, the seven `/ops/v1` jobs with safe parameters (EU-EE) |
| 8. Developer mock | all `/developer/**` routes of the X-Road developer mock (EU-EE) |
| 9. Known issues | requests that show a known defect (the broken 204s); they fail on purpose |
| 10. Gate internals | registry documents, ReSql, xml-mapper conversions (EU-EE) |

Credentials (local dev values, from `.env` and `registry/`):
- **Internal token:** `X-Internal-Service-Token: dev-internal-service-token-change-me`.
- **Platform key:** `X-Api-Key: mock-secret-key`.
- **X-Road clients:** `EE/GOV/70000099/testSubsystem` (`EU01`) and `EE/GOV/70000093/ants` (`EU01`,
  `EU02`; needed for transport means).
- **No Security Server:** none runs locally, so the request sets `X-Road-Client` and `X-Road-Id`
  itself.

**Asynchronous search across gates.** This covers `search` and `transport-means` with
`scope: allgates`.
1. A miss at the local gate fans out to the peer gate. The gate answers at once with no or only local
   rows, `x-poll-more: true` and `x-search-id`.
2. The test script stores `x-search-id`.
3. The next request, "... poll ...", sends `{"poll": true, "searchId": "{{<gate>_search_id}}"}` with a
   new `X-Road-Id`.
4. In the Collection Runner or Newman the poll repeats itself, up to 10 times, until
   `x-poll-more: false`. By hand, press Send again.

A local hit answers at once and does not fan out. This is by design: "search TST-001" only shows
rows of the gate you ask.

Run the collection from the command line:

```bash
local/two-gate/smoke.sh                                         # all folders but "9."
local/two-gate/smoke.sh "2a. G2G EU-EE -> EU-LV (AS4 via edelivery :27081)"   # one folder
```

Last run (2026-11-03): 174 requests, 307 assertions, 0 failures, about 15 s.

## Behaviour worth knowing

- **Rows from the peer gate are thin.** A search result row that came over AS4 carries only `uil`
  and `mainTransportId`; every other field is null or empty. That is what the FTI021 → JSON mapping
  gives.
- **Dataset content comes from the mock platform.** `dataset` answers with the platform's content
  (`MOCK-PLATE-1`), not with the stored identifier row.
- **`search-xml` gets `?gateId=<own gate>`.** On the receiving gate, edelivery passes the gate's own
  id as `gateId` (`RequestKey.senderId` of the inbound key, whose `toString()` is
  `receiverId:requestId:senderId`), so the search runs on that gate's rows. The log line
  `Handling 'FTI019…' from EU-EE:<id>:EU-LV` therefore means *the answer goes to EU-EE*.
- **`authority/dataset` GET needs the path form.** It is `GET
  /efti/api/v1/authority/dataset/{gateId}/{platformId}/{datasetId}?subsets=…`; the same values as
  query parameters give 404.
- **`status` needs a datasetId.** `GET /efti/api/v1/status` without the path parameter answers 502
  "Data layer unavailable".
- **A full FTI004 upload must be for this gate.** The UIL must belong to the authenticated platform
  *and* to this gate; otherwise 403.

## Known issues (folder 9)

- **`POST /efti/api/v1/ping` sends a broken 204.** It answers `204 No Content` with
  `content-length: 2` and no body (the route returns `""`). curl shows 204, but Postman/Newman wait
  for the 2 bytes and time out (or abort with `Connection: close`). The same
  `return: ""` + `status: 204` pattern is in the admin routes `js-error`, `users/revoke-token`,
  `DELETE users` and `DELETE consignments`.
- **The transport-means poll loses the identifier.** A `transport-means` poll
  (`scope: allgates`) returns `identifier: ""` instead of the searched identifier.

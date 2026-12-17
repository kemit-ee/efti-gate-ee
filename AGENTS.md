# AGENTS.md — eFTI Gate (EE)

## What this is

Estonian national eFTI Gate (EU Regulation 2020/1056). Mediates dataset retrieval between certified eFTI Platforms and competent authorities; bridges to peer national gates over eDelivery AS4.

## Architecture at a glance

22 Docker Compose services (21 long-running/one-shot jobs + the `http-tests` runner; `turvis-trust` serves the generated Turvis trust view and `turvis-mock` is the dev/test Turvis stand-in, neither has a consumer yet). Three runtime layers:

| Layer | Tech | Port | Role |
|-------|------|------|------|
| **Ruuter** | Rust DSL engine | 8086 | HTTP API gateway — routes defined as YAML files. Does **not** serve `/xroad/`; that is the separate `ruuter-xroad` (below) |
| **Ruuter (X-Road)** | Rust DSL engine | 8087 | `ruuter-xroad`: the X-Road national extension under `/xroad/` (`DSL/Ruuter-xroad/xroad/`, ADR-006), `ruuter-xroad.yaml`, `constants-xroad.ini`. Reached only by the Security Server; no ingress, loopback port in dev only. Calls the main Ruuter's `efti/api/v1/authority/*` with the internal service token |
| **ReSql** | Rust SQL executor | 8090 | Serves SQL files as HTTP endpoints |
| **Kotlin services** | JVM (klite framework) | 8081–8082 | edelivery (AS4), xml-mapper (XML↔JSON). Each exposes a klite-native `/metrics` (OpenMetrics/Prometheus) endpoint — `code/core/src/metrics/RequestMetrics.kt` |

Supporting: PostgreSQL 18 (54321), TIM (8085, identity), TARA-mock (8888, OIDC), UI (8000, Vite/Svelte),
Prometheus (9090), Grafana (3000), Alertmanager (9093) — observability stack, see
`docs/architecture/observability/monitoring_and_alerting.md`. CronManager (`cronmanager`,
`turnerrainer/cronmanager:0.3.0-alpha`, loopback 8089 in dev only) — scheduler for `/ops/v1/*`, see
"CronManager" below.

## Commands

```sh
# Start everything (builds images, runs migrations, starts all services + E2E tests)
docker compose up --build -d

# Watch DSL changes (auto-restart ruuter + resql on file save)
docker compose up --watch ruuter resql

# Run E2E tests manually (IntelliJ HTTP Client CLI)
docker compose run --rm http-tests

# Run Kotlin unit tests (from code/ directory)
cd code && ./gradlew test

# Run a single Kotlin subproject's tests
cd code && ./gradlew edelivery:test
cd code && ./gradlew xml-mapper:test
```

## Directory layout

```
DSL/
  Ruuter/
    efti/               # Internal API routes (served under /efti/)
      POST/api/v1/      # G2G endpoints: dataset, follow-up, consignments-xml
      POST/internal/     # Auth helpers: check-admin-authority, check-user-authority
      GET/api/v1/        # gates/own, consignments, status, follow-up, test
    admin/              # Admin routes (served under /admin/) — READ-ONLY for the three registries
      GET/v1/           # List/get: gates, platforms, authorities, users, audit, consignments,
                        #   consignment-counts + consignment-summary (the registries are served by
                        #   the `registry` service, not by a read model — see "Registries" below)
      POST/v1/          # users, users/revoke-token, js-error (NO registry writes — see "Registries" below)
      PUT/v1/           # users
      DELETE/v1/        # users, consignments
    auth/               # Authentication routes (served under /auth/)
      GET/              # user (current user profile)
      POST/             # callback, logout, dev-login
    platforms/          # Platform API routes (served under /platforms/)
      POST/v1/          # consignments (upload consignment XML)
    mock-platform/      # Mock platform (served under /mock-platform/)
  Ruuter-xroad/          # SEPARATE Ruuter (ruuter-xroad:8087), not part of the main Ruuter mount
    xroad/              # X-Road national extension (ADR-006), served under /xroad/
      POST/provide/v1/  # echo (connectivity test); transport-means (identifier lookup: plate/IMO/
                        #   aircraft reg/container id, scope=existence|local); dataset, search,
                        #   follow-up (forward to core). Served under /xroad/provide/v1/*: the
                        #   Security Server's service base is <host>/xroad/provide, the same
                        #   suffix (/v1/echo, ...) as the developer mock's /developer/v1/*
      GET/provide/v1/   # subsets (subset-permission discovery); its own .guard.yml copy, see below
      GET/provide/      # openapi (generated, public)
      GET/health/       # ready (probe, unguarded, not under the provide prefix)
  Ruuter-xroad-mock/     # PUBLIC X-Road mock — separate container (ruuter-xroad-mock:8088),
    developer/          #   no DB / no core, canned responses. Served under /developer/.
                        #   See docs/developer/x_road_developer_mock.md.
  Ruuter-turvis-mock/    # Turvis mock (#306) — separate container (turvis-mock:8091, DEV/TEST ONLY), no DB /
    turvis/             #   no core, no real crypto. The four contract routes under POST/v1/ + GET/health/ready,
                        #   served under /turvis/. Contract: docs/specs/turvis/SPEC.md, run notes:
                        #   docs/specs/turvis/dsl-contracts/README.md.
  Resql/efti/POST/      # SQL endpoint files (*.sql)
  Liquibase/            # DB migrations (initial/ + changelog/)
  CronManager/          # CronManager job set (efti-ops.yaml) — baked into the cronmanager image
registry/               # SOURCE OF TRUTH for gates/platforms/authorities (ADR-011 §1 sources,
  gates/<id>.yml        #   §3 build-time delivery). One YAML per entity, file name = id, certs inline PEM
  platforms/<id>.yml    #   (literal blocks). Converted + validated at image build time into JSON and
  authorities/<id>.yml  #   served statically by nginx; NOT in the database. A SECRET STORE: platform
                        #   entries carry a plaintext apiKey. See registry/README.md.
code/
  edelivery/            # AS4 messaging service
  xml-mapper/           # XML↔JSON conversion (FTI004/009/010/019/021/025/029/030)
  core/                 # Shared: ResqlClient, Party types, XSD schemas
tests/                  # IntelliJ HTTP Client test files (*.http) with assertions
docs/test-cases/       # Hand-runnable sample requests + today's expected answers per environment (X-Road
                        #   adapter first), with xroad-smoke.sh; see its README for how to add a case
docs/confluence/        # Confluence (wiki.kemit.ee, space EFTI) pages are GENERATED from repo Markdown
                        #   (deployment guide, user guide) by scripts/confluence-sync.py — edit the
                        #   Markdown and re-run it; never edit those pages in Confluence. See its README.
```

## Registries (ADR-011) — a static file server, not a table and not an API

The gates/platforms/authorities registries have **one store**: the git folder `registry/`. There is no
database representation — `gates`, `platforms`, `authorities`, their read models and the
`gate_status`/`authority_status` types were **dropped** (`20261009-drop-registry-tables.sql`).

- **The sources are YAML**: `registry/gates|platforms|authorities/<id>.yml` (14 files), file name must
  equal `id`, certificates as YAML literal blocks (`|`), and a platform's credential as **plaintext
  `apiKey`**. Format + per-field tables: `registry/README.md`. Rationale and section numbers:
  `docs/architecture/decisions/011-registries-as-signed-config.md` — §1 sources (files, not tables),
  §3 the delivery (YAML → build-time JSON → static nginx), §4 no database tables, §5 plaintext
  credential, §7 no tombstone. Its §2 (release-time signing) and §8 (the manifest hash in
  `constants.ini` for drift detection) are stated requirements that are **not implemented yet**.
- **`scripts/registry-to-json.py` (PyYAML + `cryptography`) is converter *and* validator**, and it runs at **image build
  time**: `docker/registry/Dockerfile` is two stages (`python:3.13-alpine` + PyYAML/cryptography → `nginx:stable-alpine`).
  It checks required keys, that every scalar is a **string** (an unquoted `registryCode: 70000099` or
  `countryCode: NO` would become an int/bool that the DSL's `===` never matches), `id` vs file name,
  the `status` enum, `countryCode`, absolute http(s) URLs, PEM shape, `subsets` codes (no duplicates),
  `headers` as string→string, unknown keys, ids that are not plain ASCII (`^[A-Za-z0-9][A-Za-z0-9._-]{0,63}$`), case-insensitive duplicate ids, a platform `apiKey` shared
  by several files (the guard would 403 both) and stray non-`.yml` files, and any failure fails the build.
  `tests/registry/test_registry_to_json.py` (unittest) covers these rules and runs in both CI jobs. CI runs the same converter
  with no `--out` (both `.github/workflows/e2e.yml` and `.gitlab-ci.yml`), so a bad registry fails CI
  without a Docker build. **Fail-closed therefore moved from container start to build time.**
- **Absent and `null` optional keys are omitted** from the generated JSON rather than emitted as `null`.
  Empty collections are *not* absent: `subsets: []` ("entitled to nothing") and `headers: {}` are kept.
- **There is no application server and no runtime mount.** `docker/registry/serve.py` is deleted; stock
  nginx serves `/<type>.json` (the whole registry as one array), `/<type>/<id>.json` and `health.json`
  from `/usr/share/nginx/html` on port **8080** (`[#REGISTRY_URL]` unchanged), with
  `Cache-Control: no-store`, no autoindex and a JSON 404 body. `health.json` + the nginx healthcheck
  keep `depends_on: registry: service_healthy` working for `ruuter` and `edelivery`.
- **No mount means the registry is part of the image**, so every deployment with its own gates,
  platforms and authorities must **build its own image** (`registry/` is replaced before `docker build`).
  Platform API keys therefore live in **image layers** (hence in image storage, the SBOM and trivy
  scans); there is no mount and no Secret that could hold the keys instead (ADR-011 §3/§5). Footgun: an image built
  from this repo serves the **DEV fixtures** (`EU-EE`, `EU-MOCK`, `mock` with the plaintext
  `mock-secret-key`, and the `auth-*` test authorities), so a production deployment must not use it
  unmodified.
- **Per-entity files are named with the lower-cased id** — a static server is case-sensitive, but ids
  used to be `CITEXT`. The DSL lower-cases the id before every by-id request (7 sites), so `EU-EE`,
  `eu-ee` and `Eu-Ee` all still resolve; only a *direct* manual fetch must be lower-case
  (`GET /gates/EU-EE.json` is a 404).
- **...and it is a secret store.** ADR-011 §5 amends ADR-004: Ruuter's expression engine has no hash
  function at all (verified: no `crypto`/`crypto.subtle`/`TextEncoder`/`atob`), so the platform key
  cannot be SHA-256'd in the DSL. The key is therefore plaintext in the file and compared verbatim.
  Consequences that must not regress: the `registry` image has **no published port** (same posture as
  resql) and must never be proxied or ingressed; the admin platform routes **strip `apiKey`** and return
  a derived `hasApiKey`; `platforms/.guard.yml` strips `apiKey` from the `${platform}` it passes to
  handlers.
- **It does no filtering, no auth and no lookups.** The `status` checks, the `X-Api-Key` comparison and
  the authority `registryCode` ambiguity rule live in the Ruuter DSL. The whole-registry documents exist
  because **Ruuter has no loops** — a list or a by-code lookup cannot be assembled from N file fetches.
- **Turvis trust view (A9; ADR-011 amendment "Täiendus: Turvise usaldusvaade", #316; Turvis SPEC
  §7.2–7.4 in `docs/specs/turvis/SPEC.md`).** `registry/` stays the only hand-edited source of peer
  identity/status/certificate; Turvis never reads the `registry` service (it serves plaintext platform
  `apiKey`s, §5) and gets only a **generated, allowlist-filtered `turvis-trust.json`** built from the
  same revision as a separate artifact. Implemented by #315: the converter builds the view on **every**
  run (so plain validation covers it), `docker/turvis-trust/Dockerfile` + compose `turvis-trust` serve it
  (internal only, no consumer yet), the `registry` image's `health.json` carries the same `generation` as
  `trustViewGeneration`, and `SOURCE_REVISION` (build arg) must be passed identically to both images (GitHub Actions does; the
  GitLab `builds:` pass none yet, so it reads `unknown` there). The `turvis-trust` build stage copies only
  `registry/gates` and `registry/trust-anchors` (no platform `apiKey` in its layers) and the final image
  serves only `turvis-trust.json` + `health.json`. Trust anchors must be CA certificates; two gates sharing a
  certificate (the dev `EU-EE`/`EU-MOCK`) only print a converter WARNING.
  Fields come from an allowlist; `verified_identity` = the gate `id`; optional `registry/trust-anchors/<alias>.pem`
  and per-gate `allowedChainAnchors` (view-only, stripped from the registry JSON). Status is
  `ONLINE`/`DISABLED` with **deny wins** across edelivery's registry view and Turvis's view; pinning is
  the per-party default, chain of trust is per-party data (`allowed_chain_anchors`). Phase-2 integrity
  (release signing §2/§8 vs an A3 signed manifest) is **open**; Phase 1 is only a `generation` hash check,
  not a signature. `eDeliveryCert` stays optional: a certless gate is left out of the view (as of the
  AS4 party map), an existing unparseable/expired/not-yet-valid one fails the build. `.pem` is accepted only under
  `registry/trust-anchors/` (elsewhere still a build failure). Generations may differ temporarily
  (accepted, 5-minute alert, each side decides on its own view). A registry edit needs both images
  rebuilt (`docker compose up --build registry turvis-trust`). The dev gates `EU-EE`/`EU-MOCK` share one
  certificate valid until 2027-08-25: after that the converter (and CI) fail until it is replaced.
- **A registry edit needs `docker compose up --build registry`**: the JSON is generated and validated at
  build time, so `restart` alone applies nothing and `compose.override.yml` has no `develop.watch` entry
  for it any more (there is no mount to sync).
- **There is no HTTP write path.** The admin `POST`/`PUT`/`DELETE` routes for these three registries —
  including `ping` and `api-key` — do not exist, and neither do their ReSql endpoints. Only `GET`
  remains, and the Admin UI is read-only for them. `users` and `consignments` keep their admin writes.
- `status` is registry-owned: gates/platforms are `ONLINE` or `DISABLED`. `DISABLED` is a full stop
  everywhere: not in the search fan-out, cannot authenticate (`platforms/.guard.yml`),
  `dataset-local`/`follow-up-local` answer 404 as for an unknown id, and `edelivery`'s
  `RegistryClient` leaves it (and a gate without `eDeliveryCert`) out of the AS4 party map. **Authorities have no
  status at all** — a file's existence *is* the authority being active. There is no `DELETED` value and
  no tombstone: deleting the file removes the entity, so lookups 404 and guards deny, and the id (and an
  authority's `registryCode`) become free again. Git history is the only record.
- No ping job: the admin ping routes, the CronManager job definition, `edelivery`'s internal
  `POST /api/v1/ping/:partyId` and `gates.last_ping_at` are all gone.
- Detected at build time, not at startup, not by tests: a bad field name/typo in a registry file fails
  the converter (which names the file and the field, because the loader rejects unknown keys) and with
  it the image build — nothing is validated at runtime, because there is no runtime code.

## Nginx proxy (UI)

The UI container (`docker/ui/nginx.conf.template`) is the public edge and proxies browser requests:

| Location | Backend | Purpose |
|----------|---------|---------|
| `/admin/` | `http://ruuter:8086` | Admin API — read-only registries (gates, platforms, authorities) + users/consignments |
| `/auth/` | `http://ruuter:8086` | Authentication (user, callback, logout); `/auth/dev-login` is **404** here (local dev/CI call Ruuter directly). `/auth/callback`: GET is the SPA page, POST goes to Ruuter |
| `/platforms/v1/` | `http://ruuter:8086` | Platform API (`X-Api-Key`) |
| `/developer/` | `http://ruuter-xroad-mock:8088` | Public X-Road developer mock |
| `= /tim/auth/login/tara` | `http://tim:8085` | Login start. Everything else under `/tim/` is **404** |
| `/efti/` | — | **404**: gate-internal (ADR-006) |
| `/tara/` | `https://tara-mock:8080/` | TARA OIDC mock (removed from the image when `VITE_USE_PROD_TARA_URL=true`) |
| `/` | static files | SPA fallback to `index.html` |

Security headers (CSP, HSTS, ...) are in `docker/ui/security-headers.conf`, included at server level; a
location with its own `add_header` must `include` it again. The CSP allows only same-origin resources and no
inline styles/scripts, so the UI loads nothing from third parties (Roboto comes from `@fontsource/roboto`,
`assetsInlineLimit: 0`). Proxied API locations drop the `Cookie` header (the app uses no cookies). The UI logs
out after 30 minutes of inactivity per tab (`code/ui/src/api/idleLogout.ts`; client-side only, the server
does not track inactivity; duplicated tabs share one token). `tests/http/ui-edge.http` checks
headers and the closed paths. There is **no rate limiting** here (the client IP behind the ingress is not
configured). `registry` and `turvis-trust` run as non-root (`nginx-unprivileged`); `ui` still starts as root.

TARA redirect URI: the UI sends TIM the value of the `TARA_REDIRECT_URI` env var of the `ui` container (nginx renders it into `/runtime-config.json` from `docker/ui/nginx.conf.template` at start; read by `code/ui/src/api/runtimeConfig.ts`), so the exact URL registered at RIA comes from the deployment (chart), not the image. Unset → `<origin>/auth/callback/` (trailing slash, as RIA registers it). The SPA route is `/auth/callback` (with or without a trailing slash; nginx serves `index.html` for it ahead of the `/auth/` Ruuter proxy), and the same URL must be in TIM's `allowed_redirect_uris` (`docker/tim/tim.yaml`).

The UI API client (`code/ui/src/api/api.ts`) uses `/admin/v1/` as the default prefix. Paths starting with `/` (like `/auth/callback`) are used as-is, routing to the `auth` project.

## DSL conventions (Ruuter)

- Routes map 1:1 to file paths: `GET /admin/v1/gates` → `DSL/Ruuter/admin/GET/v1/gates.yml`
- Auth routes: `POST /auth/callback` → `DSL/Ruuter/auth/POST/callback.yml`
- Internal routes: `POST /efti/internal/check-admin-authority` → `DSL/Ruuter/efti/POST/internal/check-admin-authority.yml`
- Constants from `constants.ini` referenced as `[#VARIABLE]` (e.g., `[#OWN_GATE_ID]`, `[#EDELIVERY_URL]`)
- Request data: `incoming.body`, `incoming.headers`, `incoming.params.pathParams`
- `body` and `headers` are never null in Ruuter, no need to check for these
- `allowed_body: [xml]` — wraps raw XML body as `incoming.body.xml`
- **Input contract** (`declaration:` + `validate_input`, checked by `scripts/validate-dsl.py`; Ruuter's own `dsl-lint` runs alongside it). Every route in the six projects declares its inputs and enforces the required ones. On `ruuter:0.14.0-rc` (issue turnerrainer/Ruuter#75 landed in 0.9.12-rc):
  - `declaration.description` — documents every expected body field / header / query param and which are optional.
  - `declaration.allowlist.body` structured entries — `required: true` → missing field is a **400** (`{"error": "Field missing: X"}`, before the first DSL step); `required: false` / unset → optional. Body `type:` is wire-enforced (`400` on mismatch). `additive: true` keeps undeclared fields visible; `strict: true` rejects them. Legacy flat `allowed_body: [x]` = every listed field required.
  - `allowlist.headers` / `.params` — filter + OpenAPI only (presence not wire-enforced on a terminal DSL). The guard chain runs on the **raw** request, so a route allowlist can no longer strip a header its guard reads — but a *handler* that reads several headers still needs each one listed or it's stripped from its view, so we still keep header docs in prose, not `allowlist.headers`.
  - `allowlist.required_one_of` (per section) — OR-of-alternatives; enforced (→ 400) on both routes **and guards**.
  - `validate_input:` / `check_input:` — still the way to return a **domain** error code (`MISSING_SUBSET`, `FORBIDDEN_SUBSET`, `BAD_REQUEST_GENERAL` + a helpful `detail`) instead of the engine's generic `{"error": "Field missing: X"}`, and for cross-field / non-empty checks. Every body-reading route has one **or** an `allowed_body` / `allowlist.body`.
  - `.guard.yml` — **prose `declaration.description` only, no `allowlist`.** A guard's `required: true` / `required_one_of` is enforced by the engine as a **400 before the guard's own steps** — but a missing credential must be **401** (`000-auth-guards.http`), which only the guard's `switch` steps return. The guard's steps are its contract.
- **Audit-clean declarations** (`dsl-lint --audit` reports 0 warnings, enforced as errors in CI): every route sets `internal: false` (explicit, same as the framework default), declares `returns:` (`[]` for empty/XML/plain-text bodies), and lists every `${incoming.body|params|headers.*}` it reads in `allowlist.*` with `type:` on body fields. Routes whose allowlist is only documentation add `additive: true` so nothing is stripped (`pathParams` is declared under `allowlist.params` for the same reason). Body `type:` is wire-enforced, so a wrong type is the engine's generic 400, not a domain error code.
- `wrapper: false` — always return raw response (not JSON-wrapped)
- `next:` step declaration is optional if it should advance to the next step in the file; otherwise, `next:` is required to call a specific step; `next: end` stops execution
- `template: api/v1/foo` — call another DSL file as subroutine, works only in the same top-level Ruuter project. Since Ruuter 0.9.11-rc it **runs the target's guards** against the child context — forward the credential explicitly (`headers: {x-internal-service-token: "[#INTERNAL_SERVICE_TOKEN]"}` on the template step), as the G2G `-xml` wrappers do.
- **Each top-level dir under the DSL mount is a Ruuter project** (`auth/`, `admin/`, `efti/`, `platforms/`, `mock-platform/` in the main Ruuter; `xroad/` in `DSL/Ruuter-xroad`, served by its own `ruuter-xroad`). `dsl.project:` in `ruuter.yaml` does not gate loading.
- Ruuter runs `turnerrainer/ruuter:0.14.0-rc` (`docker/ruuter/Dockerfile`, `docker/ruuter-xroad-mock/Dockerfile`). 0.9.12-rc resolved the `declaration.allowlist` contract (issue turnerrainer/Ruuter#75): guards run before allowlist stripping, `required: false` honoured, missing-required → 400, body `type:` enforced, `allowlist.required_one_of`, guards can carry enforced declarations. 0.9.13-rc fixed **issue turnerrainer/Ruuter#79** (reporter: @sviljus) — a `guard → template: → same-guard` chain recursed forever and aborted the process; now a per-request guard stack skips an already-running guard and `MAX_GUARD_DEPTH = 32` caps exotic cycles. 0.9.14-rc ships `dsl-lint` / `dsl-test` inside the runtime image (`/usr/local/bin/`, issue #83) and drops the `"null"`-string template header (#85). 0.9.15-rc fixed **issue turnerrainer/Ruuter#89** — `http.*` transport failures (connection refused, DNS, TLS handshake, read/write timeout) are surfaced in-band as `result.response.status == 0` with `result.response.error` in `{timeout, connect, request, body, decode, unknown}` instead of aborting to a generic 500, so a `check_*` switch can return a semantic 502; policy-level pre-flight rejections (SSRF, host-allowlist, malformed URL, size cap) still raise. `/_/openapi.json` is admin-gated (`RUUTER_ADMIN_ENABLED`, unset here). 0.10.1-rc adds graceful SIGTERM/SIGINT shutdown (in-flight requests finish before exit) and a multipart part-count/per-part-size cap (`multipart_max_parts` default 100, `multipart_max_part_size` default 4 MiB, both `null`-able) that returns `413` — moot here since no DSL route accepts multipart bodies (AS4 multipart is terminated by the Kotlin `edelivery` service, not Ruuter). 0.11.0-rc adds three additive DSL primitives: `parallel_http` step (bounded concurrent fan-out with `collect_ok`/`collect_all`/`first_n` aggregation), `detach` step (continue work after the response is sent) and `declaration.proxy` (streaming byte-identical pass-through proxy for `multipart/related`, bypasses the global 16 MiB preflight in favour of its own `max_body_bytes`). `parallel_http` + `detach` are now used by `efti/POST/api/v1/authority/search.yml` for the K4 cross-gate fan-out (ADR-013); `declaration.proxy` is still unused. 0.12.0-rc adds `declaration.internal: true|false` (a DSL resolving to internal returns **404** on external HTTP, not 403; `template:` sub-calls and self-call-shortcircuited `http.*` bypass the gate) with a three-level fallback (per-DSL field → `declarations.default_internal` in `ruuter.yaml` → framework-default `false`), plus `declarations.missing_internal_policy` (`silent`/`warn`/`error`) and `dsl-lint --require-internal-explicit` — all additive, no wire change on upgrade unless we opt in; not yet used by our DSLs. 0.12.1-rc adds the admin-gated `GET /_/audit/dsl` self-audit endpoint + `dsl-lint --audit` (same engine, declaration-completeness / allowlist-drift / security-posture findings) and promotes two parse-time errors: `declaration.strict: true` with no allowlist, and `allowlist.required_one_of` naming a field absent from this DSL's own allowlist. 0.13.0-rc added opt-in OTLP trace export (only with `OTEL_EXPORTER_OTLP_ENDPOINT` set, which we do not set) and updated the TLS dependencies. 0.14.0-rc stops step logs from echoing constants (`[#TOKEN]` in a `switch`, `log`, `return`, `http.*` url or `state.*` is logged symbolically, wire behaviour unchanged) and adds a boot preflight that, with `APP_ENV`/`ENVIRONMENT`/`DEPLOY_ENV` = prod/staging/test, refuses to start (exit 78) on banned default secrets or demo tokens in the config/DSL; unset it only warns.
- Guard files (Ruuter ≥ 0.9.7-rc) — every `.guard.yml` walking up from the route's directory runs, outermost-first, all must pass:
  - `<project>/.guard.yml` (**project-level**, Ruuter #39) — one file for every method in the project. Used for `admin/`, `platforms/`, and `xroad/` where the whole surface has one auth posture.
  - `<dir>/.guard.yml` (**directory-level**) — applies to every route at/under that dir. Used where posture varies by method/subtree (`efti/`).
  - `declaration.override_ancestors: true` on a nested guard **replaces** all ancestor guards (incl. project-level) for its subtree — used by `xroad/GET/health/.guard.yml` so the health probe is not forced to send `X-Road-Client`.
  - A guard may `assign` vars the handler then reads (`${caller}`, `${authority}`) — the same execution context flows through. Prefer this over a handler re-calling `check-*-authority` just to get the caller row.
  - Per-route sibling guards (`<route>.guard.yml` next to `<route>.yml`) — not used here; behaviour is version-specific (broken in 0.9.4-rc, fixed in 0.9.6-rc #41).
  - `template:` calls invoke the target handler as an engine subroutine and, since Ruuter 0.9.11-rc, **run the target's guards** against the child context (pre-0.9.11 they bypassed guards). The G2G `-xml`/`-local` wrappers forward `x-internal-service-token` on the template step so the callee's `efti/POST/api/v1/.guard.yml` passes — this stays load-bearing after #79 (0.9.13-rc): #79 only skips a guard **already on the execution stack**, i.e. a `template:` *inside a guard*. Our `template:` steps sit in route bodies, where the entry guards have already popped, so the child guard runs fresh.
- Guard map (see `docs/specs/permissions-matrix.md`):
  - `admin/` GET/POST/PUT/DELETE = authenticated (`check-admin-authority`) — one `admin/.guard.yml` covers all methods. For gates/platforms/authorities only GET exists ([ADR-011](docs/architecture/decisions/011-registries-as-signed-config.md) §4/§6 removed the write routes and the tables), so the method list is wider than the actual registry surface by design.
  - `auth/` POST = public; `auth/` GET = any authenticated user (`check-user-authority`). `dev-login` returns 404 unless `DEV_LOGIN_ENABLED=true` and refuses (400, audited) any `personalCode` that is not a valid Estonian personal code (11 digits, mod-11 check digit); the Docker build default is false, only `compose.override.yml` opts in for local development/CI.
  - `efti/api/v1/**` (all of it — GET, POST, and `authority/`) = **gate-internal only**, matching `X-Internal-Service-Token` (ADR-006). No TARA/JWT path anywhere under `efti/api/v1/`, not even as a fallback — this surface is reached only by other gate components (the X-Road adapter today; edelivery for the G2G-inbound `-xml`/`-local`/`ping`/`search-xml` routes; G2G inbound proper is earmarked) over the internal network, never directly by a human. `efti/GET/api/v1/test/.guard.yml` overrides back to public for the diagnostic endpoints (`baasikontoroll`, `lubatud`, `piiratud`). The token is a generic internal-service credential — `core` stays X-Road-unaware; the X-Road adapter resolves the organisation from `X-Road-Client` and enforces the authority's `subsets` (read from the registry) before forwarding. Deny is the fall-through: an absent or empty header can never match, even if the constant were unset. The Kotlin services (`InternalServiceTokenAuth`) likewise fail closed on an empty token; only `compose.override.yml` (local development/CI) defaults `INTERNAL_SERVICE_TOKEN` to `dev-internal-service-token-change-me` for the Kotlin services that take it (edelivery, xml-mapper), so `compose.yml` alone (production-like) never ships a known token.
  - `platforms/` = platform `X-Api-Key`, compared in plaintext against `registry/platforms/*.yml` (served as `/platforms.json`; ADR-004 as amended by ADR-011 §5: Ruuter has no hash function, so the SHA-256 rule was dropped). Only `ONLINE` authenticates; the guard strips `apiKey` from the `${platform}` it hands to handlers. Internal eDelivery calls require a non-empty service token plus `X-Platform-Id` (the original inbound sender, response-key `receiverId`). Both upload forms check the mapped UIL against the resolved platform and `OWN_GATE_ID`. The XML wrapper forwards the incoming credentials and owner rather than replacing an API key with the service token. Guards require actual arrays and exactly one identity; a non-array ReSql body cannot fail open.
  - `xroad/` = `x-road-client` member code resolves to exactly one authority in `registry/authorities/` by `registryCode` (ADR-006/ADR-011; authorities have no status). One project-level `xroad/.guard.yml` for both methods; it `assign`s `${authority}` for handlers. **Deny is the fall-through branch** and each accept path an explicit positive condition, so a non-array ReSql body cannot fail open. `xroad/GET/health/.guard.yml` uses `override_ancestors` to stay public (the `efti` probes have no ancestor guard and need none). **`/xroad/**` is served by its own Ruuter on port 8087 — the ingress MUST NOT expose it; only the Security Server may reach it.** `ruuter-xroad.yaml` sets `internal_requests.allowed_urls` to exactly the four origins the DSL calls (registry:8080, resql:8090, ruuter:8086, xml-mapper:8082; origin match, a disallowed URL raises a 500 instead of a `status == 0` response), and `constants-xroad.ini` holds only those URLs plus `INTERNAL_SERVICE_TOKEN` (it must equal the value in `constants.ini`), never `TIM_ADMIN_TOKEN`/`ARCHIVE_OPS_TOKEN`. It is mounted read-only like `constants.ini`, so a change needs `docker compose restart ruuter-xroad`; `ruuter-xroad.yaml` is `COPY`-ed (`docker compose up --build ruuter-xroad`). Keep `allowed_urls` and `constants-xroad.ini` in step. **OpenAPI:** `GET /xroad/provide/openapi` (public, the Security Server reads the service description without `X-Road-Client`; `xroad/GET/provide/.guard.yml` uses `override_ancestors`) serves the provider-side description with `servers: /xroad/provide` and paths `/v1/*` plus `/openapi`. Because that override also drops the project guard for `GET /xroad/provide/v1/**`, `xroad/GET/provide/v1/.guard.yml` is a copy of `xroad/.guard.yml` with `override_ancestors: true`; `scripts/validate-dsl.py` fails CI when the two differ. The route is **generated** by `scripts/sync-xroad-openapi.py` from the one hand-edited source `docs/developer/x_road_openapi.yaml` (never edit `DSL/Ruuter-xroad/xroad/GET/provide/openapi.yml`; both CI jobs run `--check`). Changing an xroad route means updating that source and re-running the script. The consumer URL is `/r1/EE/GOV/70001231/efti-gate/efti/v1/<operation>` (PR-REST §4.1: one OpenAPI service, code `efti`, service URL `<host>/xroad/provide`; the source's paths are the provider-side `/v1/<operation>`). Polling (`search`, `transport-means` `allgates`): the first response carries `x-search-id` (= that call's `X-Road-Id`, core's search key) with `x-poll-more: true`, and the adapter writes an owner marker row `search_results.search_id = owner:<id>` (body `{owner: registryCode}`, existing `insert_search_complete`, no schema change); a poll sends `{poll: true, searchId}` under a fresh `X-Road-Id`, a non-UUID `searchId` is 400, and an unknown/expired/foreign one answers empty with `x-poll-more: false`. Externally the Security Server reaches it at `https://eftidev.xtpnl.kemitaws.ee/xroad/provide` (prefix routed to `ruuter-xroad:8087` without a path rewrite), e.g. `.../xroad/provide/openapi`.
  - do not leave comments in DSL files/code that belong to commit messages

## SQL conventions (ReSql)

- Runtime: `turnerrainer/resql:0.6.0-alpha`, distroless UID 65532. Use `/app/resql health --url http://127.0.0.1:8090/health`; no shell/curl is available. Config/SQL files must be readable by UID 65532. 0.4.3-alpha is additive only (new `Traceparent` response header, truncated error messages for oversized URL paths, graceful DB-pool close on SIGTERM) — no config or wire changes needed on our side. 0.6.0-alpha adds opt-in OTLP trace export (not enabled here).
- ReSQL requires a bearer token on every query (`security.inter_service_token_env: RESQL_INTERNAL_TOKEN`; `/health` stays open for the probe). Every caller sends `Authorization: Bearer <token>`: the Ruuter DSLs (`Authorization: "Bearer [#RESQL_TOKEN]"` in every `[#RESQL_URL]` `headers:`; `RESQL_TOKEN` in `constants.ini` and `constants-xroad.ini`, same value), `ResqlClient` (edelivery, env `RESQL_INTERNAL_TOKEN`; sends no header when it is empty) and `tests/*.http` that call ReSql directly (`{{RESQL_INTERNAL_TOKEN}}` from `tests/http-client.env.json`). `.env` holds the dev value for compose (resql, edelivery). A new DSL step that calls ReSql must carry the header. ReSql refuses to start on a non-loopback bind without this or `security.trust_network: true`. Its local published port binds to 127.0.0.1. Non-2xx query responses carry `[]` plus `X-Resql-Error-Code` / `X-Resql-Error-Message`; check status before empty-row semantics.
- TIM uses `0.5.0-alpha` (it refetches the provider JWKS on an unknown `kid`, so a TARA key rotation does not break logins; session/JWT cookies are `SameSite=Strict`, irrelevant to our Bearer flow). With `APP_ENV=prod|production|staging|stage` it refuses to start (exit 78) without a `TIM_DATABASE_PASSWORD` env var or with a `TIM_ADMIN_TOKEN` under 128 bits of entropy; unset `APP_ENV` only warns. The Docker Hub tags `tim:0.6.0-alpha`/`0.7.0-alpha` are purged failed publishes, never use them. It has required introspection client auth. Provision `TIM_INTROSPECT_RUUTER_SECRET` outside local development. Existing `/jwt/userinfo` calls use the compatibility gate's default-off posture. **0.4.1-alpha's container is distroless** (`gcr.io/distroless/cc-debian12:nonroot`, UID 65532 — matches ReSQL's own posture above) — `docker/tim/Dockerfile` no longer runs an entrypoint script or `apt-get`; a separate `tim-init` service/container (`docker/tim-init/`) does the CA-trust wait/import (TARA-Mock's self-signed cert is written to a bundle at `/tim-ca-bundle/ca-bundle.pem`, and TIM is pointed at it via `SSL_CERT_FILE`, since there's no OS trust store to run `update-ca-certificates` against) and RSA JWT-key generation into shared volumes *before* the `tim` service starts (`depends_on: tim-init: condition: service_completed_successfully`); the healthcheck uses the `tim healthcheck` subcommand instead of `curl`.
- Ruuter 0.10.0 defaults inbound requests to 30 seconds; `ruuter.yaml` raises this to 90 seconds for the 65–70-second G2G timeout ladder. Upstream response bodies default to a 16 MiB cap.

- Files in `DSL/Resql/efti/POST/` are served as `POST /efti/<filename_without_ext>`
- YAML header comment declares `description` and `params`
- Reads resolve "latest row per logical id" either with `SELECT DISTINCT ON (id) … ORDER BY id, created_at DESC` (fine when a `WHERE` already narrows to one id / a small set) or, on the search hot path, by filtering the base table first and then a self-correlated `NOT EXISTS` "no newer row" anti-join (ADR-009, `get_consignments.sql`). A bare `DISTINCT ON` over the whole table before any filter materialises the entire latest-per-id set every call — see `docs/performance/askend_perf_verification/`.
- The `app` role has only `SELECT, INSERT` — no UPDATE, no DELETE
- Cross-gate search state (`search_results`, K4/ADR-013) is append-only and ephemeral: `insert_search_pending` / `insert_search_complete` write rows (`pending` → `complete` with a JSONB `ConsignmentRow[]`), `get_search_result` reads the latest per `search_id`, and `delete_expired_search_results` (db_archiver role, via `POST /ops/v1/purge-search-results`) purges rows older than `keepMinutes` (default 10). It is not `async_responses`, which is a 1:1 claim/drain hand-off for AS4 replies.
- Resolve latest rows before filtering mutable credentials, status, registry code or identifiers. An identity change must not make historical credentials current again. User rename preserves `secret_hash`, `is_active`, `token_revoked_at`; changing `tara_sub` sets a revocation cutoff.
- Latest ordering is `created_at DESC, revision DESC`, including the search anti-join. `20260914-latest-row-order.sql` adds identity revisions and serializes registry appends with advisory transaction locks, preserving inactive users/revocation markers, deleted registry entities and newer API keys; `20261008` narrowed the `DELETED`-reactivation guard to `users`, and `20261009-drop-registry-tables.sql` (ADR-011 §4) then dropped `gates`/`platforms`/`authorities` and their read models entirely, leaving `protect_registry_append()` covering `users` only. `DSL/Liquibase/init.sql` is the consolidated empty-database schema; keep it synchronized with DDL migrations. Existing Liquibase installs use the unchanged master history (no checksum rewrites). Two changesets were edited after they had been applied (`000-extensions` gained the RDS role grants, `platform-api-key` lost its dev-seed changeset), so each carries a `validCheckSum` for the checksum already in `databasechangelog` (`9:8057bea1…`, `9:a2d7c039…`); never edit an applied changeset again, add a new one. Both CI jobs also run `python3 tests/sql/regression.py --init`.
- `follow_up_log` repeat handling (#354, covers the G2G/AS4 path and the Authority REST path; the X-Road route already answers a repeated `X-Road-Id` 409 from `request_id_cache` before it gets here, which also stays 409 after a failure): `follow-up-local.yml` writes a `PENDING` row first (`insert_follow_up_log`, key = the request's `x-request-id` when it is a UUID as `query_id`, destination platform, dataset request and `content_hash`, the SHA-256 ReSql computes over the JSON of `message`, `referenceIds` and `files`), forwards, then appends `DELIVERED` or, when the platform lookup or the forward fails, `FAILED` with a fixed `failure_reason`. The `follow_up_log_once` BEFORE INSERT trigger (advisory lock per query id, `revision` for the order, READ COMMITTED assumed) skips a `PENDING` row when the latest row of the same follow-up is `DELIVERED` or a `PENDING` younger than 120 seconds, so the insert returns no row; `get_follow_up_state` then tells the cases apart: `DELIVERED` is answered **200** with the uil and not forwarded, anything else is **409** `FOLLOW_UP_IN_PROGRESS` (the `-xml` wrapper and `authority/follow-up` pass it on, a template call returns only the body). A `FAILED` row, a `PENDING` older than 120 seconds (the node died) or other content lets a retry through, so a success is never answered for a message that was not delivered. Known limits: a retry that waits out the 120 seconds while the first attempt is still running can deliver twice (at-least-once, never lost); a lost `DELIVERED` write leaves `PENDING`, so a retry is 409 for 120 seconds and then delivered again; without a UUID request id nothing is deduplicated; the sender is not part of the key (the row stores the destination gate as `requesting_gate_id`), so a peer that reuses a fixed id only loses its own repeated follow-ups. `dsl-test` cannot match a request body or mock a platform's own URL; `tests/http/follow-up.http` asserts the rows written (`PENDING,DELIVERED`, `PENDING,FAILED`) against the real stack.
- Equipment EQ uses GIN-compatible `array @> ARRAY[value]`; NE means not contained, with NULL arrays treated as empty. The existence check (`check_transport_means_registered.sql`) materialises index-filtered candidate keys and resolves each latest version via a self-table LATERAL lookup; the identifier projection (`get_consignments_by_transport_means.sql`) sorts the index matches in a subquery and applies the ADR-009 "no newer row" anti-join over that ordered stream up to its 50-row cut. Neither sorts the whole table; both are allowed under the no-cross-table-JOIN rule.
- `idx_consignments_created_latest (created_at DESC, revision DESC)` lets a broad `get_consignments` search walk newest-first and stop at LIMIT. GIN `@>` estimates a rare element at 0.5%, so an array EQ criterion would make the planner walk that index for an id that occurs once: `get_consignments` turns its sort key into an expression when any array criterion is EQ (the CASE folds at plan time, ReSql binds values), and `select_archivable_consignments` always orders by an expression. `python3 tests/sql/regression.py --init` and the E2E suite cover both.
- Every caller-controlled page is capped at 1000; negative limits/offsets clamp to zero. Registry pages explicitly order by id; log pages order by time and row_id. Consignment versions use `(platform_id, dataset_id)`; verification includes the owner, and admin deletion requires `platformId` and `gateId` query parameters.

## Database rules

1. **Append-only everywhere.** Every operational table is INSERT-only. "Updates" insert a new row with the same logical id; latest `created_at` wins.
2. **No JOINs on hot path.** Search columns are denormalised onto `consignments` directly — the rule targets *cross-table* joins (historically `consignments` → `gates`/`platforms`; those tables no longer exist). A self-correlated anti-join against `consignments` itself for append-only latest-row semantics (ADR-009) is allowed — the planner serves it as an Index Only Scan on `idx_consignments_dataset_latest`, not a materialised join.
3. **Archival by CronManager.** Non-latest rows moved by external Quartz scheduler — through **Ruuter + ReSql**, never a DB function or a foreign-data wrapper. Cold storage for `consignments` is a **separate PostgreSQL instance** (`archive-database` / DB `efti_archive`, table in `DSL/Liquibase/archive-init.sql` — plain types, no CHECK/FK, `row_id` PK). ReSql has a second datasource `archive`; SQL under `DSL/Resql/archive/` runs against it (`resql.yaml` `project_datasource_map`). CronManager calls `POST /ops/v1/archive-consignments` (`Authorization: Bearer ARCHIVE_OPS_TOKEN`, guard `DSL/Ruuter/ops/.guard.yml`; one batch per call, re-invoke until `candidates` is 0). The route carries rows between the datasources: `efti/select_archivable_consignments.sql` (superseded rows whose newer sibling is older than `olderThanDays`, default 2 — the current row incl. a `DELETED` tombstone never moves) → `archive/insert_archived_consignments.sql` (idempotent, `ON CONFLICT (row_id) DO NOTHING`) → `archive/verify_archived_consignments.sql` (read back from the archive DB) → **only on 100 % confirmation** → `efti/delete_consignments.sql`, a real DELETE guarded by `EXISTS (newer sibling)`. A mismatch logs `FAILED` and deletes nothing. `POST /ops/v1/purge-archive` → `archive/purge_archived_consignments.sql` (retention, `keepDays` default 2555). Full history: `GET /admin/v1/consignment-history?datasetId=…[&limit=&offset=]` — metadata only (no `xml`), each side (live, archived) paginated and capped at 1000, because an uploader controls how many versions a dataset has.
4. **Read models are INSERT-only generation snapshots (ADR-012).** Derivative tables `rm_*` carry a `generation`; `read_model_pointer` (INSERT-only, highest `revision` per `model` wins) names the current one. One SQL statement (`efti/refresh_consignment_counts.sql`) writes the snapshot and the pointer row atomically under an advisory xact lock, so readers see the old or the complete new generation. `POST /ops/v1/refresh-read-models` (CronManager, `ARCHIVE_OPS_TOKEN`) refreshes and then runs `efti/purge_read_model_generations.sql` (DELETE of generations older than `keepGenerations`, default 2). Reads (`efti/get_consignment_counts.sql`, served by `GET /admin/v1/consignment-counts`) select `generation = (latest pointer)` by primary key. Never route security-critical or verify-after-write reads through a read model; registry data is not a read model — it is baked into the `registry` image, so an edit applies only after `docker compose up --build registry` (and `edelivery` picks it up within `REGISTRY_REFRESH_SECONDS`). Authority consignment summary (`GET /admin/v1/consignment-summary?authorityId=&from=&to=`, manual inclusive day range over the registration day) reads `efti/get_consignment_summary.sql` from `rm_consignment_summary` (refreshed by `efti/refresh_consignment_summary.sql` via the cron route): the route resolves the authority and its `subsets` from the `registry` service (`GET /authorities/<id>.json`) and the query returns only the ungated total plus the dimensions of those subsets (EU02 dangerous goods, EU03 loading/unloading country, EU04 transport mode/type/registration country). Only `consignments` has read models now: `rm_consignment_counts`/`rm_consignment_summary` (the registry read models `rm_gates`/`rm_platforms`/`rm_authorities` were dropped with ADR-011 §4, and `POST /ops/v1/refresh-read-models` no longer refreshes any registry). Admin registry lists (`GET /admin/v1/{gates,platforms,authorities}` without an id) page the `registry` service's whole-registry document in the DSL. DENORM-1 border-check stays query-level (0.4 ms at 1M rows, `python3 tests/sql/regression.py --performance --rows 1000000`).

## Kotlin services

- Inbound `msh` errors log only a body fingerprint (`body_sha256`, size, content type, part count) plus a per-request `audit_ref`, never the body or the exception message; the exception goes through `Throwable.withoutMessages()` (class names and frames, no messages). The peer-facing reply is `soapFault(FaultReason)` (`SoapFaultReasons.kt`), a fixed bucket. `FaultReason` uses the reason codes of the Turvis contract (`docs/specs/turvis/SPEC.md` §5, ebMS codes from §13.2a): `XML_PARSE_FAIL`, `SIG_CRYPTO_FAIL`, `PAYLOAD_DECRYPT_FAIL`, `PAYLOAD_TOO_LARGE`, plus the local `UNSUPPORTED_MESSAGE`, `UNAVAILABLE` and `OTHER` that the catalogue has no code for (revisit at the Turvis cutover). Corrupt/truncated gzip is `XML_PARSE_FAIL`, an over-limit payload `PayloadTooLargeException` is `PAYLOAD_TOO_LARGE`; unknown classes fall back to `OTHER`. Add a new exception class to the mapping and its test. `scripts/validate-no-pii-log.py` also flags message-content variables (`payloadXml`, `decrypted`, `xml`, `body`, a peer's answer `resBody`/`responseBody`/`answerBody`) and `${x.message}` in a log call; a reviewed exception carries a `// pii-ok: <reason>` comment on the line. A value the peer wrote (`${header.x}`, `${routing.x}`, the receiver, the `responseKey`, a root tag, an encryption-method URI) goes into a log line only through `String?.logSafe()` (`TurvisAudit.kt`: `[A-Za-z0-9._:@/+=-]{1,200}`, else `?`, null `-`), and the validator flags a bare `${header.*}`/`${routing.*}` (#369). `LogCapture` (test) swaps klite's log stream, so a test can assert what an error line contains (`audit_ref`, `reason`, `turvis_audit_ref`, a body fingerprint) and what it does not.
- Legacy `msh` path (`EDeliveryRoutes`): a multipart with fewer than two parts or a first/last part of the wrong type throws `MalformedMultipartException` and is answered **400** with the `XML_PARSE_FAIL` fault (other rejections stay 500). Work dispatched after the 200 runs through `auditAsync(auditRef, name) { … }` (`AsyncHandlers.kt`): an exception is logged by class/frame with `audit_ref` (never the message) and counted in `edelivery_async_handler_failures_total_<FaultReason>` and written to `audit_log` (`action=as4.handler_failed`, `resource=as4_message`, `resource_id`=`audit_ref`, details = ids and the reason bucket only; `AsyncFailureAudit` via `ResqlClient.insertAuditLog`, best effort); there is no AS4 error signal towards the peer (the 200 is already sent; the peer's timeout/retry is the accepted answer, #343). `DbAsyncResponseProvider` counts waiter deadlines in `edelivery_async_response_timeouts_total`. `search.yml` writes a `search.no_peers` audit row and a WARN log when the registry yields no peer gate.
- An internal service's error answer never goes into an exception message: use `bodyOrThrowStatusOnly()` (`code/core/src/HttpResponses.kt`, status only) instead of klite's `bodyOrThrow()`, which writes `Failed with 500: <body>` into the message and keeps the body in `HttpException.body`; `validate-no-pii-log.py` (unit tests `tests/pii/test_validate_no_pii_log.py`, run in both CI jobs) fails on `bodyOrThrow()` (#357).
- A peer's HTTP answer to an outbound send is unverified peer text: a failed send logs and throws only its status, a reason name the gate knows (a `FaultReason`, as its own `soapFault` writes it, plus the `errorCode` attribute `EBMS:nnnn`; anything else, e.g. an unknown uppercase token such as an id number, is `unrecognised`), `body_sha256` and `body_size_bytes` (`EDeliveryClient.safeFaultReason`/`faultLine`, first 64 KiB scanned with non-backtracking regexes), never the answer or free text from it.
- The ebMS `MessageId` of an outbound user message is `<random UUID>@<own gate>`, new per send (HTTP retries reuse the same bytes); correlation is by `ConversationId`. Never derive it from the request id: turvis-mode duplicate elimination keys on (sender, `MessageId`).
- eDelivery renders String responses as raw XML (including the empty poll response), not JSON-encoded strings. Ruuter ≥ 0.10.0 decodes upstream bodies by their declared Content-Type.

- HTTP clients (`core/src/HttpTimeouts.kt`): every Kotlin client call sets an explicit request timeout — Ruuter 90 s (`RUUTER_TIMEOUT_SECONDS`), ReSql 30 s (`RESQL_TIMEOUT_SECONDS`), Registry 10 s (`REGISTRY_TIMEOUT_SECONDS`). `retryIdempotent` (2 retries, 100/200 ms back-off, IOException only; never on a timeout or an HTTP error status) wraps only the registry GETs; ReSql inserts/claims and Ruuter posts are not idempotent and are never retried.
- Framework: klite (lightweight, annotation-based)
- Build: Gradle multi-project under `code/`; `./gradlew <project>:test` for unit tests
- Source layout: `src/` for main, `test/` for tests (not standard `src/main/kotlin`)
- JVM 25, Kotlin 2.4.20
- Tests: JUnit 5, MockK, Atrium assertions
- Test JVM args: `-DENV=test -DOWN_GATE_ID=TEST`
- Logging: SLF4J via `klite-slf4j`; `LOGGER_CLASS` picks the implementation (`.env`, default
  `klite.slf4j.EcsJsonLogger` — ECS-shaped JSON lines, `trace.id` = the per-request virtual thread name
  klite already sets, so request-id correlation needs no manual MDC put/clear). `LOGGER_SERVICE_NAME` is
  set per service in `compose.yml`. Set `LOGGER_CLASS=klite.slf4j.StackTraceOptimizingLogger` for plain
  text instead.
- Metrics: `code/core/src/metrics/RequestMetrics.kt` is a klite `Decorator` registered in each service's
  DI registry *before* constructing `Server` (decorators are snapshotted once at construction); each
  Launcher also calls `metrics()` to expose `/metrics`. Scraped by the `prometheus` compose service.

## eDelivery / mock gate

- Gate-to-gate communication uses AS4 messaging via edelivery service
- edelivery party registry loads the **`ONLINE`** gates + platforms from the `registry` service (`RegistryClient`), refreshes every `REGISTRY_REFRESH_SECONDS` (default 10 s); a `DISABLED` party or a gate without `eDeliveryCert` is not an AS4 party
- Mock gate: register a second gate (e.g., EU-MOCK) with same `eDeliveryUrl` + `eDeliveryCert` as own gate; messages loop back to self
- Trust generation visibility (SPEC §7.4): `EDeliveryPartyRegistry` reads `trustViewGeneration` from the registry's `health.json` on every reload (`RegistryClient.getGeneration()`), `TurvisClient` reads `X-Turvis-Trust-Generation` from every answer and logs it as `trust_generation=` next to `audit_ref`. klite's `Metrics` has no labels, so both are gauges holding the first 48 bits of the hash (`registry.TrustGeneration.gauge`): `edelivery_registry_generation` and `edelivery_turvis_trust_generation`. The alerts `TrustGenerationMismatch` and `RegistryGenerationDivergence` live in `docker/prometheus/alert-rules.yml`; `alert-rules.test.yml` is run with `promtool` (image `prom/prometheus:v2.54.1`) in the `dsl-validate` job.
- No message bus: cross-node AS4 replies go through `async_responses` (`DbAsyncResponseProvider`: insert when no local waiter, atomic claim by `RequestKey`; `POST /ops/v1/purge-async-responses` via CronManager). `edelivery` reloads gates/platforms from the `registry` service every `REGISTRY_REFRESH_SECONDS` (default 10); admin DSLs do not notify.
- Cross-gate identifier search is Ruuter-owned (K4, ADR-013; the Klite `multiplexer` is retired): `efti/POST/api/v1/authority/search.yml` registers a `pending` row in `search_results`, `detach`es a `parallel_http collect_all` fan-out to every ONLINE peer via `edelivery /api/v1/send/{gateId}`, converts each FTI021 reply with `xml-mapper /search/response-to-json`, and writes the flattened `ConsignmentRow[]` as a `complete` JSONB row. A poll (`X-Request-Id` + `X-Poll: true`) reads the latest row, waiting ~30s while `pending`. Rows are purged by `POST /ops/v1/purge-search-results` via CronManager.
- Legacy inbound signature check (`SignatureValidator`): the parsed `eb:Messaging`, `eb:UserMessage` and `ds:Signature` must each occur exactly once (any namespace), `eb:Messaging` in the ebMS namespace directly under `env:Header` with `eb:UserMessage` as its child and the signature under `wsse:Security`; the Messaging `wsu:Id` and `cid:message` must be signed references; `wsu:Id`s are unique.
- Legacy-mode inbound `ConversationId` may be any string (ebMS3), 1–255 chars; blank/oversize is `XML_PARSE_FAIL`. `RequestKey`/Ruuter `x-request-id` stay UUID (non-UUID ids map via `UUID.nameUUIDFromBytes`, `MessageHeader.requestId`), the outbound message echoes the peer's own string (`UserMessageParams.conversationId`), and the legacy NRR receipt repeats each peer reference's transforms and `DigestMethod` from its `SignedInfo` (0 references is refused). The mapping is `ConversationIds` (only the canonical 8-4-4-4-12 hex form is a UUID, anything else is name-based), shared by the legacy, shadow and turvis paths (#392, #393).
- Handler routing: `EftiMessageHandlers` checks `receiverId == ownPartyId` to decide local vs remote processing
- **Turvis client (A9, #305a; contract `docs/specs/turvis/SPEC.md` §4/§5/§13).** `TurvisClient` (decrypt, verify, encrypt, sign over HTTP), `TurvisConfig` and `TurvisReason` are in `code/edelivery/src/edelivery/` and are wired only into the **inbound** `POST /services/msh` path (#305b-1, below); 305d (size, record-level audit fields) is not done, the legacy in-process crypto is untouched and `TURVIS_INTEGRATION_MODE` defaults to `legacy`. **Inbound in `turvis` mode (#305b-1):** `EDeliveryRoutes.msh` hands the raw body to `TurvisInbound.process` when `authoritative` (mode `turvis` only; legacy and shadow keep the in-process path, shadow is 305b-2). `MimeSplitter` is a byte-exact RFC 2046 splitter (no charset, XML or line-ending handling; boundary from the first non-empty body line (leading CRLFs tolerated like the legacy parser); max 16 parts; CRLF framing, a delimiter line with trailing text or a missing closing delimiter is `IllegalArgumentException`). `TurvisInbound` requires **exactly two parts** (a third, e.g. the legacy detached key part, never reaches Turvis, so it is refused instead of dropped; a 3-part peer does not work in `turvis` mode). Broken framing, a part count other than two and a foreign Content-ID are `MalformedMultipartException`, answered **400** with `XML_PARSE_FAIL` as on the legacy path. It sends the SOAP part and the attachment as received to `decrypt` (asked for **no** routing), passes the decrypt output **verbatim** to `verify` (policy `//eb:Messaging`, `//env:Body`, `cid:message`; no `claimed_signer_id`, the envelope is not read before verify), takes routing and signer from the **verify** response only, requires envelope `From` == `signer.verified_identity` (PartyId equality, else `SignerIdentityMismatchException`) and the response to cover the whole policy (else `SignaturePolicyException`), then gunzips the attachment (up to `TURVIS_MAX_PAYLOAD_MIB`, see Limits below). **Shadow inbound (#305b-2):** in `shadow` mode the legacy path stays authoritative and answers the peer; `EDeliveryRoutes.msh` records what it did in a `LegacyObservation` and, after the response, hands the same bytes to `TurvisShadow.compareInbound`, which runs `TurvisInbound.process` on its own virtual thread (never throws into the caller; at most `TURVIS_SHADOW_MAX_INFLIGHT` (1..64, default 8) comparisons at once, the rest are dropped and counted, never queued; each is bounded by the client's per-call timeout/retry budget). Compared: accept/reject outcome, reject ebMS code, signer identity vs the legacy sender, routing (these four kinds are **security**: counted in `edelivery_turvis_shadow_security_discrepancies_total`, which must stay 0 before promotion), decrypted attachment bytes, envelope modulo whitespace between elements, payload. A legacy refusal before any cryptography (unknown sender party) is `NotComparable` (skipped); a failure after legacy verification (unsupported root tag) still counts as accepted. Turvis unreachable / no verdict / contract broken is an **error** count, not a discrepancy. Routing covers the recipient, the conversation id (compared as canonical UUID) and the message id. Metrics (keys are name suffixes): `edelivery_turvis_shadow_attempted_total_inbound` (every comparable message handed to the shadow, before drops and errors), `edelivery_turvis_shadow_compared_total_inbound` (Turvis gave a verdict), `..._discrepancies_total_<endpoint>_<kind>`, `..._security_discrepancies_total`, `..._errors_total_<endpoint>_<kind>`, `..._skipped_total_<kind>`, `..._dropped_total`; each discrepancy also logs one line with ids only (`audit_ref`, endpoint, kind, `turvis_audit_ref`), never values or bytes. **Promotion rule** (SPEC 13.0, decided 2026-10-22, #308): over ≥ 14 days and ≥ 10 000 compared inbound messages, security discrepancies = 0, other discrepancies ≤ 0.01 % of compared, (errors + dropped) ≤ 1 % of attempted, and no error kind at 100 % for any peer (log-based: the skipped line carries `audit_ref` and `peer=<party id>`). `soap_xml` is not part of the gate (Turvis may legitimately rewrite namespace prefixes or `EncryptedData`). **The attachment must be gzip** (`CompressionType` `application/gzip`): an uncompressed attachment is `XML_PARSE_FAIL` in `turvis` mode (legacy accepts it, not fixed, #313); shadow reports it as `outcome_accept_vs_reject`. Turvis inbound accepts exactly two MIME parts (envelope + `cid:message`; a part with another Content-ID is refused); the legacy three-part external-key profile is not supported. `**Outbound in `turvis` mode (#305c-1):** `EDeliveryClient.send` asks `TurvisOutbound.requestMessage` (only when `authoritative`, i.e. mode `turvis`; legacy and shadow keep the in-process `EDeliveryMessageGenerator.requestMessage`, and there is **no outbound shadow comparison yet**, so the promotion rule covers inbound only). It gzips the payload, calls `encrypt` (profile `wss-encrypted`, fixed in code: no config can downgrade to plaintext; asks `wrapped_key_xml` + `encrypted_data_xml`), builds the unsigned envelope with `EDeliveryMessageGenerator.unsignedRequestEnvelope` (same `eb:Messaging` + empty body as the in-process path, plus a `wsse:Security` header that holds Turvis's fragments verbatim; Turvis inserts the `ds:Signature` as the last child of that header and changes no other byte, SPEC 4.2 "Signature placement"), calls `sign` (policy `//eb:Messaging`, `//env:Body`, `cid:message`, `attachment_bytes_b64` = the same gzip bytes that were encrypted, SPEC 9.1a) and checks with a byte guard (no XML parsing) that the signed envelope is the unsigned one plus one `Signature` element inserted before `</wsse:Security>` with every other byte unchanged (anything else is a `TurvisProtocolException`, counted as `turvis_protocol`; an answer identical to the input, which is what `turvis-mock` returns, passes only when `TURVIS_URL` has the mock host, `allowUnsignedEcho`), then returns the signed bytes to be put on the wire **untouched** next to the encrypted payload as the attachment. A failure (reject, Turvis unreachable, broken contract, refused credential) is counted in `edelivery_outbound_turvis_failures_total_<reason_code|turvis_unavailable|turvis_protocol|turvis_auth|internal>`, logged with the `audit_ref` only, and rethrown to the caller, so nothing is posted and nothing is dropped silently; encrypt is never retried here (the client follows SPEC 13.3); `EDeliveryClient.sendAndReceive` unregisters its waiter when the send fails; the public `requestMessage` has no profile parameter (plaintext is only reachable from tests). **Audit line (#305d-2, SPEC 13.7):** there is no message table; instead one `turvis_audit direction=inbound|outbound ...` info line per message (`TurvisAudit`) carries the `turvis_audit_ref_{decrypt,verify,sign,encrypt}`, `signer_identity`, `signer_cert_ski` and the routing ids plus `request_id` (inbound, the internal UUID of the conversation id, so an id shown as `?` can still be correlated) (inbound: after the receipt, `turvis_audit_ref_sign=-` when the receipt could not be signed; outbound: `request_id` and the party ids, written by `TurvisOutbound` when both calls succeeded). Ids only (no subject DN, payload or envelope); a value outside `[A-Za-z0-9._:@/+=-]{1,200}` is written as `?`, so a peer cannot forge a line or field. It is a log line, not a durable record: retention is the log platform's. **Gap (305d):** SPEC 13.3a's `OUTBOUND_FAILED` state visible in the admin UI does not exist yet; the caller's exception and the metric are the only signals. `EDeliveryRoutes.mshViaTurvis` looks the sender up by `signer.verifiedIdentity` (never by routing `From`), accepts any ConversationId string of 1-255 characters (`ConversationIds`: blank or longer is `XML_PARSE_FAIL`, the peer's own string is echoed in the answer), dispatches nothing before verify succeeds and answers **200 with the signed receipt (#305c-2)**: `TurvisOutbound.receipt` builds the `eb:SignalMessage` receipt with `EDeliveryMessageGenerator.unsignedReceiptEnvelope` from the verified routing's message id (`RefToMessageId`) and the references of verify's `signature_digests`: each `ds:Reference` is the element the peer wrote, returned by Turvis as `reference_xml_b64` (SPEC 4.1, #305e) and spliced in **verbatim**, `cid:message` included, so transform parameters (`InclusiveNamespaces PrefixList`) and the digest method are the peer's own; `ReferenceXml.decode` checks the shape without parsing XML (UTF-8, exactly one `Reference` element, no comment/PI/DOCTYPE/CDATA, at most 64 KiB; a missing or malformed field is a `TurvisProtocolException` at verify, before any dispatch; Turvis's `sign` parses the whole receipt and refuses a fragment that is not well-formed); edelivery computes and rebuilds nothing; the received message id is the only value written escaped, has it signed by `sign` (policy `//eb:Messaging`, `//env:Body`, no attachment) with the same byte guard and failure counting as an outbound message, and sends Turvis's bytes untouched. The receipt is signed **before** dispatch: if it cannot be (reject, Turvis down, guard refusal, no references) the peer gets **HTTP 503 with no fault** and nothing is dispatched, so the peer retries; a receipt failure of any kind (a Turvis reject with an ebMS code too, or a bug while building the envelope) is 503 without a fault, never a fault on the peer's message. **Real-peer check (#308):** the verbatim reference removes our side of the receipt-comparison risk, but only a real Turvis and a real peer prove that Turvis returns the element byte-faithfully and that the peer accepts the receipt; the mock builds it from the envelope text and proves shapes only. The mode is complete for the inbound/outbound/receipt paths but must still not be switched on before real-service interoperability. Failures: a reject whose reason has an ebMS code becomes a SOAP fault (`FaultReason` carries every peer-facing Turvis code, `FaultReason.ofTurvis`; an unknown code is `SIG_CRYPTO_FAIL`), `TurvisUnavailable`/`Protocol`/`Auth` and reasons without an ebMS code (`KEY_UNAVAILABLE`, `TURVIS_INTERNAL`, ...) are **HTTP 503 with no fault** (SPEC 13.2). Config: `TURVIS_INTEGRATION_MODE` = legacy|shadow|turvis (invalid value stops start-up), `TURVIS_URL` and the **dedicated** `TURVIS_INTERNAL_TOKEN` (required unless legacy; must differ from `INTERNAL_SERVICE_TOKEN`), `key_handle` = `OWN_GATE_ID`. **Start-up guard:** `TurvisConfig.load()` in `Launcher` refuses to start when `TURVIS_URL` has the host `turvis-mock` (also `turvis-mock.`, `turvis-mock.<suffix>`, any case; an IP or another alias is invisible to a hostname check) and any of `ENVIRONMENT`/`APP_ENV`/`DEPLOY_ENV`/`ENV` (comma-separated) is prod/production/staging, in any mode (hostname check; mesh identity is #309). `compose.yml` passes the three variables (default mode legacy, no default token); `compose.override.yml` (dev/CI) points them at the `turvis-mock` with its dev token. Client rules: 10 s for the **whole exchange, response body included** (`sendAsync` + `get(timeout)`, cancelled on expiry and handled as a timeout; `HttpRequest.timeout` alone only bounds the wait for headers, a server that sends headers and stalls would hold the thread forever); at most 2 retries (100/300 ms) only on a 503 with `KEY_UNAVAILABLE`/`TRUST_STORE_UNAVAILABLE`, plus network errors for the idempotent endpoints (encrypt in `wss-encrypted` is never retried after a network error or timeout); a reject is a `TurvisResult.Reject`, not an exception (`toException()` gives the §13.2a class, an unknown code fails closed as `SIG_CRYPTO_FAIL`); a 200 is trusted only with every requested field **non-null** and **no unrequested field**, `audit_ref` a UUID (only a UUID is ever logged or put in a message), signer, routing (except conversation/ref-to) and verify digest fields non-empty, not blank and free of control characters, verify digest algorithm SHA-256 (a sign `signatures` entry is metadata and stays lenient), every `*_b64` field padded standard base64 (a nested unrequested field in signer, routing or a digest is refused too), signed/encrypted bytes non-empty, and in the wss-encrypted profile also the key and both fragments (empty only in plaintext); any 2xx other than 200 is a protocol error. A `TURVIS_URL` that is not an absolute http(s) URL is ignored in legacy and refused (without echoing it) in shadow/turvis. **Limits (#305d-1):** a Turvis answer that repeats a JSON key (in any object, keys compared after unescaping; the mapper would keep the last) is a `TurvisProtocolException`, for a 200 and for a reject body alike (`JsonKeys`); the answer body is read through a bounded handler and cut off at `TurvisConfig.maxResponseBytes` (1.5 x the payload budget + 4 MiB), also a protocol error and never retried. `TURVIS_MAX_PAYLOAD_MIB` (1..256, default 40, SPEC 13.8) is the largest business payload of the Turvis path: `TurvisInbound` gunzips up to it (instead of `BODY_LIMIT_MD`, which still bounds the legacy path) and `TurvisOutbound` refuses a larger outbound payload before calling Turvis (`PayloadTooLargeException`, counted `payload_too_large`). **HTTP caps and memory (#308 groundwork):** klite's `bodySizeLimit()` reads `BODY_LIMIT_MB` (default 10), not the `BODY_LIMIT_MD` this file and `legacyPayloadLimit()` used to name (setting `_MD` never changed the HTTP cap); both now use `BODY_LIMIT_MB`. `POST /services` is capped by `mshBodyLimit(config)`: in `turvis` mode `max(BODY_LIMIT_MB, TURVIS_MAX_PAYLOAD_MIB * 4/3 + 2 MiB)` (`TurvisConfig.maxMshBodyBytes`, 55.3 MiB for the default 40; below Turvis's answer bound `maxResponseBytes`), in `legacy`/`shadow` mode `BODY_LIMIT_MB`, so raising the Turvis budget does not move the legacy decompression cap. **Ruuter's inbound body cap is a fixed 16 MiB** (0.12.1-rc has no `incoming_requests` key for it; measured: a 15 MiB body reaches the DSL, 20 MiB is a 413), so every payload that passes through Ruuter (dispatch of a received dataset, `send` from a Ruuter route) and the `turvis-mock` (a Ruuter) is limited to that no matter what `TURVIS_MAX_PAYLOAD_MIB` says; a configurable cap is an upstream request to turnerrainer/Ruuter. **The inbound AS4 edge is different:** `DSL/Ruuter/services/POST/msh.yml` is a `declaration.proxy`, which bypasses that 16 MiB cap and has its own literal `max_body_bytes` (10 MiB, the legacy cap; `ServicesBodyLimitTest` pins it to `legacyPayloadLimit()`). Raising edelivery's cap alone does nothing for peers: at the `turvis` cutover (#308) `max_body_bytes` must be raised to at least `TurvisConfig.maxMshBodyBytes` (55.3 MiB for 40) in the same change. The mock also cannot be used for a full-size run: its guard costs about 0.2 to 0.6 s per MiB of body and a 2 MiB payload already exceeds the client's 10 s timeout. Memory (peak used heap, garbage included, sampled every 5 ms, so an upper bound; measured with `TurvisLargePayloadMockTest`, opt-in, `TEST_MAX_HEAP` sets the test JVM heap): the outbound request side alone peaks at about 12x the payload (10 MiB: 92-124 MiB used heap; 40 MiB: 436 MiB on a 512 MiB heap before any answer), so the old 512M `mem_limit` (410 MiB heap) cannot carry one 40 MiB message; `compose.yml` now gives `edelivery` 2G and the devops chart needs the same. The real Turvis answer path (response copies, concurrency) is not measured; do that against a real Turvis. **Shadow and the budgets:** legacy cuts at `BODY_LIMIT_MD` (`legacyPayloadLimit()`), Turvis at the payload budget, so a legacy `PAYLOAD_TOO_LARGE` with a Turvis accept of a payload above the legacy cap is counted as `inbound_size_budget` (not security, counted in `..._discrepancies_total_inbound_size_budget`); with a small payload it stays a security discrepancy. For exact shadow measurement set both to the same size. **Inbound duplicate elimination (#336, SPEC 13.12, turvis mode only):** `mshViaTurvis` looks the pair (`upper(signer.verified_identity)`, `ebms_routing.message_id`) up in `InboundDedup` (ReSql table `inbound_messages`, unique on the pair, shared by all nodes) before it signs the receipt; a hit is answered with the **stored receipt byte for byte** and is neither signed nor dispatched (a repeat with the same id but another payload hash gets a **SOAP fault** `FaultReason.OTHER` instead, no receipt, `content_mismatch`) (`edelivery_inbound_duplicates_total_{same_payload,content_mismatch}`, one `turvis_audit direction=inbound_duplicate` line); a miss is signed, then recorded with `INSERT ... ON CONFLICT DO NOTHING` (the loser of a race answers like a repeat), then answered and dispatched, and the dispatch happens even if the answer cannot be written. A store that cannot be read or written is **HTTP 503 with no fault** (nothing recorded or dispatched, `edelivery_inbound_dedup_unavailable_total`); a `MessageId` over 512 characters is a malformed-message fault. Rows are purged after `keepHours` (default 48) by the CronManager job `efti_gate_inbound_messages_purge` (`POST /ops/v1/purge-inbound-messages`). Known window: a node that dies between recording and dispatch loses that message (two-phase record is option O3 of #336). Legacy and shadow are unchanged (still no dedup). Known gaps, left to the rest of 305d: `return_fields` are enums per call; signed bytes are never decoded or normalised. The client works on a **copy of the shared `JsonMapper` with `trimToNull=false`**: the shared mapper turns `""` into `null` and trims strings, which would break the empty plaintext fragments, empty `ref_to_message_id` and byte fidelity. Metrics (klite has no labels, keys become name suffixes): `edelivery_turvis_calls_total_<endpoint>_<accept|reject|error>`, `edelivery_turvis_rejects_total_<endpoint>_<reason_code>` (unknown codes in one `unrecognised` bucket), `edelivery_turvis_retries_total_<endpoint>`. `TurvisClientTest` also reads SPEC.md: request bodies, `return_fields` enums and the §5/§13.2a reason-code table must match it. `TurvisClientMockContractTest` runs the client and a full inbound pass (`TurvisInbound`) against the live `turvis-mock` over HTTP (skipped unless `TURVIS_MOCK_URL` is set: `docker compose up --build -d turvis-mock`, then `TURVIS_MOCK_URL=http://127.0.0.1:8091 ./gradlew edelivery:test --rerun --tests 'edelivery.TurvisClientMockContractTest'`); the GitHub `backend` job starts the mock and runs it, the GitLab `backend:test` job does not.
- **Subsets contract (#326, ADR-003 addendum 2026-10-26):** the platform MUST restrict a dataset response to the requested subsets and the gate passes the response through verbatim; it has no XSLT subsetter and no element-to-subset mapping, so it cannot and does not check the response (a technical check would be a separate project needing an authoritative definition; the repo's XSD annotates only EU01/EU02/EU03/EU06). The gate checks the **request**: an X-Road authority's subsets must be in its registry `subsets` (`FORBIDDEN_SUBSET`), and `efti/GET|POST/api/v1/authority/dataset` refuse an empty list or any code outside `EU01..EU07` (`BAD_REQUEST_GENERAL`). Only the canonical `EU01..EU07` are subsets at the gate's API (national codes like `EE01` are not; `registry-to-json.py` already enforces it for the registry); a peer gate's inbound subsets are trusted. The authority read surface is not audited per request yet (#360).
- **Outbound TLS trust (`GateTrustStore`, #312 312-DoD-7):** the `HttpClient` of `EDeliveryClient` trusts the JVM default CAs plus the registry `tlsCert` of every party (not `eDeliveryCert`, which is AS4 signing/encryption material) and is rebuilt on `partyRegistry.onChange`. The class is independent of `KeyManager` and the AS4 keystore, so the legacy removal deletes `KeyManager` without touching it; `GateTrustStoreTest` pins it (defaults kept, a party cert added, an unparseable one skipped, a registered self-signed server trusted, an unregistered or other party's refused by the handshake). The Turvis client uses the plain `httpClient()` with the default JVM trust.
- `-local` DSL endpoints override `gateId` to `OWN_GATE_ID` before calling templates (prevents infinite forwarding loop)

## CronManager

- `turnerrainer/cronmanager:0.3.0-alpha` (`docker/cronmanager/Dockerfile`): the job set
  `DSL/CronManager/efti-ops.yaml` and `docker/cronmanager/cronmanager.yaml` are `COPY`-ed in, so a job
  change needs `docker compose up --build cronmanager`. Group `efti-ops`; seven `POST` jobs to
  `http://ruuter:8086/ops/v1/{archive-consignments,purge-archive,purge-async-responses,purge-inbound-messages,purge-search-results,refresh-read-models,expire-identifiers}`.
- The job schema is `deny_unknown_fields`: there is **no** `body`, `timeout`, `retry: {...}` or `${ENV}`
  substitution in `url` (the old Buerostack-style YAML had all four and would not load). Retries are
  `retryCount`/`retryDelay` (ms); the outbound timeout is `limits.request_timeout_secs` (120). Every
  job POSTs an empty body, so the routes' body defaults apply.
- Credentials: `headerEnvs: {Authorization: OPS_AUTHORIZATION}` — the env var holds the **whole**
  header, `Bearer <ARCHIVE_OPS_TOKEN>` (same value as `constants.ini`). Unset/empty → the file is
  skipped at load, no job runs. `CRONMANAGER_ADMIN_TOKEN` gates `/execute|/stop|/reload` and
  `/jobs|/running`; unset → CronManager refuses to start. `compose.yml` passes both through with no
  default; the dev values come from `.env` (like `INTERNAL_SERVICE_TOKEN`), which CI's
  `docker compose -f compose.yml up` also reads — the override file does not reach CI.
- `security.block_private_networks: true` with `allowed_private_hosts: [ruuter]` (exact host match): Ruuter
  resolves to a private address, so a deployment with another service name changes this list together with
  the job URLs. This posture also boots with `APP_ENV=production|staging|test`. Outside dev, CronManager
  refuses DSL file paths that look like fixtures (`mock-`, `-mock`, `/dev/`, `/test/`, `example-`, ...).
- No `database:` block — the gate's `jobs_execution_log` is the run record. Fire a job by hand:
  `curl -X POST -H "Authorization: Bearer $CRONMANAGER_ADMIN_TOKEN" http://127.0.0.1:8089/execute/efti-ops/<job>`.
- Cabotage expiry (Reg 2024/1942 Art 11(4)), hourly at :45: `POST /ops/v1/expire-identifiers` →
  `efti/expire_road_consignments.sql`, one statement that appends an `INACTIVE` copy of every current
  `ACTIVE` road row (`transport_mode = '3'`) whose `acceptance_date` is more than 14 days ago — at most
  1000 per call (`more: true` = full batch). There is no `expires_at` column; the window is computed
  (partial index `idx_consignments_road_expiry`). Optional body `{dryRun: true}` only counts and logs
  nothing; otherwise `jobs_execution_log` gets `COMPLETED`/`FAILED`, and a ReSql error is a 502.
- ReSql returns column aliases camel-cased (`purged_count` → `purgedCount`); a DSL reading
  `body[0].purged_count` gets `null`.

## Dev seed data (context:dev)

- Users: Super Admin (60001019906) — still a Liquibase `context:dev` changeset (ADR-011 §9 keeps users on the API).
- `20261112-superadmin-mary-ann.sql` (no context, so every environment, production included) adds the super administrator MARY ÄNN,O’CONNEŽ-ŠUSLIK, personal code 60001019906. Where the dev seed "Super Admin" already holds that code the changeset reuses its id (a rename, never two active ids for one code); elsewhere it generates an id. The name is written with `U&'…'` escapes so it does not depend on the file encoding. A user that has once been deactivated cannot be reactivated (`protect_registry_append`), so removing this account is final for its id. `20261113-remove-superadmin-mary-ann.sql` (`context:!dev`, separate PR, merge only after the add PR) deactivates it outside dev; it skips dev because the E2E suite signs in as 60001019906.
- Test consignments `…0015`–`…0029` (`20261214-load-test-consignments-3.sql`, `context:dev,prelive`; gate `EU-EE`,
  platform `mock`) are loaded in local development/CI, dev and prelive; `20261215-load-test-consignments-3-test.sql` (`context:test`, same rows) loads them where the Liquibase context is `test`. Road rows turn `INACTIVE` from
  2027-01-10 (expiry job). Details: `docs/test-cases/data/README.md`.
- Air consignments `…0030`–`…0034` (`20261217-load-air-consignments.sql`, `context:dev,prelive,test`): full FTI010
  datasets in `docs/test-cases/data/air/`, served verbatim by the mock platform and the developer mock.
- **Gates, platforms and authorities are not seeded anywhere** — not by Liquibase (no tables exist) and
  not by a sync step. They are the committed YAML files under `registry/`, which the `registry` image
  serves as generated JSON: `registry/gates/{EU-EE,EU-MOCK}.yml` (plus `sim-lt01.yml`, the external Lithuanian test gate: it is `ONLINE`, so
  a stack built from this repo includes it in the cross-gate search fan-out to `efti-sim.insoft.lt`; and `EU-AT1.yml`, the Austrian
  (ASFINAG) test gate at `edelivery-gates-int.efti.asfinag.at`, also `ONLINE`: its `eDeliveryCert` is a GoDaddy DV certificate valid until
  2027-05-16, after which the converter (and CI) fail until it is replaced; `tlsCert` is the ISRG Root X2 root; Austria asks that the
  GoDaddy certificate-lookup (OCSP/CRL/AIA, hosted in the USA) be allowed through any egress firewall),
  `registry/platforms/{mock,mock-edelivery}.yml` (`mock` → `http://ruuter:8086/mock-platform`, headers
  `X-Api-Key: mock-secret-key`, `apiKey: mock-secret-key`), and 10 `registry/authorities/auth-*.yml`
  fixtures used by `tests/authority/*` and `tests/admin/consignment-summary.http`, plus the real authorities `auth-ppa` (Politsei- ja Piirivalveamet, 70008747), `auth-kliimaministeerium` (Kliimaministeerium, 70001231) and `auth-transpordiamet` (Transpordiamet, 70001490), all with subsets EU01..EU07. An image built from
  this repo therefore carries these dev credentials.
- **Production has no seed user**: the first administrator is inserted by hand, once, following `docs/specs/deploy/first-admin.md` (also a Confluence child page of the deployment guide, linked from its section 5); `users` rows are all admins and there is no local break-glass admin.
- TARA identities: `docker/tara-mock/identities.json`

## Operations

- `docs/runbooks/` — one file per common failure scenario (symptoms/diagnosis/resolution/escalation
  template in `docs/runbooks/README.md`): database connectivity loss, container/pod crash loop, high
  error rate, disk full, certificate expiry, eDelivery communication failure, TARA authentication
  outage, X-Road service unavailable, and `external-gate-interop-test.md` (checklist for testing AS4 with
  a peer gate, plus a local tunnel variant that exposes only `POST /services/msh` through an nginx filter).
- Observability stack (`prometheus`, `grafana`, `alertmanager` compose services): Grafana dashboard at
  `http://localhost:3000` (admin / `$GRAFANA_ADMIN_PASSWORD`, default `admin`), Prometheus at
  `http://localhost:9090`, Alertmanager at `http://localhost:9093` (loopback-only, like resql/registry —
  `compose.override.yml`). Config lives in `docker/prometheus/`, `docker/grafana/`,
  `docker/alertmanager/`. Only `edelivery`/`xml-mapper` expose `/metrics` today; see
  `docs/architecture/observability/monitoring_and_alerting.md` for what's covered and what isn't
  (notably: no restart-loop/DB/disk alerts — no cAdvisor/postgres_exporter/node_exporter yet — and no
  real Alertmanager notification receiver).

## Testing

- `ReceiptVerificationTest` (legacy mode, #392): per eFTI root tag the receipt from `EDeliveryRoutes.msh` verifies with the gate's key, not the sender's (two different keys), and its NRR digests equal the digests the sender signed. It does not prove an external peer resolves our certificate by SKI (M0d).
- `TurvisShadowTest`: create shadows only through its `shadow()` helper, so the `@AfterEach` waits for their comparison threads. The shadow counters are process-wide (`EDeliveryMetrics`) and a comparison thread that outlives its test lands in the next test's exact-delta assertion (#346).
- `tests/*/*.http` — IntelliJ HTTP Client format; run all with `docker compose run --rm http-tests`
  - `TEST_FILES=tests/admin/gates.http` can be prefixed to run only specific tests
  - `tests/admin/{gates,platforms,authorities}.http` are **read-only** registry tests (ADR-011 §6): they
    assert the `registry/**` fixtures through the admin GET surface and assert that a write method on
    the registry paths is rejected with **405** (the path is still routed — for GET — so Ruuter answers
    "method not allowed" and never runs a guard, meaning no 401/403). Anything they need must be a
    committed registry file, not a runtime create.
  - `tests/authority/*.http` likewise read their authority prerequisites from `registry/authorities/`.
    There is no `DELETED`/tombstone authority fixture any more: an absent authority and a revoked one are
    the same thing, so the "must not authenticate" case is covered by an unknown `registryCode`.
- In these files, every new request starts with ### 
- Env file: `tests/http-client.env.json` (local/docker environments)
- Assertions: `> {% client.test("name", () => { client.assert(...) }) %}`
- Health check: `GET /efti/api/v1/test/baasikontoroll` (public, returns DB status)
- `DSL-xroad-tests/*.test.yml` — the same `dsl-test` scenarios for the xroad project, run against `DSL/Ruuter-xroad` with `constants-xroad.ini` (`dsl-test --dsl DSL/Ruuter-xroad --tests DSL-xroad-tests --constants constants-xroad.ini`); CI runs `dsl-lint --audit` on it as well. `tests/authority/xroad-*.http` reach it through `{{XROAD_URL}}` (`tests/http-client.env.json`).
- `DSL-tests/**/*.test.yml` — Ruuter `dsl-test` scenarios (`mode: inprocess` — HTTP through the
  in-process router, no compose). Use for anything reachable **before an upstream `call:`**:
  guard rejects, `validate_input` 400s. `mode: mock-http` can stand in for ReSql/xml-mapper.
  Run via `docker run --rm -v "$PWD:/workdir" -w /workdir turnerrainer/ruuter:0.14.0-rc dsl-test --dsl DSL/Ruuter --tests DSL-tests --constants constants.ini` (the binaries ship in the runtime image since 0.9.14-rc).
  A scenario `request` with a `body` must also send `content-type: "application/json"` in `headers`:
  without it the body is not parsed, every `incoming.body.*` reads `undefined`, and the scenario still
  passes while exercising nothing.
- `DSL-turvis-mock-tests/*.test.yml` (111 `dsl-test` scenarios at the time of writing: `turvis.test.yml` plus `guard-empty-token.test.yml`, which overrides `TURVIS_INTERNAL_TOKEN` to empty; `constants-turvis-mock.ini`) covers the Turvis mock (`DSL/Ruuter-turvis-mock`, issue #306): per route happy path, projection by **exact body** (`X-Mock-Audit-Ref` fixes `audit_ref`), every SPEC §5 reason code via `X-Mock-Verdict`, content types (`application/problem+json` on rejects), plaintext/encrypted profile, deterministic routing across decrypt and verify, receipt metadata incl. `cid:message`. The mock has **no real cryptography** (an accept proves nothing about a real message; no finding is closed by it) but enforces what the real Turvis would: `return_fields` projection and `UNKNOWN_RETURN_FIELD`, `key_handle` = `OWN_GATE_ID`, routing/sender extracted from the envelope, signed-subtree policy when `<ds:Reference>` elements exist. `scripts/validate-turvis-contract.py` (+ `tests/turvis/test_validate_turvis_contract.py`) fails CI when SPEC §4/§5 and the DSL drift. Ruuter engine gotchas found here: a `content_type:` key on a return step is **ignored** (use `headers:`), values assigned in one `assign:` block do not see each other, and an odd number of `"` inside a `${...}` expression leaves it unevaluated as a literal string. Compose: loopback `127.0.0.1:${EFTI_TURVIS_MOCK_PORT:-8091}`; the mock is not built by `.gitlab-ci.yml` and has no devops chart, and nothing depends on it until #305.
- `DSL-mock-tests/*.test.yml` verifies standalone mock UUID and dataset permission contracts against `DSL/Ruuter-xroad-mock` and `constants-xroad-mock.ini`. Rich synthetic dataset UIL is `EU-EE/mock/550e8400-e29b-41d4-a716-446655440002` (every FTI010 element, meaningful distinct values from an enrichment pass over the XSD walk; two items and two carried containers show repeats; field catalogue `docs/developer/fti010-field-catalogue.md`, written by `scripts/sync-mock-datasets.py`); `...0030`–`...0034` are the air datasets of `docs/test-cases/data/air/` (verbatim); `...0011`–`...0013` are the `MOCK-PLATE-3` shipments with meaningful values; `EU-EE/mock/11111111-0000-4000-8000-0000000000{15..29}` (the test-data rows of `docs/test-cases/data/generate.py` `CASES_3`) are generated from those cases (the case's truck, trailers with their countries, one item per container, loading/unloading country and dates, UN number for the dangerous class); other UILs get the minimal `MOCK-PLATE-1` response. XML is not subset-filtered.
- **The developer mock and the live gate share one contract (1:1 means request/response shape, not data):** both answer
  `dataset` as `{uil, subsets, xml, consignment}`: the live `xroad/POST/provide/v1/dataset.yml` adds `uil`/`subsets`
  to core's `{xml, consignment}` (xml-mapper `/api/v1/dataset/response-to-json`). The mock's dataset route
  and the live `mock-platform/GET/v1/dataset.yml` are **generated** — never hand-edit them; change
  `scripts/generate-rich-mock-dataset.py` and run `python3 scripts/sync-mock-datasets.py` (`--check` only
  verifies). The mock's `xml`/`consignment` are precomputed with xml-mapper's rules (`served_xml`,
  `consignment` in the generator: root loses `rsm:`; keys lower-camel with every case-insensitive `id` →
  `Id`, e.g. `wIdthMeasure`; attributes as `name@attr`; repeats → arrays). The mock's canned data is **not**
  seeded into the gate's database: the developer mock has no database, and the gate need not find what
  the mock returns. In the full-field `...0002` fixture every free-text/number/identifier leaf needs an
  explicit value rule (`RULES` in the generator — a missing or unused rule fails generation), so no
  `MOCK-<Element>` placeholder can return; deliberately fictional ids are listed in `MOCK_IDENTIFIERS`.
  `python3 tests/mock/dataset.py` checks all of this plus the FTI010 XSD and that the field catalogue is
  current (requires PyYAML and xmllint); with `MOCK_TEST_URL` it also runs against a running developer mock.
- **`search` shares the contract too.** Both answer the curated transport-means projection (`uil`
  nested, no `xml`) with the same `x-poll-more` semantics. The live `xroad/POST/provide/v1/search.yml` passes
  core's answer (raw `get_consignments` rows on a local hit, xml-mapper `ConsignmentRow`s on a poll)
  through xml-mapper `/api/v1/transport-means/normalize`; core's `efti/api/v1/authority/search` itself
  still returns raw rows (transport-means `allgates` normalizes them the same way). The mock's
  `developer/POST/v1/search.yml` filters its four canned rows with `get_consignments.sql`'s criteria
  semantics (AND, EQ/NE, date ranges, `transportMeansOrEquipmentId`) in its order (`created_at DESC,
  revision DESC`); a miss answers `[]` + `x-poll-more: true`, a poll `[]` + `false`.
- `python3 scripts/registry-to-json.py` (PyYAML + `cryptography`) validates `registry/**/*.yml` and builds
  the Turvis trust view — the same converter the `registry` and `turvis-trust` image builds run, only without
  `--out`/`--trust-out` (nothing is written). Both CI jobs run it (they `pip install pyyaml cryptography`), so a
  malformed registry fails CI without a Docker build (ADR-011 §3). Its rules, including the trust-view ones
  (allowlist, no credential/URL, deterministic `generation`, expired/not-yet-valid/unparseable certificate, missing anchor
  alias, `.pem` only under `trust-anchors/`), are unit-tested by `python3 tests/registry/test_registry_to_json.py`.
- `python3 tests/sql/regression.py` prepares all ReSQL queries under `app` and checks append-only, credential and search semantics in its own disposable PostgreSQL 18 container (no host ports, no persistent volume); the registry is no longer part of it (ADR-011 §4 — nothing about the registries is in SQL any more). Both DSL CI jobs run it. `--performance` additionally compares custom/generic plans with origin/dev on 100,000 synthetic records after VACUUM/ANALYZE.

## Branching

- When creating a new branch, its name must describe what the branch sets out to achieve — the
  change or outcome intended, not a ticket id or random slug. Prefer `type/short-goal`, e.g.
  `fix/xroad-dataset-forward-missing-post-handler` or `feat/authority-audit-log`.
- Set a one-line branch description spelling out the goal:
  `git branch --edit-description` (or `git config branch.<name>.description "<goal>"`).

## CI/CD

- `.github/workflows/issue-prerequisites.yml` publishes the `Issue prerequisites` commit status from trusted default-branch code. PR `Depends-On: #N` declarations require issues closed as completed; `legacy-removal` or closing #312 additionally requires #313. Issue events and scheduled/manual refresh revoke stale results. Administrator activation as a required branch check is separate; see `docs/developer/issue-prerequisites.md`. Unit tests run via `node --test .github/scripts/issue-prerequisites.test.cjs` and the separate read-only test workflow.

- `.github/workflows/e2e.yml` — GitHub Actions:
  - `dsl-validate` — runs Ruuter's `dsl-lint --audit` + `dsl-test` straight from the runtime image
    (`turnerrainer/ruuter:0.14.0-rc`, which ships both binaries since #83) on both DSL roots +
    `DSL-tests/*.test.yml` (in-process scenarios) + `scripts/validate-dsl.py` (the efti-only
    input-contract convention) + `scripts/validate-no-pii-log.py` (fails a Kotlin log call that writes a raw
    message body, #322) + `scripts/registry-to-json.py` (validates `registry/**/*.yml` without
    building an image — the converter is the validator, ADR-011 §3) + `tests/registry/test_registry_to_json.py`
    + the Turvis mock (`dsl-lint --audit` and `dsl-test` on `DSL/Ruuter-turvis-mock` /
    `DSL-turvis-mock-tests`, plus `scripts/validate-turvis-contract.py` and its unit test).
    + `scripts/generate-openapi.py --check` (GitHub step "OpenAPI generated from Ruuter is current", #362): starts the runtime image with `DSL/Ruuter`, `ruuter.yaml` and `constants.ini` mounted and `RUUTER_ADMIN_ENABLED=true` on a loopback port, fetches Ruuter's own `/_/openapi.json`, drops engine noise and compares it with `docs/specs/openapi.generated.yaml` (the routes the gate serves, never hand-edited; regenerate with `python3 scripts/generate-openapi.py`). `docs/specs/openapi.yaml` stays the hand-written EU reference contract and says so. GitLab does not run the check (a dind runner cannot reach the container's loopback port).
    + `scripts/validate-xml-surface.py` (+ `tests/xmlsurface/test_validate_xml_surface.py`, #307; GitHub step "XML surface governance (#307)", GitLab `validate:dsl`): **a tripwire for the common forms, code review remains the control**. It greps `code/` (Kotlin, Java, `.kts`, UI TS/Svelte; tests excluded) and the Ruuter DSL and fails with `file:line` when an XML parser/factory/signature API (also an import alias, a DI-injected parser, a regex over XML tags), a `.decrypt(`/`.verify(`/`.encrypt(`/`.sign(` call or `/turvis/v1` URL, or a Ruuter DSL calling xml-mapper (constant, host or port) appears without an entry (kind, path, hit count, fingerprint of the hit lines, reason) in `scripts/xml-surface-allowlist.txt`; a changed count or fingerprint (also a one-in-one-out swap) or a stale entry fails too. The reviewed sheet is `docs/architecture/security-and-compliance/perimeter-trust-model.md` (trust boundaries, traffic model, audit sheet, path-6 decision (approved 2026-10-23): xml-mapper keeps klite's parser, which `code/xml-mapper/test/efti/XmlParserHardeningTest.kt` pins: DTDs are not processed, an entity reference is refused with an `XMLStreamException`, nothing is expanded). Add the allowlist line (`--print` shows the fingerprint) and the sheet row in the same change as a new site.
  - `e2e` — builds the compose stack, runs the `tests/*/*.http` smoke suite via
    `docker compose run --rm http-tests`. This is the gate on PRs. `dsl-test` is the fast
    in-process check; `tests/*.http` is the full-stack integration gate.
  - `backend` — `code/`'s `./gradlew test` (blocking, mirrors `.gitlab-ci.yml`'s `backend:test`)
    + `./gradlew jacocoTestCoverageVerification` (80% per-module line threshold,
    `continue-on-error: true`, mirrors `backend:coverage-gate` — reports, doesn't gate PRs yet
    while edelivery is still under 80%; `core` cleared it). JUnit + jacoco
    reports uploaded as an artifact.
  - `frontend` — `code/ui`'s `npm run check` (svelte-check) + `npm run test:coverage` (vitest,
    80% threshold, `code/ui/vite.config.js`), coverage report uploaded as an artifact. Mirrors
    `.gitlab-ci.yml`'s `frontend:check`/`frontend:test`. `continue-on-error: true` on both steps —
    same temporary onboarding state as the GitLab jobs: reports failures, doesn't gate PRs yet
    while per-module coverage baselines are still being raised (see
    `docker/ui/Dockerfile`, which only runs `npm run build`, never tests).
- `.gitlab-ci.yml` — kemitaws platform pipeline (mirror): `secret_detection` + `validate:dsl`
  (same `dsl-lint --audit` / `dsl-test` / `validate-dsl.py` as above) + sonar → twelve
  `image-build`s (ruuter, ruuter-xroad, ruuter-xroad-mock, resql, liquibase, tim, ui, edelivery, xml-mapper,
  registry, turvis-trust, cronmanager — turvis-trust (no consumer yet), cronmanager and ruuter-xroad are build-only until
  their devops charts exist, so they are not in
  `components:`) → SBOM/trivy → `package:charts` trigger into the `efti` devops repo →
  `release-pin` into `environments/dev/release.yaml`. Runs on the default branch and `release/*`.
  The latest chart versions (kemitchart base chart, the `dev` release pin) are recorded, dated, in
  `docs/specs/deploy/README.md` "Helm chart versions" — refresh it when they change.
  Header comment lists the CI/CD variables and the values still to confirm against the devops repo.
  **`registry` needs a matching wrapper chart component in `services/efti/devops`** — the
  `components:` list is mirrored from there, and the chart must **not** mount `registry/` (there is no
  runtime mount since ADR-011 §3; the registry is baked into the image at build time, which is also where
  it is validated) and must not expose the service port. A deployment with its own gates, platforms and
  authorities replaces `registry/` in the build context **before** the image build, because the image
  built from this repo serves the dev fixtures. Without the component the deployment never serves a
  registry at all, so every guard denies and the stack is effectively dead — this is a required
  cross-repo change, not an optional one. Likewise the **`edelivery` component must mount the AS4
  keystore Secret** at `/app/certs/own.p12`: the image no longer carries `code/certs` (procedure:
  `docs/specs/deploy/certificates.md`).

## Post-change

- If anything listed in `AGENTS.md` changed - update the file
- Always run `git add` for new/changed files 

## Key gotchas

- `constants.ini` uses compose-internal URLs (`http://ruuter:8086`); `.env` uses localhost URLs
- `constants.ini` is **not** in the ruuter image: compose mounts it read-only at `/app/constants.ini`, and Ruuter has **no env substitution**, so it is read once at start — changing it needs `docker compose restart ruuter` (a `--watch` DSL sync does not reload it). It holds `TIM_ADMIN_TOKEN`, `INTERNAL_SERVICE_TOKEN` and `ARCHIVE_OPS_TOKEN`, so production mounts the whole file from a Secret (`docs/specs/deploy/resource-and-secrets-requirements.md` §3.2). `ruuter.yaml` *is* `COPY`-ed, so changing it needs `docker compose up --build ruuter`. `constants-xroad.ini` (the `ruuter-xroad` container) must carry the same `INTERNAL_SERVICE_TOKEN` as this file.
- `X-Road-Id` must be hexadecimal 8-4-4-4-12 UUID text: both real and mock guards use a tested RegExp and return 400 `INVALID_REQUEST_ID` for non-hex values. The adapter maps it to typed downstream UUID parameters.
- Ruuter `http_codes_allow_list` must include any status you return (401, 403, 204 are not default)
- `internal_requests.block_private_networks: false` in `ruuter.yaml` — auth DSLs call TIM/ReSQL by compose service name
- edelivery test mode uses a hardcoded PKCS#12 keystore (see `KeyManager.kt`); otherwise the AS4 keystore is read from `$KEYSTORE_DIR/own.p12` (default `certs`, password `$KEYSTORE_PASSWORD`). It is **not** baked into any image: `code/certs` is in both `code/.dockerignore` (compose, `docker/code/Dockerfile`) and the repo-root `.dockerignore` (GitLab's `docker/edelivery|xml-mapper/Dockerfile`), and neither Dockerfile copies it. Compose mounts `./code/certs:/app/certs:ro` into `edelivery`; **the devops chart must mount the per-environment keystore Secret at `/app/certs/own.p12`** (plus `KEYSTORE_PASSWORD`) or `edelivery` fails to start. xml-mapper needs no keystore. How to generate it (alias = `OWN_GATE_ID`, key password = store password), where it goes (SSM → ExternalSecret → mount; public cert into `registry/gates/<OWN_GATE_ID>.yml` and to every peer operator) and how to rotate it, plus adding peer gates' certificates: `docs/specs/deploy/certificates.md`
- `PartyId` equality is case-insensitive (`.equals(ignoreCase = true)`)
- Caller-controlled values are never interpolated raw into an outbound `url:`. Percent-encode path segments / query values with `encodeURIComponent(...)` (`uil.datasetId`/`subsets`/`gateId`, `requestId`, admin get-by-id path params), so `..`, `/`, `?` or `&` cannot alter the target. The engine's Boa/QuickJS contexts are full ECMAScript, so the global is available even though it is not in the documented expression subset.
- user does not have role related fields. if user exist then they are admin. that's it.

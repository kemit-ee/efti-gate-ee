# ADR-014 — Business DSLs mounted into Ruuter, not baked into the gate's image

**Status:** Accepted — 2026-12-09.
**Supersedes:** the derivative-image pattern used by `docker/ruuter/Dockerfile`,
`docker/ruuter-xroad/Dockerfile`, `docker/ruuter-xroad-mock/Dockerfile` up to 2026-12-08.

## Context

Ruuter is a Rust routing engine (`turnerrainer/ruuter`) that reads YAML DSLs at
start-up. The gate's three Ruuter instances (`ruuter`, `ruuter-xroad`,
`ruuter-xroad-mock`) each had a derivative Dockerfile that:

```dockerfile
FROM turnerrainer/ruuter:0.12.1-rc
COPY ruuter.yaml /app/ruuter.yaml
COPY DSL/Ruuter /app/DSL
...
```

Consequences this produced:

1. **Every DSL change rebuilt and republished the gate's Ruuter image.** A one-
   line change under `DSL/Ruuter/admin/GET/v1/...` triggered a new image tag
   that CI then pushed through the deploy pipeline; the engine binary was
   byte-identical to the previous image.
2. **Dev-only routes shipped into production images.** `DSL/Ruuter/mock-platform/**`
   (the in-gate mock platform for integration tests) ended up in every build of
   the gate's Ruuter image. Mitigation to date: the mock routes compare
   `X-Api-Key` against `MOCK_PLATFORM_API_KEY` from the mounted `constants.ini`,
   so an unset env variable means "deny" — but the routes remain reachable, a
   permanent S3 in `docs/book/src/reference/known-issues.md`.
3. **Gate's version story coupled.** A rollback of the gate's Ruuter image
   rolled back the engine too, even when the regression was DSL-only.

## Decision

Deploy the published Ruuter image **unchanged**. The three gate services use
`image: turnerrainer/ruuter:<pin>` directly. All gate-specific inputs are
mounted at runtime:

- `/app/ruuter.yaml` ← bind mount of the project's `ruuter*.yaml`
- `/app/DSL` ← bind mount of the DSL subtree (volume in dev, ConfigMap or EFS
  in prod)
- `/app/constants.ini` ← bind mount of the appropriate `constants*.ini`
  (secret store in prod)

The three Dockerfiles under `docker/ruuter*/` are removed. The compose build
step for those services goes away. Deployments that today run
`docker compose build ruuter ruuter-xroad ruuter-xroad-mock` after a DSL change
instead run `docker compose up -d --force-recreate`, which restarts the pods
with the freshly-mounted DSL.

## Consequences

### For deployments

- **Core-engine updates (new `turnerrainer/ruuter` tag) are decoupled from
  gate DSL changes.** A security patch to the engine lands as a single
  `image:` tag bump in `compose.yml`; a DSL change is a file replacement on
  the mount with no image involvement. Each has its own change window.
- **The mock platform exclusion becomes a mount choice.** Dev / test
  deployments mount `DSL/Ruuter/` wholesale, which includes `mock-platform/**`.
  Production deployments mount only the subset that excludes `mock-platform/`
  — a `kustomize patch` in Kubernetes, a `rsync --exclude='mock-platform'`
  into the mount volume for VM / bare metal. The gate's own CI continues to
  include `mock-platform` in test images.
  See follow-up: a separate `DSL/Ruuter-mock-platform/` tree would make this
  mechanical rather than discipline-dependent; that directory move is a
  follow-up to this ADR and is out of scope here.
- **No new secrets surface.** `constants.ini` was already mounted; `ruuter.yaml`
  and the DSL tree carry no secret values.

### For CI

- **`docker/ruuter*/Dockerfile` deleted.** The per-service Compose build
  context is dropped. CI stops rebuilding three images on every DSL change.
- **DSL validation unchanged.** `scripts/validate-dsl.py` runs against the
  source tree, same as before; the run is now authoritative for what will
  actually execute (the live DSL is a mount of exactly that tree).

### For known-issue S3

S3 ("`/mock-platform/**` ships in every Ruuter image") becomes a deployment
concern, not a runtime one. Every image is now the pristine
`turnerrainer/ruuter:<pin>`; the mock routes only exist if the operator
mounted them. The `MOCK_PLATFORM_API_KEY` env-based access control remains as
defence-in-depth.

### For CronManager, Resql, and the Turvis mock

Same treatment as the three Ruuter services:

- `resql` uses `turnerrainer/resql:<pin>` unchanged. `resql.yaml` and `DSL/Resql`
  are bind-mounted. `RESQL_IMAGE` env var lets ops bump the pin.
- `cronmanager` uses `turnerrainer/cronmanager:<pin>` unchanged. The job set
  (`DSL/CronManager`) and `cronmanager.yaml` are mounted. `CRONMANAGER_IMAGE`
  env var for the pin.
- `turvis-mock` uses `turnerrainer/ruuter:<pin>` (same base as the gate
  Ruuter instances) with its own DSL / ruuter.yaml / constants mounted;
  DEVELOPMENT AND TEST ONLY, unchanged otherwise.

Dockerfiles removed: `docker/resql/Dockerfile`, `docker/cronmanager/Dockerfile`,
`docker/turvis-mock/Dockerfile`. `.gitlab-ci.yml` drops the resql and
cronmanager image builds; turvis-mock was never built there.

## Validation

- `docker compose up -d --wait` boots the stack with the pristine upstream
  image. Every existing integration test (`tests/http/*.http`, admin UI
  smoke) passes without change.
- `docker image ls | grep efti.*ruuter` returns nothing after a fresh clone
  (there are no gate-built Ruuter images); `turnerrainer/ruuter:<pin>` is
  the only tag in use.
- A DSL edit followed by `docker compose up -d --force-recreate ruuter`
  picks up the change in under 2 s. No `docker build` runs.

## Alternatives considered

- **Keep `docker COPY` for prod, switch dev to mounts.** Rejected — it
  preserves the issue the ADR addresses (prod Ruuter image coupled to DSL
  tree) and adds a dev/prod divergence.
- **Build gate-side image with `--build-arg INCLUDE_MOCK_PLATFORM=false` in
  prod.** Rejected — it keeps the derivative image, just adds a build knob.
  The core concern (engine image coupled to business DSL) is not addressed.
- **Multi-stage: core image + DSL image + runtime composite.** Rejected as
  over-engineering for the eFTI Gate deployment model (small number of DSL
  files, stable layout).

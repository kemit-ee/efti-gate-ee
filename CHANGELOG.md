# Changelog

All notable changes to the **eFTI Gate (EE)** specification corpus are documented here. *(There is one eFTI Gate per EU Member State; this corpus is the Estonian one, maintained by KeMIT.)* The format follows [Keep a Changelog](https://keepachangelog.com/en/1.1.0/); this project applies [Semantic Versioning](https://semver.org/spec/v2.0.0.html) to the **specification surface** (OpenAPI operations, DB schema, error codes, permissions matrix, ECS log fields, AS4 envelopes).

## [Unreleased]

### Fixed — AS4 interoperability (Domibus 5.2.1 / EFTI4EU reference)

- **AES key size.** Outbound session keys are AES-128 (16 bytes), matching the `aes128-gcm` URI. They were 32 bytes before, which strict peers cannot decrypt.
- **Real Turvis service.** Behind compose profile `turvis` (`TURVIS_INTEGRATION_MODE=turvis`). Inbound it accepts SKI, IssuerSerial and `DirectReference` (BinarySecurityToken) key references. Legacy rejects `DirectReference`, the EFTI4EU reference setting, with `EBMS:0004`.
- **Turvis mode:**
  - The peer's receipt is verified for the sent `MessageId`. An empty answer, an ebMS `Error` sent with a 2xx, or an invalid receipt is a failed send.
  - A wrong signed `To/PartyId` is refused with the new `RECEIVER_MISMATCH` (`EBMS:0003`).
  - A non-UUID `ConversationId` is accepted and echoed on the answer.

  See `docs/specs/turvis/SPEC.md` §13.13.
- **Docs:**
  - `non-functional.md` now gives the reference Service/Action (`tc1` `bdx:noprocess` / `eftiGateAction`) and the 16-byte AES key.
  - `as4_message_flow.md` names the right endpoints.
  - The book documents the key size and Turvis-mode behaviour.

### Security — no credentials or registry data in images

Decision: ADR-011 amendment "registry data is mounted, not baked" (2026-11-10, Rainer Türner). No image contains registry data, platform `apiKey`s, certificates, tokens, passwords or keystores any more.

- **`registry-build` + mounted registry.** New code-only image `docker/registry-build` (Compose one-shot / Kubernetes init container) converts and validates the mounted `registry/` sources with `scripts/registry-to-json.py` at every start and writes the registry documents (`registry-data`) and the Turvis trust view (`turvis-trust-data`) in one run, so `trustViewGeneration` equals the view's `generation`. Fail-closed at start again (bad file: non-zero exit naming file and field, nothing published, dependants do not start); CI is unchanged. `registry` and `turvis-trust` are stock nginx plus `nginx.conf`. A registry edit applies with `docker compose up -d registry-build` (no rebuild). `local/registry.Dockerfile` is removed; `local/` assembles its per-gate source in its own `registry-build`. Production: init container with `gates/`, `authorities/`, `trust-anchors/` from a ConfigMap and `platforms/` from a Secret; the `services/efti/devops` charts still have to be changed (required follow-up). ADR-011 §3 and the "platform keys are in the image layers" consequence are superseded; §5 (plaintext key) is unchanged.
- **Turvis.** The Turvis release image is used unchanged (it now ships no config, trust view or key); `docker/turvis/turvis.yaml`, the trust view and the PKCS#12 are mounted read-only (`docker/turvis/Dockerfile` removed).
- **Liquibase.** `liquibase.properties` holds no url, username or password; pass `LIQUIBASE_COMMAND_URL` / `_USERNAME` / `_PASSWORD` (a Secret in production).
- **DB roles.** `app` and `db_archiver` are `NOLOGIN` group roles without a password (`20261110-roles-without-password`); the old literals in `000-extensions` are no longer valid credentials.
- **Mock platform key.** `DSL/Ruuter/mock-platform/**` compares against `MOCK_PLATFORM_API_KEY` from the mounted `constants.ini` (dev `mock-secret-key`, empty denies); edelivery's `RuuterClientDev` reads env `MOCK_PLATFORM_API_KEY`.
- **Test keystore.** The test-only PKCS#12 moved out of `KeyManager.kt` into a test resource and is not in the service jar or image; the gate keystore is always the mounted `$KEYSTORE_DIR/own.p12`.
- **turvis-mock.** Its dev token file `constants-turvis-mock.ini` is mounted at `/app/constants.ini` instead of being copied into the image.
## [1.0.0] — 2026-05-18

First public release of the eFTI Gate (EE) specification corpus by KeMIT.

### Released artifacts

- **Epics** — 26 epics across 9 themes under [`docs/cfr/`](docs/cfr/), each with Spec anchors, business-rule-style acceptance criteria, and a mini-diagram.
- **OpenAPI 3.0** — Platform, Authority, Admin, Health, and Auth APIs ([`docs/specs/openapi.yaml`](docs/specs/openapi.yaml)). RFC 7807 errors, JWT + mTLS, pagination, audit, SSE.
- **PostgreSQL schema** — append-only everywhere; every column carries `COMMENT ON` ([`docs/specs/db/schema.sql`](docs/specs/db/schema.sql)).
- **Errors catalog** — 36 RFC 7807 codes with realistic payloads ([`docs/specs/errors.json`](docs/specs/errors.json)).
- **Logging spec** — ECS 8.x dotted-field taxonomy, `efti.*` namespace ([`docs/specs/logging-spec.md`](docs/specs/logging-spec.md)).
- **Permissions matrix** — endpoint × role, RLS rules, subset enforcement ([`docs/specs/permissions-matrix.md`](docs/specs/permissions-matrix.md)).
- **Data transformations** — XML ↔ DB ↔ JSON ↔ AS4 ↔ SSE conversions ([`docs/specs/data-transformations.md`](docs/specs/data-transformations.md)).
- **Diagrams** — 26 Mermaid diagrams: 16 sequence, 5 state, 3 flow, 2 architecture ([`docs/specs/diagrams/`](docs/specs/diagrams/)).
- **Reference architecture** — target architecture per EU Reg 2020/1056, 2024/1942, 2024/2024, 2025/2243 ([`docs/architecture/eFTI-Gate-Reference-Architecture.md`](docs/architecture/eFTI-Gate-Reference-Architecture.md)).
- **Non-functional contracts** — SLOs / SLIs per surface, capacity model, deployment topology, retention rules ([`docs/specs/non-functional.md`](docs/specs/non-functional.md)).

### Background and lineage

This release builds on internal work generations that were never published independently:

- **Askend Estonia OÜ procurement deliverable** *(predecessor; not published).* Askend was contracted under public procurement to deliver a full project analysis with initial epics and a data model for the eFTI Gate. Askend fulfilled that contract; their deliverable became the working baseline for KeMIT's subsequent consolidation. The surviving background material (broad project analysis, ER model, eFTI XML schemas) is preserved under [`docs/efti-analysis/`](docs/efti-analysis/); the original full deliverable is preserved on the `kemit-ee/efti-gate-poc` repository under the `v0.2-askend-final` tag (with the pre-Askend PoC state at `v0.1-pikker-digilogistika-baseline`).
- **KeMIT internal v1 consolidation** *(predecessor; not published).* First KeMIT pass over the Askend baseline — restructured the epic set and surfaced cross-references between epics and contract artifacts.
- **KeMIT internal v2 rewrite** *(this release's basis).* Rewrote the data model to **append-only everywhere** (operational tables INSERT-only, state transitions as new rows, archival by CronManager); generalised hardcoded identifiers; tightened acceptance criteria into the business-rule format used here; built the artifact-by-artifact cross-reference graph (Epic ↔ OpenAPI ↔ schema ↔ errors ↔ logging ↔ permissions); added the diagrams.

The v1.0 release is the **first** public-facing eFTI Gate (EE) specification corpus published by KeMIT. The internal "v2" naming refers to KeMIT's spec-generation lineage and is independent of this public versioning.

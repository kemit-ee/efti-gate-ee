# Registry documents

The registry is the gate's list of peer gates, platforms and competent authorities (ADR-011). It
is a set of static JSON files, generated from `registry/**/*.yml` when the image is built and
served by nginx. There is no write path and no database table.

`GET /<document>` · on registry (EU-EE :27080, EU-LV :28080, inside `registry:8080` = `[#REGISTRY_URL]`) · no auth · source `registry/`, `scripts/registry-to-json.py`, `docker/registry/`

## How it is built

1. `docker/registry/Dockerfile` stage 1 (`python:3.13-alpine`, PyYAML 6.0.2, cryptography
   50.0.1) copies `${REGISTRY_SOURCE}/` (build arg, default `registry`) and runs
   `python3 /registry-to-json.py --source /registry --out /srv/registry --source-revision "$SOURCE_REVISION"`.
2. The script validates every file (required keys, all scalars strings, `id` = file name, `status`
   enum, `countryCode`, absolute URLs, PEM shape, certificate validity, subset codes, unknown keys,
   case-insensitive duplicate ids, shared `apiKey`) and fails the build on the first error. It
   also builds the Turvis trust view, so a registry the view cannot represent fails too.
3. Stage 2 (`nginx:stable-alpine`, `docker/registry/nginx.conf`) serves `/srv/registry` on port 8080.

Each gate of the local network builds its own registry image with `local/registry.Dockerfile`: the
repository's `authorities/`, `platforms/` and `trust-anchors/`, with `gates/` replaced by
`local/network/` (one file per gate) and `mock-edelivery` derived from the gate's own entry. So each
gate's registry holds every other gate's current certificate. A registry change needs an image
rebuild; `docker compose restart registry` changes nothing.

## Documents

| Path | Content |
|---|---|
| `/gates.json` | all gates, one array, ordered by id |
| `/gates/<id lower-case>.json` | one gate |
| `/platforms.json` | all platforms |
| `/platforms/<id lower-case>.json` | one platform |
| `/authorities.json` | all authorities |
| `/authorities/<id lower-case>.json` | one authority |
| `/health.json` | `{status, gates, platforms, authorities, trustViewGeneration}` |

The served folder of the local EU-EE registry (`docker exec efti-ee-registry find /usr/share/nginx/html -type f`):

```text
/usr/share/nginx/html/50x.html
/usr/share/nginx/html/authorities/auth-summary-eu03.json
… (10 authority files)
/usr/share/nginx/html/authorities.json
/usr/share/nginx/html/gates/eu-ee.json
/usr/share/nginx/html/gates/eu-lv.json
/usr/share/nginx/html/gates.json
/usr/share/nginx/html/health.json
/usr/share/nginx/html/index.html
/usr/share/nginx/html/platforms.json
/usr/share/nginx/html/platforms/mock-edelivery.json
/usr/share/nginx/html/platforms/mock.json
```

`turvis-trust.json` is **not** served here. It is in the separate `turvis-trust` image (below).

nginx adds `Cache-Control: no-store` to every answer, has `autoindex off`, and answers any unknown
path with `404 {"error":"not found"}`. The per-entity paths are lower-case; the `id` inside keeps
its case.

## Fields

Absent optional keys are left out (never `null`). Empty collections stay (`subsets: []`,
`headers: {}`).

### Gate

| Field | Required | Meaning |
|---|---|---|
| `id` | yes | e.g. `EU-EE`; ASCII, ≤ 64 characters |
| `countryCode` | yes | ISO 3166-1 alpha-2 |
| `eDeliveryUrl` | yes | AS4 access point of the gate |
| `status` | yes | `ONLINE` or `DISABLED`. `DISABLED` is excluded from the search fan-out and the AS4 party map |
| `eDeliveryCert` | no | PEM used to verify the gate's AS4 messages. Without it the gate is left out of the party map and the trust view |
| `tlsCert` | no | PEM of the gate's HTTPS endpoint |

`allowedChainAnchors` in the YAML goes only into the Turvis trust view, not into these documents.

### Platform

| Field | Required | Meaning |
|---|---|---|
| `id` | yes | e.g. `mock` |
| `baseUrl` | yes | REST base URL the gate calls |
| `status` | yes | `ONLINE` or `DISABLED`; only `ONLINE` platforms authenticate and receive calls |
| `headers` | no | headers the gate sends **to** the platform |
| `eDeliveryCert` | no | AS4 PEM; with it the platform is reached over eDelivery, without it over REST |
| `tlsCert` | no | TLS PEM |
| `apiKey` | no | **the plaintext `X-Api-Key` the platform sends to the gate** |

### Authority

| Field | Required | Meaning |
|---|---|---|
| `id` | yes | e.g. `auth-xroad-tm` |
| `name` | yes | display name |
| `registryCode` | yes | business-registry code, matched against the X-Road `memberCode`. Not unique by design: two files with one code are denied as ambiguous |
| `subsets` | yes | eFTI subsets the authority may request; `[]` = none |

## What is served, and the apiKey

The registry serves **everything** in the YAML, including the platforms' `apiKey`. nginx does no
filtering and no auth. The consequences (ADR-011 §5):

- the registry port must never be published or proxied (`compose.yml` publishes none; the UI
  nginx does not proxy it);
- the admin routes strip `apiKey` and add `hasApiKey` ([Gates, platforms, authorities](../admin/registries.md));
- `platforms/.guard.yml` compares `X-Api-Key` with `apiKey` and strips it before handing the
  platform object to a route.

Consumers:

| Consumer | Reads |
|---|---|
| `platforms/.guard.yml` | `/platforms.json` |
| `efti/…/dataset-local`, `…/follow-up-local` | `/platforms/<id>.json` |
| `efti/…/authority/search` | `/gates.json` (ONLINE peers) |
| `xroad/.guard.yml`, `xroad/GET/provide/v1/subsets` | `/authorities.json` |
| `admin/GET/v1/{gates,platforms,authorities}`, `gates/own`, `consignment-summary` | the lists and single documents |
| edelivery (`RegistryClient`) | `/gates.json`, `/platforms.json` (AS4 party map) |

## Examples

Certificates are shortened to `MIID…`.

### Gates

```bash
curl -s -i http://127.0.0.1:27080/gates.json
```

```http
HTTP/1.1 200 OK
Server: nginx/1.30.6
Content-Type: application/json
Content-Length: 2571
Cache-Control: no-store

[
  {
    "id": "EU-EE",
    "countryCode": "EE",
    "eDeliveryUrl": "http://ee-edelivery:8081/services/msh",
    "status": "ONLINE",
    "eDeliveryCert": "-----BEGIN CERTIFICATE-----\nMIID…"
  },
  {
    "id": "EU-LV",
    "countryCode": "LV",
    "eDeliveryUrl": "http://lv-edelivery:8081/services/msh",
    "status": "ONLINE",
    "eDeliveryCert": "-----BEGIN CERTIFICATE-----\nMIID…"
  }
]
```

`/gates/eu-lv.json` is the second object alone.

### Platforms

```bash
curl -s http://127.0.0.1:27080/platforms.json
```

```json
[
  {
    "id": "mock",
    "baseUrl": "http://ruuter:8086/mock-platform",
    "status": "ONLINE",
    "headers": {
      "X-Api-Key": "mock-secret-key"
    },
    "apiKey": "mock-secret-key"
  },
  {
    "id": "mock-edelivery",
    "baseUrl": "http://ee-edelivery:8081/services/msh",
    "status": "ONLINE",
    "headers": {},
    "eDeliveryCert": "-----BEGIN CERTIFICATE-----\nMIID…"
  }
]
```

`mock` is a REST platform (the gate's own [mock platform](../platforms/mock-platform.md)); its
`headers` carry the key the gate sends to it, and `apiKey` the key it sends to the gate.

### One authority

```bash
curl -s http://127.0.0.1:27080/authorities/auth-xroad-tm.json
```

```json
{
  "id": "auth-xroad-tm",
  "name": "X-Road Transport Means Authority",
  "registryCode": "70000093",
  "subsets": [
    "EU01",
    "EU02"
  ]
}
```

`/authorities.json` holds the ten test authorities, among them `auth-xroad-test` (`70000099`), the
two ambiguous fixtures `auth-xroad-ambig-a`/`-b` (both `70000091`) and `auth-summary-none`
(`subsets: []`).

### Wrong case, and a file that is not there

```bash
curl -s -i http://127.0.0.1:27080/gates/EU-EE.json
curl -s -i http://127.0.0.1:27080/turvis-trust.json
curl -s -i http://127.0.0.1:27080/gates/
```

All three:

```http
HTTP/1.1 404 Not Found
Content-Type: application/json
Content-Length: 21
Cache-Control: no-store

{"error":"not found"}
```

## The Turvis trust view

`registry-to-json.py --trust-out <dir>` writes `turvis-trust.json` and a `health.json` for
[Turvis](./turvis.md). `docker/turvis-trust/Dockerfile` copies only `registry/gates/` and
`registry/trust-anchors/` into its build, so platforms, `apiKey`, `headers`, `tlsCert` and URLs
cannot reach the view; the script re-checks the result against an allowlist.

| Field | Meaning |
|---|---|
| `schema_version`, `generation` (sha256), `source_revision` | document metadata |
| `trust_anchors[]` | `{alias, cert_pem}` from `registry/trust-anchors/<alias>.pem` (CA certificates) |
| `parties[]` | one per gate with an `eDeliveryCert`: `party_id`, `status`, `verified_identity` (= gate id), `cert_pem`, `cert_ski`, `cert_subject_dn`, `valid_until`, `allowed_chain_anchors` |

The `turvis-trust` image is not part of the local two-gate stack. The output below is from an older
image on this machine (`efti_gate_ee-turvis-trust:latest`, built from the committed `registry/`,
gates `EU-EE` and `EU-MOCK`), read with `docker run --rm --entrypoint sh … -c 'cat …'`:

```json
{
  "schema_version": "1.0",
  "generation": "sha256:617fe8d4741bb547a60509455368f32d01f0d7d0810bc0be1f7391c21e6d1404",
  "source_revision": "unknown",
  "trust_anchors": [],
  "parties": [
    {
      "party_id": "EU-EE",
      "status": "ONLINE",
      "verified_identity": "EU-EE",
      "cert_pem": "-----BEGIN CERTIFICATE-----\nMIID…\n",
      "cert_ski": "7c1da725d85d0a2a8203ee0adb4b34bb03157397",
      "cert_subject_dn": "CN=EU-EE",
      "valid_until": "2027-08-25T14:32:17Z",
      "allowed_chain_anchors": []
    },
    {
      "party_id": "EU-MOCK",
      …
    }
  ]
}
```

Its `health.json`:

```json
{
  "status": "ok",
  "generation": "sha256:617fe8d4741bb547a60509455368f32d01f0d7d0810bc0be1f7391c21e6d1404",
  "parties": 2,
  "trustAnchors": 0
}
```

The registry's own `health.json` carries the `trustViewGeneration` of the view built from the same
revision, so the two images can be compared.

## Notes

- In the committed `registry/`, gate `EU-MOCK` uses the same certificate as `EU-EE` (same
  `cert_ski`, subject `CN=EU-EE`). The converter only prints a `WARNING: parties … share one
  certificate` for this (`shared_certificate_warnings`); it is not a build failure.
- Running the converter on the host failed here with `AttributeError: … has no attribute
  'not_valid_before_utc'`: the host has `cryptography` 41.0.7, the script needs 42 or newer. The
  image pins 50.0.1.
- The registry nginx has no `/health` route besides `/health.json`; an unknown path is a JSON 404.
- Field rules in full: `registry/README.md`.

# Requests you can make — competent authority

> **Goal:** you can send each allowed request to the gate and recognise a correct answer.

All of these are in the authority Postman collection ([Postman collections](../../reference/postman.md)),
which fills `X-Road-Id` for you. In `curl`, set these first:

```bash
XROAD=http://127.0.0.1:27087/xroad          # production: your Security Server route
CLIENT='DEV/GOV/70000099/testSubsystem'     # EU01
CLIENT_TM='DEV/GOV/70000093/ants'           # EU01 + EU02 (needed for transport-means)
```

Each call needs `-H "X-Road-Id: $(uuidgen)"`.

## `subsets` — what you are allowed to see

```bash
curl -s "$XROAD/provide/v1/subsets" -H "X-Road-Client: $CLIENT" -H "X-Road-Id: $(uuidgen)"
```
```json
{"authorityId":"auth-xroad-test","registryCode":"70000099","subsets":["EU01"]}
```

## `search` — find consignments by criteria

A local hit returns the rows at once:

```bash
curl -s -X POST "$XROAD/provide/v1/search" -H 'Content-Type: application/json' \
  -H "X-Road-Client: $CLIENT" -H "X-Road-Id: $(uuidgen)" \
  -d '{"mainTransportId":{"operator":"EQ","id":"TST-001"}}'
```
```json
[{"mainTransportId":"TST-001","transportMode":"3","status":"ACTIVE",
  "acceptanceCountry":"EE","deliveryCountry":"FI","dangerousGoods":"0","…":"…"}]
```

An identifier that is only at another gate returns `[]` with `x-poll-more: true` and a search id;
repeat the call with `{"poll":true,"searchId":"…"}` to collect the peer's rows. See
[Authority searches](../../use-cases/authority-search.md).

## `dataset` — fetch a dataset by UIL

You must request only subsets your authority holds:

```bash
curl -s -X POST "$XROAD/provide/v1/dataset" -H 'Content-Type: application/json' \
  -H "X-Road-Client: $CLIENT_TM" -H "X-Road-Id: $(uuidgen)" \
  -d '{"uil":{"gateId":"G1","platformId":"mock","datasetId":"11111111-0000-4000-8000-000000000001"},"subsets":["EU01"]}'
```
```json
{"consignment":{"grossWeightMeasure":"15000.00","…":"…"},"subsets":["EU01"],"uil":{"…":"…"}}
```

Ask for a subset you do **not** hold and the gate refuses the whole request:

```bash
curl -s -X POST "$XROAD/provide/v1/dataset" -H 'Content-Type: application/json' \
  -H "X-Road-Client: $CLIENT_TM" -H "X-Road-Id: $(uuidgen)" \
  -d '{"uil":{"gateId":"G1","platformId":"mock","datasetId":"11111111-0000-4000-8000-000000000001"},"subsets":["EU09"]}'
```
```json
{"code":"FORBIDDEN_SUBSET","deniedSubsets":["EU09"],"permittedSubsets":["EU01","EU02"],
 "authorityId":"auth-xroad-tm","status":403,"title":"Subset Access Denied","…":"…"}
```

## Also available

- **`transport-means`** — is a plate / vessel / container known (`existence`, `local`, `allgates`);
  requires `EU02`. See [Authority checks a transport means](../../use-cases/authority-transport-means.md).
- **`follow-up`** — ask the platform a question about a dataset. See
  [Authority sends a follow-up](../../use-cases/authority-follow-up.md).
- **`echo`** — connectivity, shown in [Connect](./connect.md).

# X-Road: mock vs real

> **Goal:** you can exercise the authority API against the developer mock now, and know exactly what
> changes when you switch to real X-Road.

The gate answers the same authority operations on two surfaces: a public **developer mock** that
needs no Security Server, and the **real X-Road** provider API.

## Mock mode — the developer mock

Base path `/developer/**`, no Security Server, canned answers. Good for wiring up your client and
learning the shapes.

```bash
DEVMOCK=http://127.0.0.1:27088/developer    # the gate's public developer mock

curl -s -X POST "$DEVMOCK/v1/echo" -H 'Content-Type: application/json' \
  -H 'X-Road-Client: DEV/GOV/70000097/test' -H "X-Road-Id: $(uuidgen)" \
  -d '{"hello":"world"}'
```
```json
{"authority":{"id":"auth-mock","name":"Mock Competent Authority","registryCode":"70000097",
  "status":"ACTIVE","subsets":["EU01","EU02","EU03","EU05"]},
 "echo":{"hello":"world"},"xRoadClient":"DEV/GOV/70000097/test","xRoadId":"6c159bfd-…","xRoadUserId":null}
```

The mock has a fixed authority and a fixed set of identifiers; it does not reach the database or peer
gates.

## Real connection — X-Road

Base path `/xroad/provide/**`, reached through your Security Server. Same request bodies and
responses; the differences are:

- the base path (`/xroad/provide` instead of `/developer`);
- your Security Server authenticates you and the gate enforces **your** registered subsets;
- answers come from real data, including cross-gate fan-out.

```bash
curl -s -X POST http://127.0.0.1:27087/xroad/provide/v1/echo -H 'Content-Type: application/json' \
  -H 'X-Road-Client: DEV/GOV/70000099/testSubsystem' -H "X-Road-Id: $(uuidgen)" -d '{"hello":"world"}'
```

## Side by side

| | Developer mock | Real X-Road |
|---|---|---|
| Base path | `/developer/**` | `/xroad/provide/**` |
| Security Server | not needed | required |
| Identity / subsets | fixed mock authority | your registered authority, enforced |
| Data | canned | real + cross-gate |
| Use it to | learn and wire up | go live |

# Connect — competent authority

> **Goal:** your information system can reach the gate over X-Road and be recognised as an active
> authority with the right subset permissions.

## Steps

1. **Choose your X-Road subsystem.** Your client id has the form
   `instance/memberClass/memberCode[/subsystem]`. The gate identifies you by the **`memberCode`** —
   your business-registry code — so the instance does not affect resolution.
2. **We register your organisation.** We add your `registryCode` to the gate's authority registry
   together with the **subsets** you are entitled to (e.g. `EU01`, `EU02`). Until this exists, every
   call returns `403`.
3. **Access is granted at the Security Server.** Your Security Server is allowed to call the gate's
   X-Road service; the gate's Security Server forwards your request with the `X-Road-*` headers.
4. **Verify with `echo`** (below). A `200` that echoes your authority row means you are connected.

## Headers the gate reads

| Header | Required | Meaning |
|---|---|---|
| `X-Road-Client` | yes | Your client id. The credential — the gate trusts it because the Security Server authenticated you. |
| `X-Road-Id` | yes | A **UUID** per request; the gate uses it as the request/poll id. |
| `X-Road-UserId` | no | End-user code, for audit only. Never grants access. |

## Verify

```bash
XROAD=http://127.0.0.1:27087/xroad          # production: your Security Server route to the gate
CLIENT='DEV/GOV/70000099/testSubsystem'     # your X-Road client id

curl -s -X POST "$XROAD/provide/v1/echo" \
  -H 'Content-Type: application/json' \
  -H "X-Road-Client: $CLIENT" \
  -H "X-Road-Id: $(uuidgen)" \
  -d '{"hello":"world"}'
```

```json
{"authority":{"id":"auth-xroad-test","name":"X-Road Test Authority","registryCode":"70000099","subsets":["EU01"]},
 "echo":{"hello":"world"},"xRoadClient":"DEV/GOV/70000099/testSubsystem","xRoadId":"9bc5fb74-…","xRoadUserId":null}
```

The `authority` block is your registry row: confirm your `registryCode` and `subsets` are what you
expect.

> **No X-Road yet?** Try everything against the [developer mock](./xroad-mock-vs-real.md) first — no
> Security Server required.

Next: [Requests you can make](./requests.md).

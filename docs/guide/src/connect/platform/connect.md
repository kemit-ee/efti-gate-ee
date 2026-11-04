# Connect — freight platform

> **Goal:** your platform is registered with the gate and can authenticate to upload identifiers.

## Steps

1. **We register your platform.** We add your platform to the gate's platform registry: an `id`, a
   base URL the gate calls back on, and your credential — an **API key** (REST) or an **eDelivery
   certificate**.
2. **You receive your credential.** For REST that is the `X-Api-Key` value.
3. **Verify with a first upload** (below). A `201` with your `platformId` means you are connected.

## Credentials

| Path | Credential | Header |
|---|---|---|
| REST | API key | `X-Api-Key: <your key>` |
| eDelivery | your platform's AS4 certificate | (mutually authenticated at the AS4 access point) |

The gate stores only identifiers; it will **call back on you** to fetch a dataset or deliver a
follow-up, at the base URL in your registry entry — see [Requests you can make](./requests.md).

## Verify

```bash
RUUTER=http://127.0.0.1:27086               # production: the gate's platform API base URL
KEY=mock-secret-key                         # your X-Api-Key

curl -s -X POST "$RUUTER/platforms/v1/consignments/$(uuidgen)" \
  -H 'Content-Type: text/xml' -H "X-Api-Key: $KEY" \
  -d '<ParameterIDSetCriteria><MainCarriageTransportMeansIDParameterScope><ID>PM-555</ID></MainCarriageTransportMeansIDParameterScope><MainCarriageModeCodeParameterScope><TransportModeParameterCode>3</TransportModeParameterCode></MainCarriageModeCodeParameterScope></ParameterIDSetCriteria>'
```
```json
{"datasetId":"b829cad1-…","gateId":"G1","platformId":"mock","status":"ACTIVE","rowId":"7e680d0d-…","createdAt":"…"}
```

> The eDelivery upload path signs/encrypts payloads. The in-repo crypto is test-only — see
> [Security and production readiness](../../choose/security.md).

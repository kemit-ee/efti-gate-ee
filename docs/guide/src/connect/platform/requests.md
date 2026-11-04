# Requests you can make — freight platform

> **Goal:** you can register a consignment's identifiers and have an authority find it.

All of these are in the platform Postman collection ([Postman collections](../../reference/postman.md)).

```bash
RUUTER=http://127.0.0.1:27086               # production: the gate's platform API base URL
KEY=mock-secret-key
```

## Register identifiers — short form

The short form is a `ParameterIDSetCriteria` body; the `datasetId` is the last path segment (use a
fresh UUID).

```bash
curl -s -X POST "$RUUTER/platforms/v1/consignments/$(uuidgen)" \
  -H 'Content-Type: text/xml' -H "X-Api-Key: $KEY" \
  -d '<ParameterIDSetCriteria><MainCarriageTransportMeansIDParameterScope><ID>PM-555</ID></MainCarriageTransportMeansIDParameterScope><MainCarriageModeCodeParameterScope><TransportModeParameterCode>3</TransportModeParameterCode></MainCarriageModeCodeParameterScope></ParameterIDSetCriteria>'
```
```json
{"datasetId":"b829cad1-…","gateId":"G1","platformId":"mock","status":"ACTIVE","rowId":"7e680d0d-…","createdAt":"…"}
```

## Register identifiers — full FTI004

Post a full `FTI004UploadIdentifierRequest` to `POST /platforms/v1/consignments` (the `datasetId` is
inside the XML). Same `201` shape. The gate rejects an FTI004 whose `gateId` is not this gate with
`403`.

## Send a new version

Upload the same `datasetId` again with new values. Storage is append-only — the latest version wins
and previous versions are retained.

## Missing or wrong key → 401

```bash
curl -s -X POST "$RUUTER/platforms/v1/consignments" -H 'Content-Type: text/xml' -d '<x/>'
```
```json
{"detail":"X-Api-Key is missing or does not match a registered platform.","status":401,"title":"Unauthorized","…":"…"}
```

## What the gate calls back on you

Your platform must answer the gate when an authority asks for a dataset or sends a follow-up, at the
base URL in your registry entry. See [Mock platform vs real platform](./mock-vs-real.md) for the
endpoints your platform must expose.

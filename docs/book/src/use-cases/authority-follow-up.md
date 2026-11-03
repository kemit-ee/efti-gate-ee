# An authority sends a follow-up

**Goal.** After reading a dataset, the authority has a question for the platform that holds it
("please send the air waybill number"). It sends a follow-up through the gate, referring to its
dataset request. The gate delivers it to the platform, or to the gate that holds the dataset.

**Actors.**

| Actor | Here |
|---|---|
| Competent authority | `auth-xroad-tm`, `X-Road-Client: EE/GOV/70000093/ants` (dev fixture, public in the repo). No subset is needed for a follow-up. |
| Gates | EU-EE (`127.0.0.1:27087`), EU-LV (`127.0.0.1:28087`) |
| Platform | `mock` on each gate |

Routes: [`dataset`](../api/authorities/dataset.md), [`follow-up`](../api/authorities/follow-up.md).

```text
Authority IS              EU-EE                               EU-LV                platform
    |                       |                                   |                     |
    |-- dataset (X-Road-Id = D1, uil EU-EE) -> platform ---------------------------- >|
    |<-- dataset ----------|                                   |                     |
    |-- follow-up (referenceIds [D1]) -> follow_up_log PENDING -> platform ---------->|
    |                       |   follow_up_log DELIVERED         |                     |
    |<-- 201 uil ----------|                                   |                     |
    |                       |                                   |                     |
    |-- dataset (X-Road-Id = D2, uil EU-LV) == FTI009 ========>|-> platform -------->|
    |<-- dataset ----------|<============ FTI010 ==============|                     |
    |-- follow-up (referenceIds [D2])                           |                     |
    |                       |== FTI025 (AS4) =================>| follow_up_log PENDING
    |                       |                                   |-> platform -------->|
    |                       |                                   | follow_up_log DELIVERED
    |                       |<================ FTI030 =========|                     |
    |<-- 201 uil ----------|                                   |                     |
```

## Steps

### 1. Request the dataset and keep its X-Road-Id

```bash
D1=$(cat /proc/sys/kernel/random/uuid)
curl -i -X POST http://127.0.0.1:27087/xroad/provide/v1/dataset \
  -H 'Content-Type: application/json' \
  -H 'X-Road-Client: EE/GOV/70000093/ants' \
  -H "X-Road-Id: $D1" \
  -d '{"uil":{"datasetId":"11111111-0000-4000-8000-000000000004","gateId":"EU-EE","platformId":"mock"},"subsets":["EU01"]}'
```

```http
HTTP/1.1 200 OK
content-type: application/json

{"consignment":{"grossWeightMeasure":"15000.00",…},"subsets":["EU01"],"uil":{"datasetId":"11111111-0000-4000-8000-000000000004","gateId":"EU-EE","platformId":"mock"},"xml":"<SpecifiedSupplyChainConsignment\n    xmlns:rsm=\"urn:eu:move:eFTI:data:standard:FTI010GetCmdsRe…"}
```

`D1` was `4e14c998-2580-4d2d-bf22-f4b86ff20509` in this run.

### 2. Send the follow-up (local)

Same `uil`, `referenceIds` = `[D1]`, a new `X-Road-Id`.

```bash
curl -i -X POST http://127.0.0.1:27087/xroad/provide/v1/follow-up \
  -H 'Content-Type: application/json' \
  -H 'X-Road-Client: EE/GOV/70000093/ants' \
  -H "X-Road-Id: $(cat /proc/sys/kernel/random/uuid)" \
  -d "{\"uil\":{\"datasetId\":\"11111111-0000-4000-8000-000000000004\",\"gateId\":\"EU-EE\",\"platformId\":\"mock\"},
       \"referenceIds\":[\"$D1\"],
       \"message\":\"Please send the air waybill number.\"}"
```

```http
HTTP/1.1 201 Created
content-type: application/json

{"datasetId":"11111111-0000-4000-8000-000000000004","gateId":"EU-EE","platformId":"mock"}
```

### 3. See what the gate recorded

The `X-Road-Id` of step 2 (`3a3e60a9-…` in this run) is the `query_id`:

```bash
docker exec efti-ee-database psql -U efti efti -c \
  "select requesting_gate_id, destination_platform_id, dataset_request_id, status, payload
     from follow_up_log where query_id='3a3e60a9-37b3-453b-b504-a2fbff44ebcf' order by revision"
```

```text
 requesting_gate_id | destination_platform_id |          dataset_request_id          |  status   |               payload
--------------------+-------------------------+--------------------------------------+-----------+-------------------------------------
 EU-EE              | mock                    | 11111111-0000-4000-8000-000000000004 | PENDING   | Please send the air waybill number.
 EU-EE              | mock                    | 11111111-0000-4000-8000-000000000004 | DELIVERED | Please send the air waybill number.
```

### 4. A dataset at another gate

```bash
D2=$(cat /proc/sys/kernel/random/uuid)
curl -i -X POST http://127.0.0.1:27087/xroad/provide/v1/dataset \
  -H 'Content-Type: application/json' \
  -H 'X-Road-Client: EE/GOV/70000093/ants' \
  -H "X-Road-Id: $D2" \
  -d '{"uil":{"datasetId":"22222222-0000-4000-8000-000000000004","gateId":"EU-LV","platformId":"mock"},"subsets":["EU01"]}'
```

```http
HTTP/1.1 200 OK
content-type: application/json

{"consignment":{"grossWeightMeasure":"15000.00",…},"subsets":["EU01"],"uil":{"datasetId":"22222222-0000-4000-8000-000000000004","gateId":"EU-LV","platformId":"mock"},"xml":"<SpecifiedSupplyChainConsignment xmlns:udt=\"urn:eu:move:eFTI:data:standard:UnqualifiedDataType:…"}
```

### 5. Send the follow-up (remote)

```bash
FID=$(cat /proc/sys/kernel/random/uuid)
curl -i -X POST http://127.0.0.1:27087/xroad/provide/v1/follow-up \
  -H 'Content-Type: application/json' \
  -H 'X-Road-Client: EE/GOV/70000093/ants' \
  -H "X-Road-Id: $FID" \
  -d "{\"uil\":{\"datasetId\":\"22222222-0000-4000-8000-000000000004\",\"gateId\":\"EU-LV\",\"platformId\":\"mock\"},
       \"referenceIds\":[\"$D2\"],
       \"message\":\"Please confirm the container seal numbers.\"}"
```

```http
HTTP/1.1 201 Created
content-type: application/json

{"datasetId":"22222222-0000-4000-8000-000000000004","gateId":"EU-LV","platformId":"mock"}
```

EU-EE sent FTI025 to EU-LV. EU-LV's edelivery log for this id (`b5b5dc9c-…` in this run):

```text
"message":"Handling 'FTI025LodgeFollowUpCommRequest' from EU-EE:b5b5dc9c-e185-4b0c-a8f3-bf2ec6805fa9:EU-LV"
"message":"POST http://ruuter:8086/efti/api/v1/follow-up-xml in 125ms - 201"
```

EU-LV recorded it (`docker exec efti-lv-database psql …`, same query as step 3):

```text
 requesting_gate_id | destination_platform_id |          dataset_request_id          |  status   |                  payload
--------------------+-------------------------+--------------------------------------+-----------+--------------------------------------------
 EU-LV              | mock                    | 22222222-0000-4000-8000-000000000004 | PENDING   | Please confirm the container seal numbers.
 EU-LV              | mock                    | 22222222-0000-4000-8000-000000000004 | DELIVERED | Please confirm the container seal numbers.
```

EU-EE keeps no `follow_up_log` row for a follow-up it forwarded.

### 6. A retry with the same X-Road-Id

```bash
curl -i -X POST http://127.0.0.1:27087/xroad/provide/v1/follow-up \
  -H 'Content-Type: application/json' \
  -H 'X-Road-Client: EE/GOV/70000093/ants' \
  -H "X-Road-Id: $FID" \
  -d "{\"uil\":{\"datasetId\":\"22222222-0000-4000-8000-000000000004\",\"gateId\":\"EU-LV\",\"platformId\":\"mock\"},
       \"referenceIds\":[\"$D2\"],
       \"message\":\"Please confirm the container seal numbers.\"}"
```

```http
HTTP/1.1 409 Conflict
content-type: application/problem+json

{"code":"DUPLICATE_REQUEST_ID","detail":"This X-Road-Id has already been processed. Retry with a new request id if this is a new request.","status":409,"title":"Duplicate Request ID","type":"https://api.efti.ee/errors/duplicate-request-id"}
```

The message is not sent twice. A new follow-up needs a new `X-Road-Id`.

## The other direction

From EU-LV to EU-EE the calls are the same with base `http://127.0.0.1:28087/xroad` and an
EU-EE `uil`; the answer is `201` with the EU-EE `uil`
([follow-up](../api/authorities/follow-up.md#remote-follow-up-eu-lv--eu-ee)).

## Notes

- Check a `201` body for an `error` key: a failure at this gate's platform (unknown platform,
  platform unreachable, log write failed) is also answered `201`
  ([follow-up](../api/authorities/follow-up.md#notes)).
- `requesting_gate_id` holds the destination gate (`uil.gateId`), and `dataset_request_id` holds
  the dataset id, not `referenceIds`. The authority is not recorded.
- The receiving side of step 5 is described in [A peer gate asks this gate](./peer-gate-request.md).
- Postman: **1a / Dataset and follow-up / EE follow-up - remote (EU-LV, AS4 FTI025)** and
  **… - local (EU-EE)**.

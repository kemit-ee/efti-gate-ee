# Verify with Postman

The repo ships a Postman collection for the two-gate stack. It covers every endpoint a peer gate, a
competent authority or a platform can call, plus the gate-internal hops behind them, in both
directions. Every request carries tests, so a green result means the answer was checked, not just
that it arrived.

**Prerequisite:** both gates are running ([chapter 2](./run-locally.md)). Check with
`curl http://127.0.0.1:27086/efti/health/ready` (and 28086).

## Files

Under `local/two-gate/postman/`:

| File | Purpose |
|---|---|
| `eFTI-Gate-two-gate.postman_collection.json` | 178 requests in 16 folders |
| `two-gate.postman_environment.json` | Base URLs for both gates, dev tokens, X-Road clients, seeded dataset ids |
| `build.py` | Generates both files (see [Regenerating](#regenerating-the-collection)) |

## Import

1. In Postman: **Import**, then drop both JSON files.
2. In the environment selector (top right), pick **eFTI two-gate (local)**.
3. Open the collection **eFTI Gate - local two-gate stack (EU-EE + EU-LV)**.

The collection and environment have fixed ids, so importing a newer version replaces the old one.

> **Postman on the web** can't reach `127.0.0.1` by itself. Use the desktop app, or the web app
> with the Postman desktop agent.

## The folders

Folder names end in `a` for EU-EE and `b` for EU-LV. Each `a`/`b` pair tests the same thing from
the other side. Folders 6, 7, 8 and 10 run against EU-EE; EU-LV answers the same on 28xxx.

| Folder | Who calls | What it proves |
|---|---|---|
| **0. Health** | — | Ruuter (and its DB), Ruuter-xroad and edelivery of both gates answer |
| **1a / 1b. CA → Gate** | a competent authority over X-Road | the identity guard, subsets, search, transport means, dataset and follow-up. Local requests are answered by this gate; remote ones go to the other gate over AS4 |
| **2a / 2b. G2G** | the gate itself | edelivery wraps FTI019 (search), FTI009 (dataset) and FTI025 (follow-up) in AS4, sends them to the peer and returns its answer |
| **3a / 3b. G2G inbound** | the receiving edelivery | the handlers that answer an inbound AS4 request, and the public AS4 edge `/services/msh` |
| **4a / 4b. Core authority API** | the X-Road adapter / UI (gate-internal) | the same functions one layer down, to tell an adapter problem from a core problem |
| **5a / 5b. Platform → Gate** | a freight platform | identifier upload (short and full FTI004), the API key, the UIL ownership check, the eDelivery upload path |
| **6. Administrators** | an administrator (dev-login JWT) | login, `auth/user`, logout; users; read-only registries; consignments, read models, audit. The folder logs in by itself |
| **7. Operations** | an operator, CronManager | health probes of every service; the seven `/ops/v1` jobs with safe parameters |
| **8. Developer mock** | an authority developer | all routes of the public X-Road developer mock |
| **10. Gate internals** | the gate's own containers | registry documents, ReSql, xml-mapper conversions |
| **9. Known issues** | — | requests that show a known defect; they **fail on purpose** ([Known issues](../reference/known-issues.md)) |

Every request is listed in [The Postman collection](../reference/collection.md).

## Try these first

Send a few by hand to get a feel for it:

1. **0. Health → `EE ruuter health/ready`**: `200 "OK"`.
2. **1a → Identity guard → `EE echo`**: `200` with the authority `auth-xroad-test` that the
   `X-Road-Client` header resolves to.
3. **1a → Search → `EE search - local hit TST-001`**: `200` with EU-EE's two TST-001 rows. A local
   hit answers at once and does not ask other gates; that is by design.
4. **1a → Search → `EE search - LV-AB123 (only at EU-LV) starts fan-out`**: `200`, body `[]`,
   header `x-poll-more: true` and `x-search-id: <uuid>`. EU-EE has no such plate, so it has asked
   EU-LV over AS4.
5. **1a → Search → `EE search - poll LV-AB123`**: `200`, header `x-poll-more: false`, one row with
   `uil.gateId: "EU-LV"`. **This one result proves the whole path:** authority → EE X-Road adapter →
   EE core → EE edelivery → AS4 → LV edelivery → LV core → LV database, and back.
6. **2b → `LV->EE FTI009 dataset`**: the same kind of trip the other way, at the XML level. The
   answer is an `FTI010GetCmdsResponse`.

## How the requests work

- **A fresh id on every request.** The collection's pre-request script puts a new UUID in `{{rid}}`.
  Requests use it as `X-Road-Id` (X-Road) or `X-Request-Id` (gate-internal) and as the message id
  inside the FTI XML. The X-Road API rejects a missing or non-UUID `X-Road-Id` with 400.
- **No Security Server locally.** In production the X-Road Security Server sets `X-Road-Client`.
  Here the request sets it itself:

  | Client | Authority | Subsets |
  |---|---|---|
  | `EE/GOV/70000099/testSubsystem` | `auth-xroad-test` | `EU01` |
  | `EE/GOV/70000093/ants` | `auth-xroad-tm` | `EU01`, `EU02`, needed for transport means |

- **Searches across gates take two steps.** This applies to `search` and to `transport-means` with
  `scope: allgates`. On a local miss the gate starts the AS4 fan-out and answers at once with
  `x-poll-more: true` and `x-search-id`. The test script stores the id in a collection variable
  (`ee_search_id`, `lv_tm_search_id`, …). The **poll** request sends
  `{"poll": true, "searchId": "{{ee_search_id}}"}` with a new `X-Road-Id`.
  - By hand: if the poll still says `x-poll-more: true`, press Send again.
  - In the Collection Runner: the poll repeats itself (up to 10 times) until it's done.
- **Follow-ups refer to a dataset request.** "follow-up - remote" sends the `X-Road-Id` of the
  "dataset - remote" request before it as its `referenceIds`. Run that one first.
- **The XML bodies come from the schema samples.** The FTI bodies are built from
  `code/xml-mapper/xsd/<FTI>/sample.xml`, with the UIL and ids swapped for variables.

## Run the whole collection

1. Click the collection, then **Run**.
2. Untick folder **9. Known issues**.
3. Click **Run**.

Expect every request green: 173 requests, 307 tests. The run takes about 15 seconds.

The uploads in folder 5 create new datasets each time (fresh UUIDs), so you can run the collection
as often as you like. To go back to only the sample data, see
[Reload or start clean](./sample-data.md#reload-or-start-clean).

## Regenerating the collection

The collection is generated, not hand-written. To change a request, edit
`local/two-gate/postman/build.py` and run:

```bash
python3 local/two-gate/postman/build.py
```

This rewrites both JSON files and the request list in this book
([The Postman collection](../reference/collection.md)). Re-import the JSON files in Postman.

Next: [Run the checks from the command line](./newman.md).

# Use cases

Each use case is one complete task, run end to end on the local two-gate stack. Every step shows the
exact request and the real response, and links to the reference page of the endpoint.

| Use case | Who | What happens | Gates involved |
|---|---|---|---|
| [A platform registers a consignment](./platform-registers-consignment.md) | freight platform | uploads identifiers (short form, full FTI004), sends a new version, and an authority finds it at both gates | EU-EE, EU-LV |
| [An authority checks a transport means](./authority-checks-transport-means.md) | competent authority at the roadside | is this plate / vessel / container known: existence, local, all gates | EU-EE, EU-LV |
| [An authority searches for consignments](./authority-searches.md) | competent authority | search by criteria: a local hit, then a miss that fans out to the other gate, poll, and the other direction | EU-EE ⇄ EU-LV |
| [An authority retrieves a dataset](./authority-retrieves-dataset.md) | competent authority | search, pick a UIL, fetch the dataset locally and from the other gate; a denied subset | EU-EE ⇄ EU-LV |
| [An authority sends a follow-up](./authority-follow-up.md) | competent authority | ask the platform a question about a dataset it fetched, locally and at the other gate | EU-EE ⇄ EU-LV |
| [A peer gate asks this gate](./peer-gate-request.md) | another member state's gate | FTI019, FTI009 and FTI025 over AS4, with the log lines on both sides | EU-EE → EU-LV |
| [An administrator manages the gate](./administrator.md) | gate administrator | log in, check the registries, add a user, revoke their token, look at consignments and the audit log, log out | EU-EE |
| [Operations: health and scheduled jobs](./operations.md) | operator | check that a gate is healthy, trace a failed request through the logs, run a scheduled job by hand | EU-EE |

## How the parts fit

```text
  platform ──1. upload identifiers──►  EU-EE  ◄──AS4──►  EU-LV  ◄──2. search / transport means── authority
                                        │                  │
                                        │◄── 3. dataset ───┤        (the gate fetches the dataset
                                        │◄── 4. follow-up ─┤         from the platform on demand)
                                        ▼
                                  platform answers
```

1. A **platform** registers what it carries (identifiers only; the data stays at the platform).
2. An **authority** looks for a vehicle or a consignment. Its own gate answers from its register;
   on a miss it asks the other gates over AS4.
3. With a UIL from the answer, the authority asks for the **dataset**. The gate that owns the UIL
   fetches it from the platform, filtered to the authority's subsets.
4. Optionally the authority sends the platform a **follow-up** message about that dataset.

Administrators and operators keep this running: [administrator](./administrator.md),
[operations](./operations.md).

## Before you start

- Both gates are running: [Run two gates locally](../getting-started/run-locally.md).
- The sample data is loaded: [Load the sample data](../getting-started/sample-data.md). Identifiers
  that exist at only one gate are listed in [Sample data](../reference/sample-data.md).
- Ids in the examples (search ids, new dataset ids, request ids, timestamps) differ on your run. Use
  fresh UUIDs for every `X-Road-Id`, `X-Request-Id` and uploaded dataset.

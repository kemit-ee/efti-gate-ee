# eFTI Gate (EE)

The Estonian **eFTI Gate** connects freight platforms, competent authorities and the gates of other
EU member states, under the electronic Freight Transport Information Regulation (EU) 2020/1056.

- **Platforms** register consignment identifiers at their gate. The data itself stays at the
  platform.
- **Authorities** search those identifiers and ask for the datasets, over X-Road.
- **Gates** forward searches, dataset requests and follow-ups to each other over AS4 (eDelivery)
  when the data belongs to another member state.

This book is the complete reference for the gate's interfaces:
- every endpoint, for every audience, with its parameters and every status code it can return;
- real requests and the responses they produced;
- end-to-end use cases;
- the data and message formats.

Every example was run on a local stack of **two gates**, EU-EE and EU-LV, exchanging AS4 messages.
The same stack and a Postman collection let you run them yourself.

```bash
local/two-gate/gate.sh up       # two gates, seeded, talking AS4
local/two-gate/gate.sh smoke    # 174 requests through Postman's runtime (Newman)
```

```text
┌─────────────────────────┬───────────────────┬──────────────────┐
│                         │          executed │           failed │
├─────────────────────────┼───────────────────┼──────────────────┤
│                requests │               174 │                0 │
├─────────────────────────┼───────────────────┼──────────────────┤
│              assertions │               307 │                0 │
└─────────────────────────┴───────────────────┴──────────────────┘
```

**Repository:** [kemit-ee/efti-gate-ee](https://github.com/kemit-ee/efti-gate-ee)

## Start here

| You are | You call the gate through | Start with | Then |
|---|---|---|---|
| A **competent authority** integrating its information system | X-Road | [Competent authorities (X-Road)](./api/authorities/index.md) | [search](./api/authorities/search.md), [dataset](./api/authorities/dataset.md), [use cases](./use-cases/authority-searches.md), [Developer mock](./api/authorities/developer-mock.md) |
| A **freight platform** | REST with an API key, or AS4 | [Freight platforms](./api/platforms/index.md) | [Upload (REST)](./api/platforms/upload-rest.md), [What the gate calls on a platform](./api/platforms/platform-side-api.md) |
| Operator of **another member state's gate** | AS4 | [Peer gates (AS4)](./api/gates/index.md) | [AS4 endpoint](./api/gates/as4-endpoint.md), the message pairs, [certificates](./getting-started/certificates.md) |
| A **gate administrator** | the admin UI or its API | [Administrators](./api/admin/index.md) | [use case](./use-cases/administrator.md) |
| **Operating** a gate | probes, scheduled jobs, logs | [Operations](./api/operations/index.md) | [use case](./use-cases/operations.md), [Troubleshooting](./reference/troubleshooting.md) |
| A **developer of the gate** | everything | [Getting started](./getting-started/prerequisites.md) | [Gate internals](./api/internal/index.md), [Known issues](./reference/known-issues.md) |

Every endpoint on one page: [Endpoint map](./api/index.md). Who may call what:
[Permissions matrix](./data/permissions.md).

## How the book is organised

| Part | What is in it |
|---|---|
| **Getting started** | Run two gates locally, load sample data, create and exchange gate certificates, verify everything with Postman and Newman. |
| **Use cases** | Eight complete tasks, from a platform upload to a cross-gate search, each run end to end with real requests and answers. |
| **API reference** | Every endpoint, by audience. One page per endpoint or group, built the same way: request headers, parameters and body; every response status; examples; notes. |
| **Data and messages** | The UIL, eFTI subsets, search criteria, the dataset content (FTI010), the error catalogue, the permissions matrix. |
| **Reference** | Ports and credentials, sample data, the Postman collection request by request, troubleshooting, known issues. |

## What runs where

```mermaid
flowchart LR
  authorityEE["authority"] -- X-Road provider API --> rxEE["ruuter-xroad :27087"]
  platformEE["platform"] --> rEE["ruuter :27086<br/>(+ /admin, /auth, /ops)"]
  authorityLV["authority"] -- X-Road provider API --> rxLV["ruuter-xroad :28087"]
  platformLV["platform"] --> rLV["ruuter :28086"]

  subgraph EE["EU-EE (Compose project efti-ee)"]
    rxEE
    rEE
    edEE["edelivery :27081"]
    infraEE["resql · postgres · registry · xml-mapper<br/>TIM · developer mock :27088"]
    rEE --- edEE
    edEE --- infraEE
  end

  subgraph LV["EU-LV (Compose project efti-lv)"]
    rxLV
    rLV
    edLV["edelivery :28081"]
    infraLV["resql · postgres · registry · xml-mapper<br/>TIM · developer mock :28088"]
    rLV --- edLV
    edLV --- infraLV
  end

  edEE <-- "AS4 over efti-g2g" --> edLV
```

- **The same code, twice.** Each gate is the repo's `compose.yml` started as its own Compose
  project. They differ only in their gate id, AS4 key, registry and sample data.
- **The only link is AS4.** The edelivery containers share one Docker network, `efti-g2g`; nothing
  else of one gate can reach the other.

## How to read the examples

- **Real output.** Every response block is what the local stack answered on 3 November 2026 (branch
  `dev` at PR #380), shortened with `…` where long. Ids and timestamps differ on your run.
- **Not run locally.** Some behaviours need a component to fail (a database down, a platform that
  times out) or something the stack doesn't have (an X-Road Security Server). The pages describe
  them from the code and say so.
- **Code over documents.** Where the DSL and an older document in the repository disagree, the book
  describes what the code does and notes the difference.
- **Defects are recorded, not hidden.** Behaviour that looks wrong is described as it is, and
  collected in [Known issues](./reference/known-issues.md).

> **Local only.** Every key, token and password in this book is a development value that is already
> public in the repository. Never use them in a deployed environment.

# eFTI Gate (EE)

The Estonian **eFTI Gate** connects freight platforms, competent authorities and the gates of other
EU member states. It does this under the electronic Freight Transport Information Regulation
(EU) 2020/1056.

- **Platforms** register consignment identifiers at their gate.
- **Authorities** search those identifiers and request the datasets.
- **Gates** forward requests to each other over AS4 (eDelivery) when the data lives in another
  member state.

This book shows how to run **two gates on your own machine**, EU-EE and EU-LV, that talk to each
other over AS4. It then shows how to check every external endpoint with a ready-made Postman
collection.

```bash
local/two-gate/gate.sh up       # two gates, seeded, talking AS4
local/two-gate/gate.sh smoke    # 108 requests through Postman's runtime (Newman)
```

```text
┌─────────────────────────┬───────────────────┬──────────────────┐
│                         │          executed │           failed │
├─────────────────────────┼───────────────────┼──────────────────┤
│                requests │               108 │                0 │
├─────────────────────────┼───────────────────┼──────────────────┤
│              assertions │               214 │                0 │
└─────────────────────────┴───────────────────┴──────────────────┘
```

**Repository:** [kemit-ee/efti-gate-ee](https://github.com/kemit-ee/efti-gate-ee)

## What runs where

```text
                 X-Road provider API                         X-Road provider API
 authority ──►  ruuter-xroad :27087                          ruuter-xroad :28087  ◄── authority
 platform  ──►  ruuter       :27086                          ruuter       :28086  ◄── platform
                   │                                             │
                edelivery :27081  ◄──── AS4 over efti-g2g ────►  edelivery :28081
                   │                                             │
                resql · postgres · registry · xml-mapper      resql · postgres · registry · xml-mapper
                 ── EU-EE (Compose project efti-ee) ──         ── EU-LV (Compose project efti-lv) ──
```

- **The same code, twice.** Each gate is the repo's `compose.yml` started as its own Compose
  project. They differ only in their gate id, AS4 key, registry and sample data.
- **The only link is AS4.** The edelivery containers share one Docker network, `efti-g2g`; nothing
  else of one gate can reach the other.

## Read in order

Follow these chapters the first time. When you're done you'll have:
- two running gates with sample data;
- your own gate certificates, exchanged between the gates;
- a Postman collection showing every Gate-to-Gate, Authority-to-Gate and Platform-to-Gate endpoint
  working.

1. [Prerequisites](./getting-started/prerequisites.md)
2. [Run two gates locally](./getting-started/run-locally.md)
3. [Load the sample data](./getting-started/sample-data.md)
4. [Create and exchange gate certificates](./getting-started/certificates.md)
5. [Verify with Postman](./getting-started/postman.md)
6. [Run the checks from the command line](./getting-started/newman.md)
7. [What to read next](./getting-started/next-steps.md)

The [Reference](./reference/ports-and-credentials.md) part collects ports, credentials, the sample
datasets, every request of the collection, troubleshooting and known issues.

## Audience

This book is for developers, testers and integrators who need a working gate on localhost. It is
not for operators of a production gate. Deployment and operations are documented in the
repository under `docs/specs/deploy/` and `docs/runbooks/`.

> **Local only.** Every key, token and password in this book is a development value that is already
> public in the repository. Never use them in a deployed environment.

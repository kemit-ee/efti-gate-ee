# Connect to our gate

_For a competent authority, a freight platform, or a peer gate connecting to this gate._

Three kinds of partner connect to the gate. Pick your track; each one tells you your role, how to
establish trust with us, and exactly which requests you may make, with a Postman collection.

| You are | You connect over | Track |
|---|---|---|
| A competent authority (national information system) | X-Road | [Competent authority](./authority/index.md) |
| A freight platform | REST (API key) or eDelivery | [Freight platform](./platform/index.md) |
| Another member state's gate | eDelivery AS4 | [Peer gate](./peer-gate/index.md) |

## The eFTI four-corner model, briefly

_(stage 2: short generic context — platform holds data; authority asks; gates route cross-border;
the gate stores identifiers only — one small Mermaid)_

> New to the gate? You can try everything against our **mock/developer endpoints** first, then switch
> to the real connection. Each track has a "mock vs real" page, summarised in
> [Mock and real services](../reference/mocks.md).

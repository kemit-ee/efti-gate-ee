# Messages exchanged — peer gate

> **Goal:** you can send each cross-border message to this gate's MSH endpoint and recognise a correct
> receipt and answer.

A real AS4 message is signed and encrypted, so it is produced by a gate, not typed by hand. This page
shows what each message pair is and how the endpoint behaves; the signed round trip is exercised by
the two-gate test stack ([Test it thoroughly](../../deploy/test.md)).

## The MSH endpoint

`POST /services/msh` — receives a multipart AS4 `UserMessage` and answers with a signed receipt, or a
SOAP fault. `GET` reports liveness (see [Connect](./connect.md)).

The sender in an AS4 message must be a gate in our registry; the key identifier must name our
certificate. A message from an unregistered gate, or a malformed envelope, is rejected with a SOAP
fault (`EBMS:0004`), and a wrong/expired certificate with a signature or decryption fault
(`EBMS:0101` / `EBMS:0102`).

## Message pairs

| You send | This gate answers | Purpose |
|---|---|---|
| `FTI019SearchIdentifierRequest` | `FTI021SearchIdentifierResponse` | identifier search |
| `FTI009GetCmdsRequest` | `FTI010GetCmdsResponse` | fetch a dataset |
| `FTI025LodgeFollowUpCommRequest` | `FTI030LodgeFollowUpCommResponse` | follow-up |
| `hello` | signed receipt, no business reply | connectivity |

_(stage 3: a captured example envelope and receipt for one pair, trimmed)_

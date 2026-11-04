# Connect: certificate exchange — peer gate

> **Goal:** this gate and your gate trust each other's AS4 messages — each holds the other's public
> certificate and can reach the other's MSH endpoint.

## Steps

1. **Exchange public certificates, out of band.** You send us your gate's **public** AS4 certificate
   (`own.crt`) and your `eDeliveryUrl`; we send you ours. Confirm each certificate's SHA-256
   fingerprint over a separate channel.
2. **Each gate registers the other.** We add your gate to our registry (`id`, `countryCode`,
   `eDeliveryUrl`, `eDeliveryCert`); you add ours. Each gate's registry then holds the other's
   certificate, which is how signatures are verified and payloads encrypted.
3. **Verify the endpoint is reachable** (below), then exchange a signed `hello`.

## Send the public certificate only

Send `own.crt` (PEM). **Never** send `own.key` or the `.p12` keystore — those hold the private key.
Name it clearly, e.g. `<your-gate-id>-as4.pem`.

## Verify the MSH endpoint

The AS4 message service handler answers `GET` with a liveness line:

```bash
curl -s http://127.0.0.1:27081/services/msh      # production: your peer's published eDeliveryUrl
```
```text
eDelivery MSH endpoint is up, please send POST requests
```

A real message is a signed, encrypted multipart `POST` — see [Messages exchanged](./messages.md).

> **Production crypto.** The signing and verification behind this exchange are **not** the in-repo
> implementation in production — see [Security and production readiness](../../choose/security.md).

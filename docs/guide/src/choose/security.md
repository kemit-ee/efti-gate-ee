# Security and production readiness

_For decision makers and the deployment team. Read this before relying on the open-source build for
anything beyond evaluation._

## What is safe for evaluation but not for production

The open-source gate in this repository **can** sign its AS4 payloads, verify the signatures of
incoming ones, and encrypt/decrypt payloads. That built-in cryptography is there so you can run,
demonstrate and test a complete gate end to end.

> **It is not for production.** The in-repository signing, signature verification and
> payload encryption/decryption are **considered unsafe to use in production**. In a production
> deployment these cryptographic operations are performed by a separate component that is **not open
> source**, and the in-repo implementation must not be relied on for real security.

## What this means per reader

_(stage 2: short bullets — evaluators/testers: fine to use as-is on the local stack; operators:
wire the production crypto component, do not expose the local crypto; connecting parties: trust is
established by certificate exchange + registry, see each track)_

## The rest of the security model (unchanged)

_(stage 2: certificate exchange for peer gates, mTLS for platforms, X-Road for authorities, the gate
stores no dataset content — link each to its track)_

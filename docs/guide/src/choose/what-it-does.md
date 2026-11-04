# What an eFTI Gate does

_For decision makers. No commands here — just what the gate is and why it matters._

## In one picture

_(stage 2: Mermaid — platform → gate ⇄ peer gates, authority → gate → platform)_

## The essentials

- **It is routing infrastructure, not a data store.** The gate keeps consignment identifiers and a
  little searchable metadata. The full dataset stays at the platform and is fetched on demand.
- **Three kinds of partner connect to it:** freight platforms (register identifiers), competent
  authorities (search and request data, over X-Road nationally), and the gates of other member
  states (cross-border, over eDelivery AS4).
- **Compliance:** it implements the authority-access and cross-border parts of Regulation (EU)
  2020/1056 and its delegated/implementing acts. Full application date: **9 July 2027**.

## Why the "identifiers only" design matters

_(stage 2: data minimisation / GDPR, blast radius, why this simplifies your compliance)_

## What you still own

_(stage 2: your platform/authority integrations, your registry entries, certificates; the gate does
not certify platforms)_

Next: [Deployment models](./deployment-models.md).

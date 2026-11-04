# Deploy the gate

> **Goal:** a gate is running and healthy, and (for a cross-border test) a second gate is running and
> reachable from the first.

## Start a gate

_(stage 2: `cd local` then `docker compose --env-file gates/g1.env up -d --wait`; what `up` does;
checking health)_

## Start a second gate (for cross-border testing)

_(stage 2: `gates/g2.env`; the shared `efti-g2g` network; the expected harmless network warning)_

## Configure a gate

_(stage 2: the per-gate env file — id, country, ports, keystore, sample data; the registry entries
in `network/`)_

## Add more gates

_(stage 2: copy an env file, `keygen`, `up`; N gates = N env files)_

Next: [Test it thoroughly](./test.md).

# What to read next

You now have two gates exchanging AS4 messages, sample data in both, your own certificates, and a
collection that checks every external endpoint.

**In this book:**

- [Ports and credentials](../reference/ports-and-credentials.md): every address and dev secret in
  one place.
- [Sample data](../reference/sample-data.md): each seeded dataset, and which identifiers prove a
  search crossed gates.
- [The Postman collection](../reference/collection.md): every request, its method and URL.
- [Troubleshooting](../reference/troubleshooting.md) and [Known issues](../reference/known-issues.md).

**In the repository** (links go to the `dev` branch):

| Topic | Where |
|---|---|
| One gate with everything (UI, TARA login, mocks, CronManager, observability) | `docker compose up --build -d` from the repo root; see [`README.md`](https://github.com/kemit-ee/efti-gate-ee/blob/dev/README.md) |
| The X-Road provider API, case by case with verified answers | [`docs/test-cases/xroad-provide.md`](https://github.com/kemit-ee/efti-gate-ee/blob/dev/docs/test-cases/xroad-provide.md) |
| Registries: gates, platforms, authorities, certificates | [`registry/README.md`](https://github.com/kemit-ee/efti-gate-ee/blob/dev/registry/README.md) |
| AS4 key rotation and certificate expiry | [`docs/runbooks/certificate-expiry.md`](https://github.com/kemit-ee/efti-gate-ee/blob/dev/docs/runbooks/certificate-expiry.md) |
| Trust boundaries between gate, peers and platforms | [`docs/architecture/security-and-compliance/perimeter-trust-model.md`](https://github.com/kemit-ee/efti-gate-ee/blob/dev/docs/architecture/security-and-compliance/perimeter-trust-model.md) |
| The two-gate stack's files | [`local/two-gate/README.md`](https://github.com/kemit-ee/efti-gate-ee/blob/dev/local/two-gate/README.md) |
| Conventions for changing the gate (DSL, SQL, Kotlin, tests) | [`AGENTS.md`](https://github.com/kemit-ee/efti-gate-ee/blob/dev/AGENTS.md) |

**When you're done:**

```bash
local/two-gate/gate.sh down       # stop, keep the data
local/two-gate/gate.sh reset      # stop and delete the data
docker network rm efti-g2g        # optional; gate.sh up creates it again
```

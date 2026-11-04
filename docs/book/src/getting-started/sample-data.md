# Load the sample data

**You don't need to do anything here on a first run.** `up` already loaded the data. This chapter
explains where it comes from and how to check, reload or change it.

## How it is loaded

Each gate has its own **Liquibase run for sample data**: the Compose service `liquibase-seed`, in
the profile `seed`.

- **Whether it runs:** the gate env file turns it on with `COMPOSE_PROFILES=seed`. A gate whose env
  file leaves `COMPOSE_PROFILES` empty starts with an empty database.
- **When it runs:** after the schema migration (`liquibase`). ReSql waits for it to finish, so the
  gate never serves requests on a half-seeded database.
- **What it applies:** the gate's own test changelog, `GATE_SEED_CHANGELOG` in
  `local/gates/<gate>.env`.

| Gate | Changelog | Datasets |
|---|---|---|
| EU-EE | `DSL/Liquibase/test/db.changelog-test.yaml` → `test-consignments.sql` | 6 (`11111111-0000-4000-8000-00000000000{1..6}`) |
| EU-LV | `DSL/Liquibase/test/db.changelog-test-lv.yaml` → `test-consignments-lv.sql` | 4 (`22222222-0000-4000-8000-00000000000{1..4}`) |

These changelogs are **not** part of `db.changelog-master.yaml`, so a normal migration, in any
environment, never loads test data. Liquibase records each applied changeset, so running it again
applies nothing.

Some identifiers exist at only one gate. That is what proves a search really crossed to the other
gate. The full table is in [Sample data](../reference/sample-data.md).

| Identifier | Only at |
|---|---|
| `LV-AB123` (road), `IMO9876543` (vessel) | EU-LV |
| `TST-002` (road), `IMO9321483` (vessel) | EU-EE |
| `TST-001` | **both**, on purpose: EU-EE has two trips, EU-LV one |

## Check it

```bash
for g in ee lv; do
  docker exec efti-$g-database psql -U efti -d efti -Atc \
    "SELECT gate_id, count(DISTINCT dataset_id) FROM consignments
     WHERE dataset_id::text LIKE '11111111-%' OR dataset_id::text LIKE '22222222-%' GROUP BY gate_id"
done
```

```text
EU-EE|6
EU-LV|4
```

The changeset Liquibase recorded:

```bash
docker exec efti-lv-database psql -U efti -d efti -Atc \
  "SELECT id, filename FROM databasechangelog WHERE id LIKE 'test-consignments%'"
# test-consignments-lv-1|test/test-consignments-lv.sql
```

Or ask through the API, the way an authority would (EU-EE's X-Road provider API, a local hit):

```bash
curl -s -X POST http://127.0.0.1:27087/xroad/provide/v1/transport-means \
  -H 'Content-Type: application/json' \
  -H 'X-Road-Client: EE/GOV/70000093/ants' \
  -H "X-Road-Id: $(cat /proc/sys/kernel/random/uuid)" \
  -d '{"identifier":"TST-001","scope":"existence"}'
# {"countryCode":"","identifier":"TST-001","registered":true,"scope":"existence"}
```

## Reload or start clean

The Postman upload requests (folder 5) add new datasets every time you run them. The store is
append-only, so nothing ever gets deleted. To go back to *only* the sample data, delete the gate's
volumes and start it again (in `local/`):

```bash
docker compose --env-file gates/ee.env down -v      # deletes EU-EE's data volumes
docker compose --env-file gates/ee.env up -d --wait  # migrates and seeds again
```

To run only the seed pipeline again, for a gate whose seed run failed:

```bash
docker compose --env-file gates/ee.env run --rm liquibase-seed
```

On a database that already has the changeset this applies nothing (`Run: 0, Previously run: 1`).

## Change the data

Both SQL files are written by the repository's test-data generator,
`docs/test-cases/data/generate.py` (`CASES` for EU-EE, `CASES_LV` for EU-LV). Change the data there
and regenerate, or edit the SQL directly if you keep it in step yourself.

Liquibase refuses a changed changeset that was already applied (checksum). Either delete the gate's
volumes (`down -v`, then `up`), or add a new changeset instead of editing the old one.

**Sample data for a new gate:** write a changelog under `DSL/Liquibase/test/` (copy
`db.changelog-test-lv.yaml` and its SQL, with the new gate id in `gate_id` and new dataset ids), and
point `GATE_SEED_CHANGELOG` at it.

Next: [Create and exchange gate certificates](./certificates.md).

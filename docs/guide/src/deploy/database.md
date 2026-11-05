# Inspect the database

> **Goal:** you can connect to a running gate's database with DBeaver (or any PostgreSQL client) and
> read the data it stores.

## How Postgres is set up

Each gate runs **PostgreSQL 18** in its own container. There are up to three databases per gate:

| Database | Container | Holds | Reachable from your machine |
|---|---|---|---|
| `efti` | `<gate>-database` | the live data (consignments, messages, users, jobs) | **yes**, published on a host port |
| `efti_archive` | `<gate>-archive-database` | archived rows | no (internal only) |
| `tim` | `<gate>-tim-database` | TIM sessions and the token denylist | no (internal only) |

The schema is created by **Liquibase** on first start, and the sample data by the `seed` profile
([Deploy the gate](./install.md)). Tables are **append-only**: a change inserts a new row with the
same logical id, and reads take the latest — so you will see history, not just current state.

> The gate/platform/authority **registries are not in the database.** They are static JSON served by
> the `registry` service, so they will not appear in DBeaver.

## Connect with DBeaver

The live `efti` database is published on `127.0.0.1`:

| Setting | G1 | G2 |
|---|---|---|
| Host | `127.0.0.1` | `127.0.0.1` |
| Port | `27032` | `28032` |
| Database | `efti` | `efti` |
| Username | `efti` | `efti` |
| Password | `01234` | `01234` |

> Development values, local only. A real deployment uses managed Postgres with secrets — never these.

Steps:

1. **Database → New Database Connection → PostgreSQL.**
2. Enter the host, port, database, user and password from the table. Leave the rest at default.
3. **Test Connection** (DBeaver offers to download the PostgreSQL driver the first time — accept).
   Then **Finish**.
4. In the navigator open **efti → Schemas → public → Tables**.

## What you'll find

| Table | What it is |
|---|---|
| `consignments` | the registered identifiers + denormalised search columns (append-only) |
| `inbound_messages` | AS4 messages received from peer gates |
| `follow_up_log` | follow-up requests and their delivery status |
| `search_results`, `async_responses` | transient cross-gate search/response state |
| `audit_log` | authorisation and processing audit rows |
| `users`, `sessions` | admin users and the logout/revocation denylist |
| `jobs_execution_log` | scheduled-job runs |
| `rm_consignment_counts`, `rm_consignment_summary` | read-model snapshots |

Latest version of each consignment:

```sql
SELECT DISTINCT ON (dataset_id) dataset_id, main_transport_id, status, created_at
FROM consignments
ORDER BY dataset_id, created_at DESC;
```

## The archive and TIM databases

They are not published. To inspect them, either run `psql` inside the container:

```bash
docker exec -it efti-g1-archive-database psql -U efti -d efti_archive -c "\dt"
docker exec -it efti-g1-tim-database psql -U tim -d tim -c "\dt"
```

or add a temporary host port to that service in `local/compose.yaml` and connect as above.

-- Consolidated schema for an empty database. No development seed data.
-- Existing databases must use db.changelog-master.yaml, not this SQL snapshot.

-- Source: DSL/Liquibase/initial/000-extensions.sql
-- ============================================================================
-- 0. EXTENSIONS + ROLES
-- ============================================================================

CREATE EXTENSION IF NOT EXISTS "uuid-ossp";
CREATE EXTENSION IF NOT EXISTS "citext";
CREATE EXTENSION IF NOT EXISTS "pg_trgm";
CREATE EXTENSION IF NOT EXISTS "btree_gin";

-- Group roles without login or password (changelog/20261110-roles-without-password.sql).
CREATE ROLE app NOLOGIN;
CREATE ROLE db_archiver NOLOGIN;

GRANT USAGE ON SCHEMA public TO app;
GRANT USAGE ON SCHEMA public TO db_archiver;

ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT SELECT, INSERT ON TABLES    TO app;
ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT USAGE, SELECT  ON SEQUENCES TO app;
ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT EXECUTE        ON FUNCTIONS TO app;

ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT SELECT, DELETE ON TABLES    TO db_archiver;
ALTER DEFAULT PRIVILEGES IN SCHEMA public GRANT USAGE, SELECT  ON SEQUENCES TO db_archiver;

-- RDS create_default_users roles inherit the schema grants above (resql = efti_rw).
DO $$
BEGIN
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'efti_rw') THEN
    EXECUTE 'GRANT app TO efti_rw';
  END IF;
  IF EXISTS (SELECT 1 FROM pg_roles WHERE rolname = 'efti_ro') THEN
    EXECUTE 'GRANT db_archiver TO efti_ro';
  END IF;
END $$;

-- Source: DSL/Liquibase/initial/001-functions.sql
-- ============================================================================
-- 2. HELPER — record actor (denormalised users.row_id) on each INSERT
-- ============================================================================

CREATE OR REPLACE FUNCTION set_app_user(p_user UUID) RETURNS void
LANGUAGE plpgsql AS $$
BEGIN
  PERFORM set_config('app.user', p_user::text, false);
END;
$$;

CREATE OR REPLACE FUNCTION get_app_user() RETURNS UUID
LANGUAGE plpgsql AS $$
DECLARE v text := current_setting('app.user', true);
BEGIN
  RETURN CASE WHEN v IS NULL OR v = '' THEN NULL ELSE v::UUID END;
END;
$$;

COMMENT ON FUNCTION get_app_user() IS 'Returns the current session''s logical actor UUID (users.row_id). Used to populate `created_by` on registry INSERTs. NULL for system actions (background jobs, anonymous events).';

-- The former 3.1 gates / 3.2 platforms / 3.3 authorities tables (initial/002-gates.sql,
-- 003-platforms.sql, 004-authorities.sql) and the gate_status / authority_status enums are
-- intentionally absent from this snapshot: ADR-011 moved all three registries out of the database
-- into registry/{gates,platforms,authorities}/<id>.json, served over HTTP by the `registry`
-- service. See registry/README.md, and the 20261009-drop-registry-tables section at the end of
-- this file.

-- Source: DSL/Liquibase/initial/005-users.sql
-- ----------------------------------------------------------------------------
-- 3.4 users
-- ----------------------------------------------------------------------------

CREATE TABLE users (
  row_id            UUID         PRIMARY KEY DEFAULT uuid_generate_v4(),
  id                UUID         NOT NULL,
  tara_sub          TEXT         NOT NULL,
  name              TEXT         NOT NULL,
  secret_hash       TEXT,
  token_revoked_at  TIMESTAMPTZ,
  is_active         BOOLEAN      NOT NULL DEFAULT TRUE,
  created_by        UUID         DEFAULT get_app_user(),
  created_at        TIMESTAMPTZ  NOT NULL DEFAULT NOW()
);

COMMENT ON TABLE  users IS 'Human users of the gate (gate admins and the single break-glass local-admin row). Append-only: every credential rotation or status flip INSERTs a new row with the same id. Primary auth is TARA OIDC; the gate matches the JWT `sub` claim against tara_sub to resolve a JWT to its users row.';
COMMENT ON COLUMN users.row_id           IS 'Synthetic primary key, unique per row';
COMMENT ON COLUMN users.id               IS 'Logical user identifier (UUID). Many rows over time; latest wins.';
COMMENT ON COLUMN users.tara_sub         IS 'The `sub` value the gate matches against on every JWT validation. For TARA-issued JWTs this is the Estonian PIC. For the single break-glass local-admin row it is the reserved literal ''local-admin''.';
COMMENT ON COLUMN users.name             IS 'Display name';
COMMENT ON COLUMN users.secret_hash      IS 'bcrypt hash of the break-glass local-admin password. NULL for normal users.';
COMMENT ON COLUMN users.token_revoked_at IS 'Per-user broadcast revocation marker. NULL means no broadcast revocation has occurred.';
COMMENT ON COLUMN users.is_active        IS 'Logical-deletion flag';
COMMENT ON COLUMN users.created_by       IS 'users.row_id of the actor that wrote this row.';
COMMENT ON COLUMN users.created_at       IS 'When this row was inserted';

CREATE INDEX idx_users_id_latest    ON users (id, created_at DESC);
CREATE INDEX idx_users_tara_sub     ON users (tara_sub, created_at DESC);
CREATE INDEX idx_users_active       ON users (is_active) WHERE is_active = TRUE;

GRANT SELECT, INSERT ON users TO app;
GRANT SELECT, DELETE ON users TO db_archiver;

-- Source: DSL/Liquibase/initial/006-consignments.sql
-- ----------------------------------------------------------------------------
-- 3.5 consignments
-- ----------------------------------------------------------------------------

CREATE TYPE consignment_status AS ENUM (
  'ACTIVE',
  'INACTIVE',
  'DELETED'
);

COMMENT ON TYPE consignment_status IS 'Lifecycle status of a stored consignment record. State transitions happen by INSERTing a new consignments row with the new status; the latest row wins.';

CREATE TABLE consignments (
  row_id                        UUID                PRIMARY KEY DEFAULT uuid_generate_v4(),
  dataset_id                    UUID                NOT NULL,
  platform_id                   CITEXT              NOT NULL,
  gate_id                       CITEXT              NOT NULL,
  xml                           TEXT                NOT NULL,
  status                        consignment_status  NOT NULL DEFAULT 'ACTIVE',
  transport_mode                CHAR(1),
  acceptance_date               TIMESTAMPTZ,
  acceptance_country            CHAR(2),
  delivery_date                 TIMESTAMPTZ,
  delivery_country              CHAR(2),
  dangerous_goods               VARCHAR(2),
  main_transport_id             TEXT,
  main_transport_type           TEXT,
  transport_reg_country         CHAR(2),
  loading_date                  TIMESTAMPTZ,
  loading_country               CHAR(2),
  unloading_date                TIMESTAMPTZ,
  unloading_country             CHAR(2),
  used_equipment_ids            TEXT[],
  used_equipment_categories     TEXT[],
  used_equipment_countries      TEXT[],
  used_equipment_seq            INTEGER[],
  carried_equipment_ids         TEXT[],
  carried_equipment_categories  TEXT[],
  carried_equipment_seq         INTEGER[],
  created_at                    TIMESTAMPTZ         NOT NULL DEFAULT NOW(),

  CONSTRAINT consignments_acceptance_country_fmt    CHECK (acceptance_country    IS NULL OR acceptance_country    ~ '^[A-Z]{2}$'),
  CONSTRAINT consignments_delivery_country_fmt      CHECK (delivery_country      IS NULL OR delivery_country      ~ '^[A-Z]{2}$'),
  CONSTRAINT consignments_transport_reg_country_fmt CHECK (transport_reg_country IS NULL OR transport_reg_country ~ '^[A-Z]{2}$'),
  CONSTRAINT consignments_loading_country_fmt       CHECK (loading_country       IS NULL OR loading_country       ~ '^[A-Z]{2}$'),
  CONSTRAINT consignments_unloading_country_fmt     CHECK (unloading_country     IS NULL OR unloading_country     ~ '^[A-Z]{2}$')
);

COMMENT ON TABLE  consignments IS 'Stored consignment identifier metadata. Append-only: re-uploads and status flips all INSERT new rows with the same dataset_id.';
COMMENT ON COLUMN consignments.row_id                        IS 'Synthetic primary key, unique per row';
COMMENT ON COLUMN consignments.dataset_id                    IS 'Logical dataset UUID assigned by the platform; many rows over time. Latest by created_at is current.';
COMMENT ON COLUMN consignments.platform_id                   IS 'Logical platform.id at row-write time. Denormalised.';
COMMENT ON COLUMN consignments.gate_id                       IS 'Logical gate.id at row-write time. Denormalised.';
COMMENT ON COLUMN consignments.xml                           IS 'Identifier XML payload as received from the platform';
COMMENT ON COLUMN consignments.status                        IS 'Lifecycle status snapshot at row-write time';
COMMENT ON COLUMN consignments.transport_mode                IS 'Transport mode extracted from XML';
COMMENT ON COLUMN consignments.acceptance_date               IS 'Carrier acceptance date from XML';
COMMENT ON COLUMN consignments.acceptance_country            IS 'Carrier acceptance country (ISO 3166-1 alpha-2)';
COMMENT ON COLUMN consignments.delivery_date                 IS 'Delivery date from XML';
COMMENT ON COLUMN consignments.delivery_country              IS 'Delivery country (ISO 3166-1 alpha-2)';
COMMENT ON COLUMN consignments.dangerous_goods               IS 'Dangerous goods indication code from XML';
COMMENT ON COLUMN consignments.main_transport_id             IS 'Main carriage transport means ID from XML';
COMMENT ON COLUMN consignments.main_transport_type           IS 'Main carriage transport means type code from XML';
COMMENT ON COLUMN consignments.transport_reg_country         IS 'Transport means registration country (ISO 3166-1 alpha-2)';
COMMENT ON COLUMN consignments.loading_date                  IS 'Main carriage loading date from XML';
COMMENT ON COLUMN consignments.loading_country               IS 'Main carriage loading country (ISO 3166-1 alpha-2)';
COMMENT ON COLUMN consignments.unloading_date                IS 'Main carriage unloading date from XML';
COMMENT ON COLUMN consignments.unloading_country             IS 'Main carriage unloading country (ISO 3166-1 alpha-2)';
COMMENT ON COLUMN consignments.used_equipment_ids            IS 'Used transport equipment IDs from XML';
COMMENT ON COLUMN consignments.used_equipment_categories     IS 'Used transport equipment category codes from XML';
COMMENT ON COLUMN consignments.used_equipment_countries      IS 'Used transport equipment registration countries from XML';
COMMENT ON COLUMN consignments.used_equipment_seq            IS 'Used transport equipment sequence numbers from XML';
COMMENT ON COLUMN consignments.carried_equipment_ids         IS 'Carried transport equipment IDs from XML';
COMMENT ON COLUMN consignments.carried_equipment_categories  IS 'Carried transport equipment category codes from XML';
COMMENT ON COLUMN consignments.carried_equipment_seq         IS 'Carried transport equipment sequence numbers from XML';
COMMENT ON COLUMN consignments.created_at                    IS 'When this row was inserted';

CREATE INDEX idx_consignments_dataset_latest      ON consignments (dataset_id, platform_id, created_at DESC);
CREATE INDEX idx_consignments_platform            ON consignments (platform_id);
CREATE INDEX idx_consignments_status_active       ON consignments (status) WHERE status = 'ACTIVE';
CREATE INDEX idx_consignments_transport_mode      ON consignments (transport_mode);
CREATE INDEX idx_consignments_acceptance_date     ON consignments (acceptance_date);
CREATE INDEX idx_consignments_acceptance_country  ON consignments (acceptance_country);
CREATE INDEX idx_consignments_delivery_date       ON consignments (delivery_date);
CREATE INDEX idx_consignments_delivery_country    ON consignments (delivery_country);
CREATE INDEX idx_consignments_dangerous_goods     ON consignments (dangerous_goods);
CREATE INDEX idx_consignments_main_transport_id   ON consignments (main_transport_id);
CREATE INDEX idx_consignments_main_transport_type ON consignments (main_transport_type);
CREATE INDEX idx_consignments_transport_reg_country ON consignments (transport_reg_country);
CREATE INDEX idx_consignments_loading_date        ON consignments (loading_date);
CREATE INDEX idx_consignments_loading_country     ON consignments (loading_country);
CREATE INDEX idx_consignments_unloading_date      ON consignments (unloading_date);
CREATE INDEX idx_consignments_unloading_country   ON consignments (unloading_country);
CREATE INDEX idx_consignments_used_equip_ids      ON consignments USING gin (used_equipment_ids);
CREATE INDEX idx_consignments_used_equip_cat      ON consignments USING gin (used_equipment_categories);
CREATE INDEX idx_consignments_used_equip_ctry     ON consignments USING gin (used_equipment_countries);
CREATE INDEX idx_consignments_used_equip_seq      ON consignments USING gin (used_equipment_seq);
CREATE INDEX idx_consignments_carried_equip_ids   ON consignments USING gin (carried_equipment_ids);
CREATE INDEX idx_consignments_carried_equip_cat   ON consignments USING gin (carried_equipment_categories);
CREATE INDEX idx_consignments_carried_equip_seq   ON consignments USING gin (carried_equipment_seq);

GRANT SELECT, INSERT ON consignments TO app;
GRANT SELECT, DELETE ON consignments TO db_archiver;

-- Source: DSL/Liquibase/initial/007-request-id-cache.sql
-- ----------------------------------------------------------------------------
-- 4.1 request_id_cache
-- ----------------------------------------------------------------------------

CREATE TABLE request_id_cache (
  request_id  VARCHAR(100) PRIMARY KEY,
  seen_at     TIMESTAMPTZ  NOT NULL DEFAULT NOW(),
  expires_at  TIMESTAMPTZ  NOT NULL DEFAULT NOW() + INTERVAL '10 minutes'
);

COMMENT ON TABLE  request_id_cache IS 'Short-lived cache of seen X-Request-ID values for duplicate-request detection. Cron-archived by CronManager when expires_at < NOW().';
COMMENT ON COLUMN request_id_cache.request_id IS 'X-Request-ID value (UUID string). Primary key.';
COMMENT ON COLUMN request_id_cache.seen_at    IS 'When the request was first seen';
COMMENT ON COLUMN request_id_cache.expires_at IS 'After this timestamp the row is eligible for archival (default seen_at + 10 min)';

CREATE INDEX idx_request_id_cache_expires ON request_id_cache (expires_at);

GRANT SELECT, INSERT ON request_id_cache TO app;
GRANT SELECT, DELETE ON request_id_cache TO db_archiver;

-- Source: DSL/Liquibase/initial/008-sessions.sql
-- ----------------------------------------------------------------------------
-- 4.2 sessions — JWT denylist
-- ----------------------------------------------------------------------------

CREATE TABLE sessions (
  row_id      UUID         PRIMARY KEY DEFAULT uuid_generate_v4(),
  user_id     UUID         NOT NULL,
  jti         VARCHAR(255) NOT NULL,
  expires_at  TIMESTAMPTZ  NOT NULL,
  revoked_at  TIMESTAMPTZ  NOT NULL DEFAULT NOW(),
  reason      VARCHAR(64),
  created_at  TIMESTAMPTZ  NOT NULL DEFAULT NOW()
);

COMMENT ON TABLE  sessions IS 'JWT denylist. INSERT-only. Holds (jti, revoked_at) entries for tokens explicitly revoked before TARA-side exp.';
COMMENT ON COLUMN sessions.row_id      IS 'Synthetic primary key';
COMMENT ON COLUMN sessions.user_id     IS 'Logical users.id of the JWT subject at revocation time.';
COMMENT ON COLUMN sessions.jti         IS 'JWT ID claim (RFC 7519 §4.1.7). Not unique: duplicates from multiple revoke calls on the same token are tolerated.';
COMMENT ON COLUMN sessions.expires_at  IS 'Copied from the JWT exp claim. Once exp < NOW() the row becomes an archival candidate.';
COMMENT ON COLUMN sessions.revoked_at  IS 'When the revocation event was recorded.';
COMMENT ON COLUMN sessions.reason      IS 'Revocation reason: ''logout'', ''admin_revoke'', ''incident'', …';
COMMENT ON COLUMN sessions.created_at  IS 'When this row was inserted';

CREATE INDEX idx_sessions_jti        ON sessions (jti);
CREATE INDEX idx_sessions_user_id    ON sessions (user_id);
CREATE INDEX idx_sessions_expires_at ON sessions (expires_at);

GRANT SELECT, INSERT ON sessions TO app;
GRANT SELECT, DELETE ON sessions TO db_archiver;

-- Source: DSL/Liquibase/initial/009-jobs-execution-log.sql
-- ----------------------------------------------------------------------------
-- 4.3 jobs_execution_log
-- ----------------------------------------------------------------------------

CREATE TYPE job_status AS ENUM (
  'COMPLETED',
  'FAILED'
);

COMMENT ON TYPE job_status IS 'Final outcome of a scheduled job execution. jobs_execution_log is INSERT-only at job completion — there is no "running" record.';

CREATE TABLE jobs_execution_log (
  row_id       UUID         PRIMARY KEY DEFAULT uuid_generate_v4(),
  job_name     VARCHAR(100) NOT NULL,
  started_at   TIMESTAMPTZ  NOT NULL,
  finished_at  TIMESTAMPTZ  NOT NULL,
  status       job_status   NOT NULL,
  details      JSONB,
  created_at   TIMESTAMPTZ  NOT NULL DEFAULT NOW()
);

COMMENT ON TABLE  jobs_execution_log IS 'Final report of each scheduled job execution. INSERT-only at completion (or failure). No running-state row.';
COMMENT ON COLUMN jobs_execution_log.row_id      IS 'Synthetic primary key';
COMMENT ON COLUMN jobs_execution_log.job_name    IS 'Logical job name (e.g. "ping-job", "expiry-job")';
COMMENT ON COLUMN jobs_execution_log.started_at  IS 'When the job execution actually began';
COMMENT ON COLUMN jobs_execution_log.finished_at IS 'When the job execution completed or failed';
COMMENT ON COLUMN jobs_execution_log.status      IS 'completed or failed';
COMMENT ON COLUMN jobs_execution_log.details     IS 'JSON details about the run (e.g. {"expired_count":14,"errors":[]})';
COMMENT ON COLUMN jobs_execution_log.created_at  IS 'When this row was inserted';

CREATE INDEX idx_jobs_log_job_name   ON jobs_execution_log (job_name, started_at DESC);
CREATE INDEX idx_jobs_log_started_at ON jobs_execution_log (started_at DESC);

GRANT SELECT, INSERT ON jobs_execution_log TO app;
GRANT SELECT, DELETE ON jobs_execution_log TO db_archiver;

-- Source: DSL/Liquibase/initial/010-follow-up-log.sql
-- ----------------------------------------------------------------------------
-- 4.4 follow_up_log
-- ----------------------------------------------------------------------------

CREATE TYPE follow_up_status AS ENUM (
  'DELIVERED',
  'FAILED'
);

COMMENT ON TYPE follow_up_status IS 'Outcome of a follow-up message forwarding attempt';

CREATE TABLE follow_up_log (
  row_id                  UUID             PRIMARY KEY DEFAULT uuid_generate_v4(),
  follow_up_id            UUID             NOT NULL,
  requesting_gate_id      CITEXT           NOT NULL,
  requesting_user_id      UUID,
  dataset_request_id      UUID             NOT NULL,
  destination_gate_id     CITEXT           NOT NULL,
  destination_platform_id CITEXT           NOT NULL,
  payload                 TEXT             NOT NULL,
  status                  follow_up_status NOT NULL,
  failure_reason          TEXT,
  received_at             TIMESTAMPTZ      NOT NULL DEFAULT NOW(),
  created_at              TIMESTAMPTZ      NOT NULL DEFAULT NOW()
);

COMMENT ON TABLE  follow_up_log IS 'Log of follow-up messages received by the AAP and forwarded to the destination platform/gate. Mandatory fields per Art 6(2)(c) Reg 2024/1942. INSERT-only.';
COMMENT ON COLUMN follow_up_log.row_id                  IS 'Synthetic primary key';
COMMENT ON COLUMN follow_up_log.follow_up_id            IS 'Unique identifier of the follow-up message (UUIDv4). Mandatory per Art 6(2)(c).';
COMMENT ON COLUMN follow_up_log.requesting_gate_id      IS 'Gate that originated the follow-up (AAP). Mandatory per Art 6(2)(c).';
COMMENT ON COLUMN follow_up_log.requesting_user_id      IS 'Logical users.id of the authority user (NULL for G2G follow-ups).';
COMMENT ON COLUMN follow_up_log.dataset_request_id      IS 'Dataset request being followed up on';
COMMENT ON COLUMN follow_up_log.destination_gate_id     IS 'Gate that owns the target platform';
COMMENT ON COLUMN follow_up_log.destination_platform_id IS 'Platform the follow-up was delivered to';
COMMENT ON COLUMN follow_up_log.payload                 IS 'Follow-up message body, forwarded unchanged';
COMMENT ON COLUMN follow_up_log.status                  IS 'delivered or failed';
COMMENT ON COLUMN follow_up_log.failure_reason          IS 'Error description when status=failed';
COMMENT ON COLUMN follow_up_log.received_at             IS 'Mandatory per Art 6(2)(c): when the follow-up was received by the AAP';
COMMENT ON COLUMN follow_up_log.created_at              IS 'When this row was inserted';

CREATE INDEX idx_follow_up_log_received   ON follow_up_log (received_at DESC);
CREATE INDEX idx_follow_up_log_dataset    ON follow_up_log (dataset_request_id);
CREATE INDEX idx_follow_up_log_requesting ON follow_up_log (requesting_gate_id, received_at DESC);

GRANT SELECT, INSERT ON follow_up_log TO app;
GRANT SELECT, DELETE ON follow_up_log TO db_archiver;

-- Source: DSL/Liquibase/initial/011-audit-log.sql
-- ----------------------------------------------------------------------------
-- 4.5 audit_log
-- ----------------------------------------------------------------------------

CREATE TABLE audit_log (
  row_id      UUID         PRIMARY KEY DEFAULT uuid_generate_v4(),
  user_id     UUID,
  action      VARCHAR(64)  NOT NULL,
  resource    VARCHAR(64)  NOT NULL,
  resource_id VARCHAR(200),
  ip_address  INET,
  details     JSONB,
  recorded_at TIMESTAMPTZ  NOT NULL DEFAULT NOW(),
  created_at  TIMESTAMPTZ  NOT NULL DEFAULT NOW()
);

COMMENT ON TABLE  audit_log IS 'High-level user-action audit trail (login, search, dataset request, follow-up sent, registry mutation, etc.). INSERT-only.';
COMMENT ON COLUMN audit_log.row_id      IS 'Synthetic primary key';
COMMENT ON COLUMN audit_log.user_id     IS 'Logical users.id of the actor. NULL for system actions or pre-authentication events.';
COMMENT ON COLUMN audit_log.action      IS 'Action verb (login, login_failed, search_identifiers, request_dataset, …)';
COMMENT ON COLUMN audit_log.resource    IS 'Resource type touched (dataset, identifier, platform, gate, user, …)';
COMMENT ON COLUMN audit_log.resource_id IS 'Identifier of the resource; NULL for collection-level actions';
COMMENT ON COLUMN audit_log.ip_address  IS 'Source IP address (INET supports v4 and v6)';
COMMENT ON COLUMN audit_log.details     IS 'Structured context (search filters, query parameters, error reason, …)';
COMMENT ON COLUMN audit_log.recorded_at IS 'When the action happened';
COMMENT ON COLUMN audit_log.created_at  IS 'When this row was inserted';

CREATE INDEX idx_audit_log_user_recorded ON audit_log (user_id, recorded_at DESC);
CREATE INDEX idx_audit_log_action        ON audit_log (action, recorded_at DESC);
CREATE INDEX idx_audit_log_resource      ON audit_log (resource, resource_id);
CREATE INDEX idx_audit_log_recorded      ON audit_log (recorded_at DESC);

GRANT SELECT, INSERT ON audit_log TO app;
GRANT SELECT ON audit_log TO db_archiver;

-- The 20260902-drop-platform-cert-fields.sql and 20260902-platform-api-key.sql changesets only
-- ever ALTERed the `platforms` table, which ADR-011 dropped (see the 20261009 section at the end
-- of this file). The pgcrypto extension they installed outlives them: nothing in this repo calls
-- digest()/gen_random_bytes() any more, but the extension is not dropped either.
CREATE EXTENSION IF NOT EXISTS pgcrypto;
GRANT EXECUTE ON FUNCTION digest(text, text) TO app;
GRANT EXECUTE ON FUNCTION gen_random_bytes(integer) TO app;

-- Source: 20260903-drop-follow-up-log-requesting-user-id.sql
--liquibase formatted sql

--changeset efit-gate:drop-follow-up-log-requesting-user-id
ALTER TABLE follow_up_log DROP COLUMN requesting_user_id;

-- Source: 20260903-users-replace-roles-with-flags.sql
--liquibase formatted sql

-- Replace the RBAC `roles TEXT[]` column with a single boolean flag. The gate only ever had two
-- roles (ADMIN, AUTHORITY); `is_admin` used to be computed in every user-facing ReSql SELECT as
-- `'ADMIN' = ANY(roles)`. `is_authority` was dropped entirely — a competent authority is an
-- organisation authenticated over X-Road (authorities.registry_code), never a users row.
--
-- No backfill: `roles` and its dev seed (20260825 / 20260826) were dev-only and never reached a
-- persistent environment. Recreate local volumes if needed (`docker compose down -v`).

--changeset efti:users-add-admin-flag
ALTER TABLE users ADD COLUMN IF NOT EXISTS is_admin BOOLEAN NOT NULL DEFAULT FALSE;
--rollback ALTER TABLE users DROP COLUMN IF EXISTS is_admin;

--changeset efti:users-drop-roles
ALTER TABLE users DROP COLUMN IF EXISTS roles;
--rollback ALTER TABLE users ADD COLUMN IF NOT EXISTS roles TEXT[] NOT NULL DEFAULT '{}';

-- Source: 20260904-users-drop-admin-flag.sql
--liquibase formatted sql

-- Drop the `is_admin` flag from `users`. The system UI has exactly one user who is already admin,
-- so role-related flags are unnecessary. Authorisation for competent authorities is handled via
-- `authorities.registry_code` over X-Road, not via user rows.

--changeset efti:users-drop-admin-flag
ALTER TABLE users DROP COLUMN IF EXISTS is_admin;
--rollback ALTER TABLE users ADD COLUMN IF NOT EXISTS is_admin BOOLEAN NOT NULL DEFAULT FALSE;

-- Source: 20260914-latest-row-order.sql
--liquibase formatted sql

--changeset efti:latest-row-order splitStatements:false
ALTER TABLE users ADD COLUMN revision BIGINT GENERATED ALWAYS AS IDENTITY;
ALTER TABLE consignments ADD COLUMN revision BIGINT GENERATED ALWAYS AS IDENTITY;

DROP INDEX idx_users_id_latest;
DROP INDEX idx_consignments_dataset_latest;
CREATE INDEX idx_users_id_latest ON users (id, created_at DESC, revision DESC);
CREATE INDEX idx_consignments_dataset_latest ON consignments (dataset_id, platform_id, created_at DESC, revision DESC);
GRANT USAGE, SELECT ON SEQUENCE users_revision_seq, consignments_revision_seq TO app;

-- The trigger body as 20261009 leaves it: `users` is the only table it serves. See the
-- 20261009-drop-registry-tables section at the end of this file.
CREATE FUNCTION protect_registry_append() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE
  previous JSONB;
  id_type TEXT;
BEGIN
  PERFORM pg_advisory_xact_lock(hashtextextended(TG_TABLE_SCHEMA || '.' || TG_TABLE_NAME || ':' || lower(NEW.id::text), 0));
  id_type := 'uuid';
  EXECUTE format('SELECT to_jsonb(t) FROM %I.%I t WHERE id = $1::%s ORDER BY created_at DESC, revision DESC LIMIT 1', TG_TABLE_SCHEMA, TG_TABLE_NAME, id_type)
    INTO previous USING NEW.id::text;
  NEW.revision := nextval(pg_get_serial_sequence(format('%I.%I', TG_TABLE_SCHEMA, TG_TABLE_NAME), 'revision'));
  IF previous IS NOT NULL THEN
    NEW.is_active := NEW.is_active AND (previous->>'is_active')::boolean;
    NEW.token_revoked_at := GREATEST(NEW.token_revoked_at, (previous->>'token_revoked_at')::timestamptz);
  END IF;
  RETURN NEW;
END $$;

CREATE TRIGGER protect_users_append BEFORE INSERT ON users FOR EACH ROW EXECUTE FUNCTION protect_registry_append();

-- Source: 20260925-consignments-created-index.sql
CREATE INDEX idx_consignments_created_latest ON consignments (created_at DESC, revision DESC);

-- Source: 20261005-read-model-generations.sql
CREATE SEQUENCE read_model_generation_seq;

CREATE TABLE read_model_pointer (
  revision     BIGINT      GENERATED ALWAYS AS IDENTITY PRIMARY KEY,
  model        TEXT        NOT NULL,
  generation   BIGINT      NOT NULL,
  published_at TIMESTAMPTZ NOT NULL DEFAULT now()
);

COMMENT ON TABLE read_model_pointer IS 'ADR-012: the current generation of each read model is the row with the highest revision for that model. INSERT-only; a snapshot is published by inserting a row in the same statement that wrote it.';

CREATE INDEX idx_read_model_pointer_model ON read_model_pointer (model, revision DESC);

CREATE TABLE rm_consignment_counts (
  generation        BIGINT             NOT NULL,
  gate_id           CITEXT             NOT NULL,
  platform_id       CITEXT             NOT NULL,
  status            consignment_status NOT NULL,
  consignment_count BIGINT             NOT NULL,
  created_at        TIMESTAMPTZ        NOT NULL DEFAULT now(),
  PRIMARY KEY (generation, gate_id, platform_id, status)
);

COMMENT ON TABLE rm_consignment_counts IS 'ADR-012 read model: number of current (latest-row) consignments per gate, platform and status, one full snapshot per generation. Derivative of consignments; rebuilt by POST /ops/v1/refresh-read-models.';

GRANT USAGE, SELECT ON SEQUENCE read_model_generation_seq TO app;
GRANT USAGE, SELECT ON SEQUENCE read_model_pointer_revision_seq TO app;
GRANT SELECT, INSERT ON read_model_pointer TO app;
GRANT SELECT, DELETE ON read_model_pointer TO db_archiver;
GRANT SELECT, INSERT ON rm_consignment_counts TO app;
GRANT SELECT, DELETE ON rm_consignment_counts TO db_archiver;

-- Source: 20261007-read-model-consignment-summary.sql
CREATE TABLE rm_consignment_summary (
  generation        BIGINT NOT NULL,
  subset            TEXT   NOT NULL,
  dimension         TEXT   NOT NULL,
  dim_value         TEXT   NOT NULL,
  day               DATE   NOT NULL,
  consignment_count BIGINT NOT NULL,
  PRIMARY KEY (generation, subset, dimension, dim_value, day)
);

COMMENT ON TABLE rm_consignment_summary IS 'ADR-012 read model: current ACTIVE consignments counted per registration day, per dimension value. subset names the eFTI subset (EU02..EU04) that entitles an authority to the dimension; the empty subset is the ungated total. Derivative of consignments; the caller''s entitlement is always read from authorities.';

GRANT SELECT, INSERT ON rm_consignment_summary TO app;
GRANT SELECT, DELETE ON rm_consignment_summary TO db_archiver;

-- Source: DSL/Liquibase/changelog/20261005-async-responses.sql
CREATE TABLE async_responses (
  row_id       UUID         PRIMARY KEY DEFAULT uuid_generate_v4(),
  request_key  TEXT         NOT NULL,
  body         TEXT         NOT NULL,
  claimed      BOOLEAN      NOT NULL DEFAULT FALSE,
  created_at   TIMESTAMPTZ  NOT NULL DEFAULT NOW()
);

COMMENT ON TABLE  async_responses IS 'Cross-node hand-off of incoming eDelivery AS4 responses. The node that receives a reply with no local waiter inserts it; the node holding the open request claims it atomically by request_key. Rows are short-lived and purged by ops/v1/purge-async-responses.';
COMMENT ON COLUMN async_responses.request_key IS 'RequestKey.toString() of the original outgoing request (receiverId:requestId:senderId)';
COMMENT ON COLUMN async_responses.body        IS 'Raw response payload (XML)';
COMMENT ON COLUMN async_responses.claimed     IS 'FALSE = stored response. TRUE = claim row inserted by the waiting node; the partial unique index makes the claim atomic (exactly one claimer per request_key).';

CREATE INDEX idx_async_responses_key     ON async_responses (request_key, created_at DESC);
CREATE UNIQUE INDEX idx_async_responses_claim ON async_responses (request_key) WHERE claimed;
CREATE INDEX idx_async_responses_created ON async_responses (created_at);

GRANT SELECT, INSERT ON async_responses TO app;
GRANT SELECT, DELETE ON async_responses TO db_archiver;

-- Source: DSL/Liquibase/changelog/20261007-search-results.sql
CREATE TABLE search_results (
  row_id     UUID        PRIMARY KEY DEFAULT uuid_generate_v4(),
  search_id  TEXT        NOT NULL,
  status     TEXT        NOT NULL,
  body       JSONB,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW()
);

COMMENT ON TABLE  search_results IS 'Ruuter-owned in-flight state for cross-gate identifier search (K4). The first authority/search call inserts a pending row; a detached Ruuter task writes the aggregated ConsignmentRow[] as a complete row once every peer gate has answered. Polls read the latest row per search_id. Ephemeral; purged by ops/v1/purge-search-results.';
COMMENT ON COLUMN search_results.search_id IS 'Caller-supplied search key (X-Request-Id / X-Road-Id).';
COMMENT ON COLUMN search_results.status    IS 'pending = broadcast registered, no result yet; complete = body holds the aggregated ConsignmentRow[] JSON.';
COMMENT ON COLUMN search_results.body      IS 'Aggregated ConsignmentRow[] JSON when status = complete, NULL while pending.';

CREATE INDEX idx_search_results_id      ON search_results (search_id, created_at DESC, row_id DESC);
CREATE INDEX idx_search_results_created ON search_results (created_at);

GRANT SELECT, INSERT ON search_results TO app;
GRANT SELECT, DELETE ON search_results TO db_archiver;

-- Source: DSL/Liquibase/changelog/20261008-registry-sync.sql
-- ADR-011: this changeset relaxed protect_registry_append()'s DELETED-reactivation guard to cover
-- `users` only, because gates/platforms/authorities were re-applied declaratively from registry/**
-- on every startup. What survives of it here is the users branch: 20261009 dropped those tables and
-- with them the platforms api_key carry-forward branch this changeset still carried. The current
-- function definition is in the 20260914-latest-row-order section above.

-- Source: DSL/Liquibase/changelog/20261009-drop-registry-tables.sql
-- ADR-011: the gates, platforms and authorities tables, the gate_status / authority_status enums
-- and the rm_gates / rm_platforms / rm_authorities read models that mirrored them are
-- intentionally absent from this snapshot — the three registries are served from
-- registry/{gates,platforms,authorities}/<id>.json instead (see registry/README.md). This section
-- exists so the gap above is legible: the tables were created by install and then dropped by this
-- changeset. protect_registry_append() is users-only (definition above), while read_model_pointer,
-- read_model_generation_seq and the pgcrypto extension are kept.

-- Source: DSL/Liquibase/changelog/20261015-consignments-road-expiry-index.sql
CREATE INDEX idx_consignments_road_expiry ON consignments (acceptance_date) WHERE transport_mode = '3' AND status = 'ACTIVE';

-- Source: DSL/Liquibase/changelog/20261023-inbound-messages.sql
CREATE TABLE inbound_messages (
  row_id          UUID         PRIMARY KEY DEFAULT uuid_generate_v4(),
  sender_id       TEXT         NOT NULL,
  message_id      TEXT         NOT NULL,
  payload_sha256  TEXT         NOT NULL,
  receipt_b64     TEXT         NOT NULL,
  created_at      TIMESTAMPTZ  NOT NULL DEFAULT NOW()
);

COMMENT ON TABLE  inbound_messages IS 'Duplicate elimination for inbound AS4 messages in turvis mode (#336). One row per accepted (verified sender, MessageId); a repeat of the same pair is answered with the stored receipt and not dispatched again. Shared by all edelivery nodes; purged by ops/v1/purge-inbound-messages.';
COMMENT ON COLUMN inbound_messages.sender_id      IS 'Upper-cased signer.verified_identity from Turvis verify (never the unsigned envelope From), so one peer cannot suppress another peer''s message ids';
COMMENT ON COLUMN inbound_messages.message_id     IS 'ebMS MessageId from Turvis verify ebms_routing';
COMMENT ON COLUMN inbound_messages.payload_sha256 IS 'SHA-256 (hex) of the decrypted payload; a repeat with the same id but another hash is counted as a content mismatch and not dispatched';
COMMENT ON COLUMN inbound_messages.receipt_b64    IS 'Base64 of the signed receipt exactly as it was sent, repeated byte for byte to the peer on a duplicate';

CREATE UNIQUE INDEX idx_inbound_messages_key     ON inbound_messages (sender_id, message_id);
CREATE INDEX        idx_inbound_messages_created ON inbound_messages (created_at);

GRANT SELECT, INSERT ON inbound_messages TO app;
GRANT SELECT, DELETE ON inbound_messages TO db_archiver;

-- Source: DSL/Liquibase/changelog/20261026-follow-up-log-query-id.sql
ALTER TYPE follow_up_status ADD VALUE IF NOT EXISTS 'PENDING';

ALTER TABLE follow_up_log ADD COLUMN query_id UUID;
ALTER TABLE follow_up_log ADD COLUMN content_hash TEXT;
ALTER TABLE follow_up_log ADD COLUMN revision BIGINT GENERATED ALWAYS AS IDENTITY;

COMMENT ON COLUMN follow_up_log.query_id IS 'FTI025 query id (the x-request-id the follow-up arrived with), NULL when the caller gave none or not a UUID. Together with the destination platform, the dataset request and content_hash it identifies one follow-up for duplicate elimination (#354).';
COMMENT ON COLUMN follow_up_log.content_hash IS 'SHA-256 (hex) computed by insert_follow_up_log over the JSON of message, referenceIds and files; a repeat with the same query id but other content is a different follow-up';
COMMENT ON COLUMN follow_up_log.revision IS 'Order of the rows of one follow-up, assigned under the advisory lock of follow_up_log_once() (increasing, not gap-free)';

CREATE INDEX idx_follow_up_log_query ON follow_up_log (query_id, destination_platform_id, dataset_request_id, revision DESC) WHERE query_id IS NOT NULL;
GRANT USAGE, SELECT ON SEQUENCE follow_up_log_revision_seq TO app;

CREATE FUNCTION follow_up_log_once() RETURNS trigger LANGUAGE plpgsql AS $$
DECLARE
  previous_status follow_up_status;
  previous_at TIMESTAMPTZ;
BEGIN
  IF NEW.query_id IS NOT NULL THEN
    PERFORM pg_advisory_xact_lock(hashtextextended('follow_up_log:' || NEW.query_id::text, 0));
    IF NEW.status = 'PENDING' THEN
      SELECT status, created_at INTO previous_status, previous_at FROM follow_up_log
       WHERE query_id = NEW.query_id
         AND destination_platform_id = NEW.destination_platform_id
         AND dataset_request_id = NEW.dataset_request_id
         AND content_hash IS NOT DISTINCT FROM NEW.content_hash
       ORDER BY revision DESC LIMIT 1;
      IF previous_status = 'DELIVERED'
         OR (previous_status = 'PENDING' AND previous_at > now() - interval '120 seconds') THEN
        RETURN NULL;
      END IF;
    END IF;
  END IF;
  NEW.revision := nextval(pg_get_serial_sequence('follow_up_log', 'revision'));
  RETURN NEW;
END $$;

CREATE TRIGGER follow_up_log_once BEFORE INSERT ON follow_up_log FOR EACH ROW EXECUTE FUNCTION follow_up_log_once();

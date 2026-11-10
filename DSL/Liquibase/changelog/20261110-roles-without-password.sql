--liquibase formatted sql

--changeset efti:roles-without-password
-- app and db_archiver are group roles: services log in as their own users (efti, the RDS efti_rw/efti_ro)
-- and get the privileges by membership or SET ROLE. 000-extensions created them as LOGIN users with
-- passwords written in the changeset, so every database had two known credentials. No login, no password.
ALTER ROLE app NOLOGIN PASSWORD NULL;
ALTER ROLE db_archiver NOLOGIN PASSWORD NULL;
--rollback SELECT 1;

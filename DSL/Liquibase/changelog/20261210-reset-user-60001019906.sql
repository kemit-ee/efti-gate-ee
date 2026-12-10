--liquibase formatted sql

--changeset efti:20261210-reset-user-60001019906 context:!dev
INSERT INTO users (id, tara_sub, name, is_active)
SELECT id, tara_sub, name, FALSE
FROM (
  SELECT DISTINCT ON (id) id, tara_sub, name
  FROM users
  WHERE id IN (SELECT id FROM users WHERE tara_sub = '60001019906')
  ORDER BY id, created_at DESC, revision DESC
) latest
WHERE tara_sub = '60001019906';

INSERT INTO users (id, tara_sub, name)
VALUES ('5e0c3a7b-91d4-4f6a-8b2e-c7d1a9f40e63', '60001019906', 'Efti-test Administraator');

--rollback INSERT INTO users (id, tara_sub, name, is_active) VALUES ('5e0c3a7b-91d4-4f6a-8b2e-c7d1a9f40e63', '60001019906', 'Efti-test Administraator', FALSE);

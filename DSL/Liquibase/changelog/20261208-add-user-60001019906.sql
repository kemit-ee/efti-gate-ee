--liquibase formatted sql

--changeset efti:20261208-add-user-60001019906
INSERT INTO users (id, tara_sub, name)
SELECT 'a7c1f0d2-3b64-4e1a-9d58-6f2e8b4c1a90', '60001019906', 'Efti-test Administraator'
WHERE NOT EXISTS (SELECT 1 FROM users WHERE tara_sub = '60001019906');

--rollback INSERT INTO users (id, tara_sub, name, is_active) SELECT id, tara_sub, name, FALSE FROM users WHERE tara_sub = '60001019906';

--liquibase formatted sql

--changeset efti:20261208-remove-user-60001019906
INSERT INTO users (id, tara_sub, name, is_active)
SELECT id, tara_sub, name, FALSE
FROM users
WHERE id = 'a7c1f0d2-3b64-4e1a-9d58-6f2e8b4c1a90'
ORDER BY created_at DESC, revision DESC
LIMIT 1;

--rollback INSERT INTO users (id, tara_sub, name, is_active) SELECT id, tara_sub, name, TRUE FROM users WHERE id = 'a7c1f0d2-3b64-4e1a-9d58-6f2e8b4c1a90' ORDER BY created_at DESC, revision DESC LIMIT 1;

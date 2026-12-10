/*
description: insert audit log entry (best-effort, post-commit - see docs/specs/logging-spec.md §5.2)
params:
  action: { type: string, required: true }
  details: { type: string }
  ipAddress: { type: string }   # X-Forwarded-For may be a comma-separated proxy chain; the first (client) address is stored, an unparsable value becomes NULL
  resource: { type: string, required: true }
  resourceId: { type: string }
  userId: { type: string }
*/
INSERT INTO audit_log (
  user_id,
  action,
  resource,
  resource_id,
  ip_address,
  details
) VALUES (
  :userId::uuid,
  :action,
  :resource,
  :resourceId,
  CASE
    WHEN trim(split_part(:ipAddress::text, ',', 1)) ~ '^([0-9]{1,3}\.){3}[0-9]{1,3}$'
      OR trim(split_part(:ipAddress::text, ',', 1)) ~ '^[0-9a-fA-F:]*:[0-9a-fA-F:.]*$'
    THEN trim(split_part(:ipAddress::text, ',', 1))::inet
  END,
  :details::jsonb
)
RETURNING
  row_id,
  user_id,
  action,
  resource,
  resource_id,
  ip_address,
  details,
  recorded_at;

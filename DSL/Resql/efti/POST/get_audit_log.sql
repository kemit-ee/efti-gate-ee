/*
description: get audit log
params:
  from: { type: string }
  limit: { type: number, default: 20 }
  offset: { type: number, default: 0 }
  resource: { type: string }
  resourceId: { type: string }
  to: { type: string }
  userId: { type: string }
*/
SELECT
  row_id,
  user_id,
  action,
  resource,
  resource_id,
  -- host() emits just the address — ::text would add the CIDR suffix
  -- ("203.0.113.42/32") and no caller expects that. Without the function call
  -- the `ip_address` column goes through ReSQL's default `inet` handler and
  -- becomes null on the wire.
  host(ip_address) AS ip_address,
  details,
  recorded_at
FROM audit_log
WHERE (:resource::text IS NULL OR resource = :resource)
  AND (:resourceId::text IS NULL OR resource_id = :resourceId)
  AND (:userId::text IS NULL OR user_id = :userId::uuid)
  AND (:from::text IS NULL OR recorded_at >= :from::timestamptz)
  AND (:to::text IS NULL OR recorded_at <= :to::timestamptz)
ORDER BY recorded_at DESC, row_id DESC
LIMIT LEAST(GREATEST(COALESCE(:limit, 20), 0), 1000) OFFSET GREATEST(COALESCE(:offset, 0), 0);

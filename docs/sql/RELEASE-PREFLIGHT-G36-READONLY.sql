-- G36 release preflight: READ-ONLY catalog inventory.
-- Safe for a connected database: no DDL, DML, temp objects, functions or settings changes.
-- Run with psql -v ON_ERROR_STOP=1. Results are diagnostic, not a release authorization.
-- This script intentionally reports missing objects instead of assuming they exist.

BEGIN TRANSACTION READ ONLY;

WITH expected(table_schema, table_name, purpose) AS (
  VALUES
    ('public','workspaces','workspace identity'),
    ('private','workspace_memberships','private workspace membership; no direct browser table access'),
    ('public','workspace_direction_access','workspace module access'),
    ('public','workspace_audit_events','append-only workspace audit'),
    ('public','accounts','CRM tenant boundary'),
    ('public','contacts','CRM tenant boundary'),
    ('public','leads','sales tenant boundary'),
    ('public','opportunities','sales tenant boundary'),
    ('public','tasks','operations tenant boundary'),
    ('public','activities','operations tenant boundary'),
    ('public','delivery_projects','operations tenant boundary'),
    ('public','affiliate_clicks','affiliate event ownership'),
    ('public','affiliate_conversions','finance/attribution ownership'),
    ('public','affiliate_commissions','finance ownership'),
    ('public','affiliate_payouts','payout ownership'),
    ('public','affiliate_webhook_inbox','durable provider callback inbox')
)
SELECT
  'table_presence'::text AS check_group,
  e.table_schema || '.' || e.table_name AS object_name,
  e.purpose AS detail,
  CASE WHEN c.oid IS NULL THEN 'MISSING' ELSE 'PRESENT' END AS observed,
  CASE WHEN c.oid IS NULL THEN 'BLOCK' ELSE 'REVIEW' END AS assessment
FROM expected e
LEFT JOIN pg_namespace n ON n.nspname = e.table_schema
LEFT JOIN pg_class c ON c.relnamespace = n.oid
  AND c.relname = e.table_name
  AND c.relkind IN ('r','p','v','m','f')
ORDER BY e.table_name;

WITH expected(table_schema, table_name, column_name, purpose) AS (
  VALUES
    ('public','workspaces','id','workspace primary identity'),
    ('public','workspaces','owner_user_id','personal workspace owner'),
    ('private','workspace_memberships','workspace_id','membership tenant key'),
    ('private','workspace_memberships','user_id','membership user key'),
    ('private','workspace_memberships','role','closed role set'),
    ('private','workspace_memberships','status','membership lifecycle'),
    ('public','accounts','workspace_id','CRM tenant key'),
    ('public','contacts','workspace_id','CRM tenant key'),
    ('public','leads','workspace_id','sales tenant key'),
    ('public','opportunities','workspace_id','sales tenant key'),
    ('public','tasks','workspace_id','operations tenant key'),
    ('public','activities','workspace_id','operations tenant key'),
    ('public','delivery_projects','workspace_id','operations tenant key'),
    ('public','affiliate_clicks','workspace_id','server-derived event tenant'),
    ('public','affiliate_conversions','workspace_id','finance/event tenant'),
    ('public','affiliate_commissions','workspace_id','finance tenant'),
    ('public','affiliate_payouts','workspace_id','payout tenant')
)
SELECT
  'column_presence'::text AS check_group,
  e.table_schema || '.' || e.table_name || '.' || e.column_name AS object_name,
  e.purpose AS detail,
  CASE WHEN a.attnum IS NULL THEN 'MISSING' ELSE 'PRESENT' END AS observed,
  CASE WHEN a.attnum IS NULL THEN 'BLOCK' ELSE 'REVIEW' END AS assessment
FROM expected e
LEFT JOIN pg_namespace n ON n.nspname = e.table_schema
LEFT JOIN pg_class c ON c.relnamespace = n.oid AND c.relname = e.table_name
  AND c.relkind IN ('r','p')
LEFT JOIN pg_attribute a ON a.attrelid = c.oid AND a.attname = e.column_name
  AND a.attnum > 0 AND NOT a.attisdropped
ORDER BY e.table_name, e.column_name;

SELECT
  'rls_state'::text AS check_group,
  n.nspname || '.' || c.relname AS object_name,
  'row security enabled / forced'::text AS detail,
  CASE WHEN c.relrowsecurity THEN 'RLS_ON' ELSE 'RLS_OFF' END
    || '/' || CASE WHEN c.relforcerowsecurity THEN 'FORCE_ON' ELSE 'FORCE_OFF' END AS observed,
  CASE WHEN c.relrowsecurity THEN 'REVIEW' ELSE 'BLOCK' END AS assessment
FROM pg_class c
JOIN pg_namespace n ON n.oid = c.relnamespace
WHERE n.nspname IN ('public','private')
  AND c.relkind IN ('r','p')
  AND c.relname IN (
    'workspaces','workspace_memberships','workspace_direction_access',
    'workspace_audit_events','accounts','contacts','leads','opportunities',
    'tasks','activities','delivery_projects','affiliate_clicks',
    'affiliate_conversions','affiliate_commissions','affiliate_payouts',
    'affiliate_webhook_inbox'
  )
ORDER BY c.relname;

SELECT
  'policy_inventory'::text AS check_group,
  schemaname || '.' || tablename AS object_name,
  'policy count; inspect roles, commands, USING and WITH CHECK'::text AS detail,
  count(*)::text AS observed,
  CASE WHEN count(*) = 0 THEN 'BLOCK' ELSE 'REVIEW' END AS assessment
FROM pg_policies
WHERE schemaname IN ('public','private')
  AND tablename IN (
    'workspaces','workspace_memberships','workspace_direction_access',
    'workspace_audit_events','accounts','contacts','leads','opportunities',
    'tasks','activities','delivery_projects','affiliate_clicks',
    'affiliate_conversions','affiliate_commissions','affiliate_payouts',
    'affiliate_webhook_inbox'
  )
GROUP BY schemaname, tablename
ORDER BY tablename;

SELECT
  'trigger_inventory'::text AS check_group,
  'public.' || t.tgname AS object_name,
  'Auth profile trigger must be preserved; inspect all triggers before composing signup provisioning'::text AS detail,
  CASE WHEN t.oid IS NULL THEN 'MISSING' ELSE 'PRESENT' END AS observed,
  CASE WHEN t.oid IS NULL THEN 'BLOCK' ELSE 'REVIEW' END AS assessment
FROM (VALUES ('on_auth_user_created')) v(trigger_name)
LEFT JOIN pg_namespace an ON an.nspname = 'auth'
LEFT JOIN pg_class ac ON ac.relnamespace = an.oid AND ac.relname = 'users'
LEFT JOIN pg_trigger t ON t.tgrelid = ac.oid AND t.tgname = v.trigger_name AND NOT t.tgisinternal
ORDER BY object_name;

SELECT
  'auth_profile_function'::text AS check_group,
  'public.handle_new_user()'::text AS object_name,
  'existing profile provisioning function'::text AS detail,
  CASE WHEN p.oid IS NULL THEN 'MISSING' ELSE 'PRESENT' END AS observed,
  CASE WHEN p.oid IS NULL THEN 'BLOCK' ELSE 'REVIEW' END AS assessment
FROM (SELECT to_regprocedure('public.handle_new_user()') AS oid) p;

SELECT
  'schema_exposure'::text AS check_group,
  'public schema'::text AS object_name,
  'inspect Supabase Data API exposed schemas and grants separately in dashboard/API settings'::text AS detail,
  'NOT_READ_BY_THIS_SQL'::text AS observed,
  'MANUAL_REVIEW_REQUIRED'::text AS assessment;

SELECT
  'release_gate'::text AS check_group,
  'G36'::text AS object_name,
  'Catalog presence is not proof of tenant isolation; require two-user Auth/PostgREST tests, provenance review, provider validation and rollback rehearsal'::text AS detail,
  'NO_AUTOMATIC_GO'::text AS observed,
  'MANUAL_APPROVAL_REQUIRED'::text AS assessment;

ROLLBACK;

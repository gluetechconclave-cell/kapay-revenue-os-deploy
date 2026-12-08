-- G12 workspace identity preflight. READ ONLY: safe for live metadata inspection.
-- Run before any staging migration; do not treat a clean preflight as deployment approval.
BEGIN READ ONLY;

WITH expected(object_name, object_kind, regclass_name) AS (
  VALUES
    ('public.workspaces','table','public.workspaces'),
    ('private.workspace_memberships','table','private.workspace_memberships'),
    ('public.workspace_direction_access','table','public.workspace_direction_access')
),
objects AS (
  SELECT object_name, object_kind, to_regclass(regclass_name) IS NOT NULL AS exists_now
  FROM expected
),
auth_trigger AS (
  SELECT
    count(*) FILTER (WHERE t.tgname='on_auth_user_created' AND NOT t.tgisinternal)::int AS existing_profile_trigger,
    count(*) FILTER (WHERE t.tgname='on_auth_user_created_workspace' AND NOT t.tgisinternal)::int AS workspace_trigger
  FROM pg_trigger t
  WHERE t.tgrelid='auth.users'::regclass
),
profile_function AS (
  SELECT count(*)::int AS handle_new_user_exists
  FROM pg_proc p
  JOIN pg_namespace n ON n.oid=p.pronamespace
  WHERE n.nspname='public' AND p.proname='handle_new_user'
),
tenant_columns AS (
  SELECT count(*)::int AS workspace_id_columns
  FROM information_schema.columns
  WHERE table_schema='public' AND column_name='workspace_id'
),
workspace_rows AS (
  SELECT
    CASE WHEN to_regclass('public.workspaces') IS NULL THEN NULL
         ELSE (SELECT count(*) FROM public.workspaces) END AS count
)
SELECT jsonb_build_object(
  'identity_objects', (SELECT jsonb_agg(jsonb_build_object('object',object_name,'exists',exists_now) ORDER BY object_name) FROM objects),
  'auth_triggers', (SELECT to_jsonb(auth_trigger) FROM auth_trigger),
  'profile_function', (SELECT to_jsonb(profile_function) FROM profile_function),
  'public_workspace_id_columns', (SELECT workspace_id_columns FROM tenant_columns),
  'workspace_rows', (SELECT count FROM workspace_rows),
  'status', CASE
    WHEN EXISTS (SELECT 1 FROM objects WHERE exists_now)
      THEN 'STOP_AND_REVIEW_PARTIAL_OR_EXISTING_IDENTITY_OBJECTS'
    WHEN (SELECT existing_profile_trigger FROM auth_trigger) <> 1
      OR (SELECT handle_new_user_exists FROM profile_function) <> 1
      THEN 'STOP_EXISTING_AUTH_PROFILE_TRIGGER_NOT_AS_EXPECTED'
    ELSE 'IDENTITY_CORE_NOT_INSTALLED_PREFLIGHT_BASELINE'
  END
) AS g12_preflight;

ROLLBACK;

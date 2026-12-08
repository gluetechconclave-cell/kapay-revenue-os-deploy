-- G48: read-only live CRM/sales tenant and ownership preflight.
-- Safe to run against the current Supabase project. No DDL/DML; transaction is READ ONLY.
BEGIN TRANSACTION READ ONLY;

SELECT jsonb_build_object(
  'database', current_database(),
  'server_version', current_setting('server_version'),
  'workspace_foundation', jsonb_build_object(
    'workspaces', to_regclass('public.workspaces') IS NOT NULL,
    'workspace_memberships', to_regclass('public.workspace_memberships') IS NOT NULL,
    'workspace_direction_access', to_regclass('public.workspace_direction_access') IS NOT NULL
  ),
  'ownership_columns', COALESCE((
    SELECT jsonb_agg(jsonb_build_object(
      'table', table_name,
      'column', column_name,
      'nullable', is_nullable = 'YES'
    ) ORDER BY table_name, ordinal_position)
    FROM information_schema.columns
    WHERE table_schema='public'
      AND table_name IN ('accounts','contacts','leads','opportunities','tasks','activities','delivery_projects')
      AND column_name IN ('workspace_id','created_by','owner_id','assigned_to','direction_id')
  ), '[]'::jsonb),
  'rls', COALESCE((
    SELECT jsonb_agg(jsonb_build_object(
      'table', c.relname,
      'enabled', c.relrowsecurity,
      'forced', c.relforcerowsecurity
    ) ORDER BY c.relname)
    FROM pg_class c
    JOIN pg_namespace n ON n.oid=c.relnamespace
    WHERE n.nspname='public'
      AND c.relname IN ('accounts','contacts','leads','opportunities','tasks','activities','delivery_projects')
  ), '[]'::jsonb),
  'policies', COALESCE((
    SELECT jsonb_agg(jsonb_build_object(
      'table', tablename,
      'name', policyname,
      'command', cmd,
      'roles', roles,
      'using', qual,
      'with_check', with_check
    ) ORDER BY tablename, policyname)
    FROM pg_policies
    WHERE schemaname='public'
      AND tablename IN ('accounts','contacts','leads','opportunities','tasks','activities','delivery_projects')
  ), '[]'::jsonb),
  'ownership_counts', jsonb_build_array(
    (SELECT jsonb_build_object('table','accounts','rows',count(*),'null_created_by',count(*) FILTER (WHERE created_by IS NULL)) FROM public.accounts),
    (SELECT jsonb_build_object('table','contacts','rows',count(*),'null_created_by',count(*) FILTER (WHERE created_by IS NULL)) FROM public.contacts),
    (SELECT jsonb_build_object('table','leads','rows',count(*),'null_owner_id',count(*) FILTER (WHERE owner_id IS NULL),'distinct_owner_ids',count(DISTINCT owner_id)) FROM public.leads),
    (SELECT jsonb_build_object('table','opportunities','rows',count(*),'null_owner_id',count(*) FILTER (WHERE owner_id IS NULL),'distinct_owner_ids',count(DISTINCT owner_id)) FROM public.opportunities)
  ),
  'private_membership_access', COALESCE((
    SELECT jsonb_agg(jsonb_build_object(
      'table', c.relname,
      'rls_enabled', c.relrowsecurity,
      'force_rls', c.relforcerowsecurity,
      'anon_select', has_table_privilege('anon',c.oid,'SELECT'),
      'authenticated_select', has_table_privilege('authenticated',c.oid,'SELECT'),
      'authenticated_insert', has_table_privilege('authenticated',c.oid,'INSERT'),
      'authenticated_update', has_table_privilege('authenticated',c.oid,'UPDATE'),
      'authenticated_delete', has_table_privilege('authenticated',c.oid,'DELETE')
    ) ORDER BY c.relname)
    FROM pg_class c
    JOIN pg_namespace n ON n.oid=c.relnamespace
    WHERE n.nspname='private' AND c.relname IN ('direction_memberships','user_roles')
  ), '[]'::jsonb)
) AS g48_read_only_audit;

ROLLBACK;

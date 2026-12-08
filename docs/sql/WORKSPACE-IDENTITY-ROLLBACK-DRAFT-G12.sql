-- G12 rollback draft for disposable staging ONLY.
-- Never execute against Production. Never run after workspace memberships, direction
-- settings, tenant data, or application dependencies have been created.
-- Operator must first verify all three tables are empty and no dependent FKs/functions exist.
BEGIN;

DO $guard$
BEGIN
  IF to_regclass('public.workspaces') IS NULL
     OR to_regclass('private.workspace_memberships') IS NULL
     OR to_regclass('public.workspace_direction_access') IS NULL THEN
    RAISE EXCEPTION 'rollback_aborted_identity_objects_missing_or_partial';
  END IF;
  IF EXISTS (SELECT 1 FROM public.workspaces)
     OR EXISTS (SELECT 1 FROM private.workspace_memberships)
     OR EXISTS (SELECT 1 FROM public.workspace_direction_access) THEN
    RAISE EXCEPTION 'rollback_aborted_workspace_data_exists';
  END IF;
  IF EXISTS (
    SELECT 1 FROM information_schema.columns
    WHERE table_schema='public' AND column_name='workspace_id'
      AND table_name NOT IN ('workspaces','workspace_direction_access')
  ) THEN
    RAISE EXCEPTION 'rollback_aborted_tenant_columns_depend_on_identity';
  END IF;
END
$guard$;

DROP TRIGGER IF EXISTS on_auth_user_created_workspace ON auth.users;
DROP FUNCTION IF EXISTS private.provision_personal_workspace_after_signup();
DROP FUNCTION IF EXISTS public.get_my_workspace_memberships();
DROP FUNCTION IF EXISTS private.prevent_workspace_direction_creator_change();
DROP FUNCTION IF EXISTS private.is_workspace_member(uuid);
DROP FUNCTION IF EXISTS private.can_write_workspace(uuid);
DROP FUNCTION IF EXISTS private.can_manage_workspace(uuid);

DROP TABLE IF EXISTS public.workspace_direction_access;
DROP TABLE IF EXISTS private.workspace_memberships;
DROP TABLE IF EXISTS public.workspaces;

-- The existing profile trigger/function and private schema are intentionally preserved.
COMMIT;

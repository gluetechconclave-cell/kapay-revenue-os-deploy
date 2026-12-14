-- KAPAY Revenue OS — CRM tenant RLS (REVIEW DRAFT ONLY)
-- Deliberately outside supabase/migrations/. Do not apply to Production.
-- Prerequisites:
--   1) WORKSPACE-IDENTITY-CORE-DRAFT.sql has been reviewed/applied in a disposable DB.
--   2) CRM-TENANT-ADDITIVE-DRAFT.sql has been applied there.
--   3) Every in-scope row has a verified workspace_id; no NULLs or cross-workspace FK violations.
--   4) Legacy permissive direction policies are inventoried and retained only as a
--      secondary filter. The restrictive policies below intersect with them.
--   5) Account notes are not field-level protected by row RLS. This draft's
--      member SELECT on accounts exposes notes to analysts/finance_viewers;
--      do NOT deploy until notes are classified and either moved to a separately
--      protected relation or excluded via a reviewed column-grant/view contract.
--
-- Role contract:
--   SELECT: active workspace members for non-PII CRM tables; contacts table direct SELECT only for owner/admin/manager/operator.
--   INSERT/UPDATE/DELETE: owner, admin, manager, operator (per can_write_workspace()).
--   analyst and finance_viewer: read-only for CRM tables.
--   invited/suspended/revoked membership: no access.
-- IMPORTANT: the live accounts/contacts DELETE policies additionally require
-- private.is_admin(). The restrictive policy below cannot grant a broader
-- delete permission; workspace managers/operators remain blocked unless they
-- also satisfy that legacy admin predicate. Other five tables retain their
-- direction-based DELETE predicate.
--
-- Restrictive policies are intentional: existing permissive direction policies
-- remain a required additional gate (PostgreSQL combines permissive policies with
-- OR, then restrictive policies with AND). This avoids silently replacing the
-- existing direction authorization model or accidentally broadening access.
-- If a target table lacks a suitable permissive policy for a command, access
-- remains denied; do not add a blanket permissive policy in Production.

do $block$
declare
  v_table text;
begin
  foreach v_table in array array[
    'accounts',
    'contacts',
    'leads',
    'opportunities',
    'tasks',
    'activities',
    'delivery_projects'
  ]
  loop
    if to_regclass(format('public.%I', v_table)) is null then
      raise exception 'crm_tenant_rls_missing_table:%', v_table;
    end if;

    execute format('alter table public.%I enable row level security', v_table);
    execute format('alter table public.%I force row level security', v_table);

    execute format('drop policy if exists %I on public.%I', v_table || '_workspace_member_select', v_table);
    if v_table = 'contacts' then
      -- Contact table includes email, phone, title and free-text notes.
      -- Do not grant analysts/finance viewers direct table-level PII access.
      execute format('drop policy if exists %I on public.%I', v_table || '_workspace_pii_select', v_table);
      execute format(
        'create policy %I on public.%I as restrictive for select to authenticated using ((select private.can_view_contact_pii(workspace_id)))',
        v_table || '_workspace_pii_select', v_table
      );
    else
      execute format(
        'create policy %I on public.%I as restrictive for select to authenticated using ((select private.is_workspace_member(workspace_id)))',
        v_table || '_workspace_member_select', v_table
      );
    end if;

    -- accounts/contacts are direction-scoped too. Their legacy SELECT policy
    -- is auth.uid() IS NOT NULL (not a direction gate), and legacy write
    -- policies call can_edit_any_direction(). Add direction predicates as
    -- restrictive gates so workspace membership alone cannot expose or mutate
    -- rows from a direction the user is not assigned to.
    if v_table in ('accounts', 'contacts') then
      execute format('drop policy if exists %I on public.%I', v_table || '_direction_access_select', v_table);
      execute format(
        'create policy %I on public.%I as restrictive for select to authenticated using ((select private.has_direction_access(direction_id)))',
        v_table || '_direction_access_select', v_table
      );
      execute format('drop policy if exists %I on public.%I', v_table || '_direction_editor_insert', v_table);
      execute format(
        'create policy %I on public.%I as restrictive for insert to authenticated with check ((select private.can_edit_direction(direction_id)))',
        v_table || '_direction_editor_insert', v_table
      );
      execute format('drop policy if exists %I on public.%I', v_table || '_direction_editor_update', v_table);
      execute format(
        'create policy %I on public.%I as restrictive for update to authenticated using ((select private.can_edit_direction(direction_id))) with check ((select private.can_edit_direction(direction_id)))',
        v_table || '_direction_editor_update', v_table
      );
    end if;

    execute format('drop policy if exists %I on public.%I', v_table || '_workspace_writer_insert', v_table);
    execute format(
      'create policy %I on public.%I as restrictive for insert to authenticated with check ((select private.can_write_workspace(workspace_id)))',
      v_table || '_workspace_writer_insert', v_table
    );

    execute format('drop policy if exists %I on public.%I', v_table || '_workspace_writer_update', v_table);
    execute format(
      'create policy %I on public.%I as restrictive for update to authenticated using ((select private.can_write_workspace(workspace_id))) with check ((select private.can_write_workspace(workspace_id)))',
      v_table || '_workspace_writer_update', v_table
    );

    execute format('drop policy if exists %I on public.%I', v_table || '_workspace_writer_delete', v_table);
    execute format(
      'create policy %I on public.%I as restrictive for delete to authenticated using ((select private.can_write_workspace(workspace_id)))',
      v_table || '_workspace_writer_delete', v_table
    );
  end loop;
end
$block$;

-- No grants are added here. Existing table grants are intentionally left unchanged.
-- Review the effective role/table grants and all legacy permissive policies before
-- any deployment. RLS does not replace SQL privileges and does not protect
-- superusers/BYPASSRLS roles.

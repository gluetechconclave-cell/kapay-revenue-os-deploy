-- KAPAY Revenue OS — touchpoints tenant ownership (REVIEW DRAFT ONLY).
-- Apply only after WORKSPACE-IDENTITY-CORE-DRAFT.sql and CRM-TENANT-ADDITIVE-DRAFT.sql
-- in a disposable Supabase-compatible database. Never apply directly to Production.
-- Ownership is derived only from linked accounts/contacts; touchpoints has no creator.
-- Browser-supplied workspace_id is overwritten by the trigger.

do $preflight$
begin
  if to_regclass('public.workspaces') is null
     or to_regclass('public.workspace_direction_access') is null
     or to_regclass('public.accounts') is null
     or to_regclass('public.contacts') is null
     or to_regclass('public.touchpoints') is null then
    raise exception 'touchpoints_workspace_prerequisites_missing';
  end if;
  if not exists (
    select 1 from information_schema.columns
    where table_schema='public' and table_name='touchpoints' and column_name='account_id'
  ) or not exists (
    select 1 from information_schema.columns
    where table_schema='public' and table_name='touchpoints' and column_name='contact_id'
  ) or not exists (
    select 1 from information_schema.columns
    where table_schema='public' and table_name='touchpoints' and column_name='direction_id'
  ) then
    raise exception 'touchpoints_parent_or_direction_columns_missing';
  end if;
end
$preflight$;

alter table public.touchpoints add column if not exists workspace_id uuid;

do $constraints$
begin
  if not exists (select 1 from pg_constraint where conname='touchpoints_workspace_id_fkey' and conrelid='public.touchpoints'::regclass) then
    alter table public.touchpoints add constraint touchpoints_workspace_id_fkey
      foreign key (workspace_id) references public.workspaces(id) on delete restrict not valid;
  end if;
  if not exists (select 1 from pg_constraint where conname='touchpoints_account_same_workspace_fk' and conrelid='public.touchpoints'::regclass) then
    alter table public.touchpoints add constraint touchpoints_account_same_workspace_fk
      foreign key (workspace_id,account_id) references public.accounts(workspace_id,id) not valid;
  end if;
  if not exists (select 1 from pg_constraint where conname='touchpoints_contact_same_workspace_fk' and conrelid='public.touchpoints'::regclass) then
    alter table public.touchpoints add constraint touchpoints_contact_same_workspace_fk
      foreign key (workspace_id,contact_id) references public.contacts(workspace_id,id) not valid;
  end if;
  if not exists (select 1 from pg_constraint where conname='touchpoints_parent_required' and conrelid='public.touchpoints'::regclass) then
    alter table public.touchpoints add constraint touchpoints_parent_required
      check (account_id is not null or contact_id is not null) not valid;
  end if;
end
$constraints$;

-- Resolve tenant ownership from parent rows on every create/re-parent operation.
-- The function returns no data to the caller and cannot be invoked directly.
create or replace function private.derive_touchpoint_workspace()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_account_workspace uuid;
  v_contact_workspace uuid;
begin
  if new.account_id is null and new.contact_id is null then
    raise exception 'touchpoint_requires_workspace_parent';
  end if;

  if new.account_id is not null then
    select a.workspace_id into v_account_workspace
    from public.accounts a where a.id = new.account_id;
    if not found or v_account_workspace is null then
      raise exception 'touchpoint_account_workspace_unresolved';
    end if;
  end if;

  if new.contact_id is not null then
    select c.workspace_id into v_contact_workspace
    from public.contacts c where c.id = new.contact_id;
    if not found or v_contact_workspace is null then
      raise exception 'touchpoint_contact_workspace_unresolved';
    end if;
  end if;

  if v_account_workspace is not null and v_contact_workspace is not null
     and v_account_workspace is distinct from v_contact_workspace then
    raise exception 'touchpoint_parent_workspace_mismatch';
  end if;

  new.workspace_id := coalesce(v_account_workspace, v_contact_workspace);

  -- A valid CRM parent does not itself authorize this operational direction.
  -- The workspace must have explicitly enabled the supplied direction.
  if not exists (
    select 1
    from public.workspace_direction_access wda
    where wda.workspace_id = new.workspace_id
      and wda.direction_id = new.direction_id
      and wda.is_enabled = true
  ) then
    raise exception 'touchpoint_workspace_direction_not_enabled';
  end if;

  return new;
end;
$function$;

revoke all on function private.derive_touchpoint_workspace() from public, anon, authenticated;
drop trigger if exists touchpoints_derive_workspace on public.touchpoints;
create trigger touchpoints_derive_workspace
  before insert or update of account_id, contact_id, workspace_id, direction_id
  on public.touchpoints
  for each row execute function private.derive_touchpoint_workspace();

-- Workspace-direction access is a separate module entitlement, not a substitute
-- for workspace membership or direction membership.
create or replace function private.has_workspace_direction_access(
  p_workspace_id uuid,
  p_direction_id uuid
)
returns boolean
language sql
stable
security definer
set search_path = ''
as $function$
  select exists (
    select 1
    from public.workspace_direction_access wda
    where wda.workspace_id = p_workspace_id
      and wda.direction_id = p_direction_id
      and wda.is_enabled = true
  );
$function$;

revoke all on function private.has_workspace_direction_access(uuid, uuid) from public, anon;
grant execute on function private.has_workspace_direction_access(uuid, uuid) to authenticated;

-- Preserve the current direction-based permissive policies as an additional gate.
-- Restrictive workspace policies intersect with them (AND), never broaden them.
alter table public.touchpoints enable row level security;
alter table public.touchpoints force row level security;

drop policy if exists touchpoints_workspace_member_select on public.touchpoints;
create policy touchpoints_workspace_member_select on public.touchpoints
  as restrictive for select to authenticated
  using ((select private.is_workspace_member(workspace_id) and private.has_workspace_direction_access(workspace_id, direction_id)));

drop policy if exists touchpoints_workspace_writer_insert on public.touchpoints;
create policy touchpoints_workspace_writer_insert on public.touchpoints
  as restrictive for insert to authenticated
  with check ((select private.can_write_workspace(workspace_id) and private.has_workspace_direction_access(workspace_id, direction_id)));

drop policy if exists touchpoints_workspace_writer_update on public.touchpoints;
create policy touchpoints_workspace_writer_update on public.touchpoints
  as restrictive for update to authenticated
  using ((select private.can_write_workspace(workspace_id) and private.has_workspace_direction_access(workspace_id, direction_id)))
  with check ((select private.can_write_workspace(workspace_id) and private.has_workspace_direction_access(workspace_id, direction_id)));

drop policy if exists touchpoints_workspace_writer_delete on public.touchpoints;
create policy touchpoints_workspace_writer_delete on public.touchpoints
  as restrictive for delete to authenticated
  using ((select private.can_write_workspace(workspace_id) and private.has_workspace_direction_access(workspace_id, direction_id)));

-- No grants are added. Existing direction policies and SQL privileges remain
-- separate gates. Backfill and validation are intentionally not performed here.

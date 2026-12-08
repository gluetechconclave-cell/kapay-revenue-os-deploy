-- KAPAY Revenue OS — Workspace Identity Core (REVIEW DRAFT ONLY)
-- This file is intentionally outside supabase/migrations/.
-- It is NOT applied to Production and does NOT tenant-scope existing business tables.
-- Apply only after a disposable/non-production Supabase validation and explicit approval.
-- Fail closed if this is not the expected Supabase Auth baseline. The existing
-- profile trigger is a required dependency and must remain untouched.

do $preflight$
begin
  if to_regclass('auth.users') is null
     or to_regclass('public.directions') is null
     or to_regprocedure('auth.uid()') is null
     or to_regprocedure('public.handle_new_user()') is null then
    raise exception 'workspace_identity_prerequisite_missing';
  end if;

  if not exists (
    select 1
    from pg_trigger t
    where t.tgrelid = 'auth.users'::regclass
      and t.tgname = 'on_auth_user_created'
      and not t.tgisinternal
      and t.tgfoid = 'public.handle_new_user()'::regprocedure
  ) then
    raise exception 'existing_auth_profile_trigger_missing_or_changed';
  end if;

  if to_regprocedure('pg_catalog.gen_random_uuid()') is null then
    raise exception 'gen_random_uuid_unavailable';
  end if;
end
$preflight$;

create schema if not exists private;

create table if not exists public.workspaces (
  id uuid primary key default gen_random_uuid(),
  name text not null check (length(btrim(name)) between 1 and 120),
  kind text not null check (kind in ('personal', 'organization')),
  owner_user_id uuid not null references auth.users(id) on delete restrict,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now()
);

create unique index if not exists workspaces_one_personal_per_owner
  on public.workspaces(owner_user_id) where kind = 'personal';

create index if not exists workspaces_owner_user_id_idx
  on public.workspaces(owner_user_id);

create table if not exists private.workspace_memberships (
  workspace_id uuid not null references public.workspaces(id) on delete cascade,
  user_id uuid not null references auth.users(id) on delete cascade,
  role text not null check (role in ('owner', 'admin', 'manager', 'operator', 'analyst', 'finance_viewer')),
  status text not null default 'active' check (status in ('invited', 'active', 'suspended')),
  invited_by uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  primary key (workspace_id, user_id)
);

create index if not exists workspace_memberships_user_status_idx
  on private.workspace_memberships(user_id, status);

create table if not exists public.workspace_direction_access (
  workspace_id uuid not null references public.workspaces(id) on delete cascade,
  direction_id uuid not null references public.directions(id) on delete restrict,
  is_enabled boolean not null default true,
  created_by uuid not null references auth.users(id) on delete restrict,
  created_at timestamptz not null default now(),
  primary key (workspace_id, direction_id)
);

create index if not exists workspace_direction_access_direction_idx
  on public.workspace_direction_access(direction_id);

alter table public.workspaces enable row level security;
alter table private.workspace_memberships enable row level security;
alter table public.workspace_direction_access enable row level security;

revoke all on public.workspaces, public.workspace_direction_access from public, anon;
revoke all on private.workspace_memberships from public, anon, authenticated;
grant usage on schema private to authenticated;
grant select on public.workspaces to authenticated;
grant select, insert, update, delete on public.workspace_direction_access to authenticated;

-- SECURITY DEFINER helpers are kept in the non-exposed private schema.
-- They derive the actor from auth.uid(); callers cannot ask about another user.
create or replace function private.is_workspace_member(p_workspace_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $function$
  select exists (
    select 1
    from private.workspace_memberships wm
    where wm.workspace_id = p_workspace_id
      and wm.user_id = (select auth.uid())
      and wm.status = 'active'
  );
$function$;

create or replace function private.can_write_workspace(p_workspace_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $function$
  select exists (
    select 1
    from private.workspace_memberships wm
    where wm.workspace_id = p_workspace_id
      and wm.user_id = (select auth.uid())
      and wm.status = 'active'
      and wm.role in ('owner', 'admin', 'manager', 'operator')
  );
$function$;

create or replace function private.can_manage_workspace(p_workspace_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $function$
  select exists (
    select 1
    from private.workspace_memberships wm
    where wm.workspace_id = p_workspace_id
      and wm.user_id = (select auth.uid())
      and wm.status = 'active'
      and wm.role in ('owner', 'admin')
  );
$function$;

revoke all on function private.is_workspace_member(uuid) from public, anon;
revoke all on function private.can_write_workspace(uuid) from public, anon;
revoke all on function private.can_manage_workspace(uuid) from public, anon;
grant execute on function private.is_workspace_member(uuid) to authenticated;
grant execute on function private.can_write_workspace(uuid) to authenticated;
grant execute on function private.can_manage_workspace(uuid) to authenticated;

-- A narrowly scoped API for the signed-in user to discover their own workspaces.
-- Membership rows remain private; the function never accepts an arbitrary user ID.
create or replace function public.get_my_workspace_memberships()
returns table (
  workspace_id uuid,
  workspace_name text,
  workspace_kind text,
  owner_user_id uuid,
  role text,
  status text
)
language sql
stable
security definer
set search_path = ''
as $function$
  select w.id, w.name, w.kind, w.owner_user_id, wm.role, wm.status
  from private.workspace_memberships wm
  join public.workspaces w on w.id = wm.workspace_id
  where wm.user_id = (select auth.uid())
    and wm.status = 'active'
  order by w.created_at asc, w.id asc;
$function$;

revoke all on function public.get_my_workspace_memberships() from public, anon;
grant execute on function public.get_my_workspace_memberships() to authenticated;

drop policy if exists workspaces_select_member on public.workspaces;
create policy workspaces_select_member on public.workspaces
  for select to authenticated
  using ((select private.is_workspace_member(id)));

drop policy if exists workspace_direction_access_select_member on public.workspace_direction_access;
create policy workspace_direction_access_select_member on public.workspace_direction_access
  for select to authenticated
  using ((select private.is_workspace_member(workspace_id)));

drop policy if exists workspace_direction_access_insert_manager on public.workspace_direction_access;
create policy workspace_direction_access_insert_manager on public.workspace_direction_access
  for insert to authenticated
  with check (
    (select private.can_manage_workspace(workspace_id))
    and created_by = (select auth.uid())
  );

-- Preserve the original creator while allowing another workspace admin to update
-- module settings. The trigger below makes created_by immutable.
create or replace function private.prevent_workspace_direction_creator_change()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
begin
  if new.created_by is distinct from old.created_by then
    raise exception 'workspace_direction_creator_is_immutable';
  end if;
  return new;
end;
$function$;

revoke all on function private.prevent_workspace_direction_creator_change() from public, anon, authenticated;
drop trigger if exists workspace_direction_creator_immutable on public.workspace_direction_access;
create trigger workspace_direction_creator_immutable
  before update on public.workspace_direction_access
  for each row execute function private.prevent_workspace_direction_creator_change();

drop policy if exists workspace_direction_access_update_manager on public.workspace_direction_access;
create policy workspace_direction_access_update_manager on public.workspace_direction_access
  for update to authenticated
  using ((select private.can_manage_workspace(workspace_id)))
  with check ((select private.can_manage_workspace(workspace_id)));

drop policy if exists workspace_direction_access_delete_manager on public.workspace_direction_access;
create policy workspace_direction_access_delete_manager on public.workspace_direction_access
  for delete to authenticated
  using ((select private.can_manage_workspace(workspace_id)));

-- Add a separate Auth trigger. Do not replace or modify on_auth_user_created /
-- public.handle_new_user(), which already provisions the user's profile.
create or replace function private.provision_personal_workspace_after_signup()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
declare
  v_workspace_id uuid;
begin
  insert into public.workspaces(name, kind, owner_user_id)
  values ('Personal workspace', 'personal', new.id)
  on conflict (owner_user_id) where kind = 'personal' do nothing
  returning id into v_workspace_id;

  if v_workspace_id is null then
    select id into v_workspace_id
    from public.workspaces
    where owner_user_id = new.id and kind = 'personal';
  end if;

  if v_workspace_id is null then
    raise exception 'personal_workspace_provisioning_failed';
  end if;

  insert into private.workspace_memberships(workspace_id, user_id, role, status)
  values (v_workspace_id, new.id, 'owner', 'active')
  on conflict (workspace_id, user_id) do nothing;

  return new;
end;
$function$;

revoke all on function private.provision_personal_workspace_after_signup() from public, anon, authenticated;

drop trigger if exists on_auth_user_created_workspace on auth.users;
create trigger on_auth_user_created_workspace
  after insert on auth.users
  for each row execute function private.provision_personal_workspace_after_signup();

comment on table public.workspaces is
  'Workspace identity container. Existing business rows are not scoped until a separately tested backfill and RLS cutover.';
comment on table private.workspace_memberships is
  'Private workspace membership and role registry. No direct browser-role access.';
comment on table public.workspace_direction_access is
  'Workspace-level enablement of shared direction modules; directions are not tenant boundaries.';

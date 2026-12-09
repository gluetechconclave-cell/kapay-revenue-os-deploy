-- KAPAY Revenue OS — direction-shared offers and delivery-project tenant guard.
-- REVIEW DRAFT ONLY. Keep outside supabase/migrations/; never apply to Production.
-- Dependencies: WORKSPACE-IDENTITY-CORE-DRAFT, CRM-TENANT-ADDITIVE-DRAFT,
-- CRM-TENANT-RLS-DRAFT and TOUCHPOINTS-TENANT-ADDITIVE-DRAFT.
-- Product rule proposed for review: offers are shared by direction to workspaces
-- with an enabled workspace_direction_access grant. No workspace_offer_access table.

do $preflight$
begin
  if to_regclass('public.offers') is null
     or to_regclass('public.delivery_projects') is null
     or to_regclass('public.workspace_direction_access') is null
     or to_regclass('private.workspace_memberships') is null then
    raise exception 'offers_delivery_workspace_prerequisites_missing';
  end if;
  if not exists (
    select 1 from information_schema.columns
    where table_schema='public' and table_name='delivery_projects' and column_name='workspace_id'
  ) then
    raise exception 'delivery_projects_workspace_id_missing';
  end if;
  if not exists (
    select 1 from information_schema.columns
    where table_schema='public' and table_name='delivery_projects' and column_name='offer_id'
  ) or not exists (
    select 1 from information_schema.columns
    where table_schema='public' and table_name='delivery_projects' and column_name='direction_id'
  ) then
    raise exception 'delivery_project_offer_or_direction_column_missing';
  end if;
  if not exists (
    select 1 from pg_class c
    join pg_namespace n on n.oid=c.relnamespace
    where n.nspname='public' and c.relname='offers' and c.relrowsecurity
  ) then
    raise exception 'offers_rls_must_remain_enabled';
  end if;
  if not exists (
    select 1 from pg_class c
    join pg_namespace n on n.oid=c.relnamespace
    where n.nspname='public' and c.relname='delivery_projects' and c.relrowsecurity
  ) then
    raise exception 'delivery_projects_rls_must_remain_enabled';
  end if;
end
$preflight$;

-- A referenced composite key is required to bind an offer to its direction.
create unique index if not exists offers_direction_id_id_uidx
  on public.offers(direction_id,id);

-- Stop rather than silently bless pre-existing cross-direction references.
do $integrity_preflight$
begin
  if exists (
    select 1
    from public.delivery_projects dp
    join public.offers o on o.id=dp.offer_id
    where dp.offer_id is not null
      and dp.direction_id is distinct from o.direction_id
  ) then
    raise exception 'delivery_project_offer_direction_mismatch_requires_review';
  end if;
end
$integrity_preflight$;

do $constraints$
begin
  if not exists (
    select 1 from pg_constraint
    where conname='delivery_projects_offer_same_direction_fk'
      and conrelid='public.delivery_projects'::regclass
  ) then
    alter table public.delivery_projects
      add constraint delivery_projects_offer_same_direction_fk
      foreign key (direction_id,offer_id)
      references public.offers(direction_id,id)
      on delete restrict not valid;
  end if;
end
$constraints$;

-- User-scoped lookup for direction-owned offers. It deliberately accepts no
-- arbitrary user ID and requires at least one active membership + module grant.
create or replace function private.has_any_workspace_direction_access(p_direction_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $function$
  select (select auth.uid()) is not null and exists (
    select 1
    from private.workspace_memberships wm
    join public.workspace_direction_access wda
      on wda.workspace_id=wm.workspace_id
    where wm.user_id=(select auth.uid())
      and wm.status='active'
      and wda.direction_id=p_direction_id
      and wda.is_enabled=true
  );
$function$;

revoke all on function private.has_any_workspace_direction_access(uuid) from public, anon;
grant execute on function private.has_any_workspace_direction_access(uuid) to authenticated;

-- The existing direction policy remains a separate permissive gate. This
-- restrictive policy prevents visibility from a direction membership alone.
drop policy if exists offers_workspace_direction_select on public.offers;
create policy offers_workspace_direction_select on public.offers
  as restrictive for select to authenticated
  using ((select private.has_any_workspace_direction_access(direction_id)));

-- Enforce the workspace module entitlement for every delivery-project write.
-- Existing workspace membership/role and direction policies remain intersecting gates.
create or replace function private.enforce_delivery_project_offer_scope()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
begin
  if new.workspace_id is null or new.direction_id is null then
    raise exception 'delivery_project_workspace_and_direction_required';
  end if;

  if not private.has_workspace_direction_access(new.workspace_id,new.direction_id) then
    raise exception 'delivery_project_workspace_direction_not_enabled';
  end if;

  -- The composite FK below enforces offer/direction equality. Keep this
  -- explicit guard for a stable, readable error before FK validation.
  if new.offer_id is not null and not exists (
    select 1 from public.offers o
    where o.id=new.offer_id and o.direction_id=new.direction_id
  ) then
    raise exception 'delivery_project_offer_direction_mismatch';
  end if;

  return new;
end;
$function$;

revoke all on function private.enforce_delivery_project_offer_scope() from public, anon, authenticated;
drop trigger if exists delivery_projects_enforce_offer_scope on public.delivery_projects;
create trigger delivery_projects_enforce_offer_scope
  before insert or update of workspace_id,direction_id,offer_id
  on public.delivery_projects
  for each row execute function private.enforce_delivery_project_offer_scope();

drop policy if exists delivery_projects_workspace_direction_gate on public.delivery_projects;
create policy delivery_projects_workspace_direction_gate on public.delivery_projects
  as restrictive for all to authenticated
  using ((select private.has_workspace_direction_access(workspace_id,direction_id)))
  with check ((select private.has_workspace_direction_access(workspace_id,direction_id)));

-- This draft does not backfill, validate historical rows, change grants, or
-- enable a feature flag. After an approved mapping, validate the composite FK
-- and run all multi-user contracts against an isolated Supabase Preview project.

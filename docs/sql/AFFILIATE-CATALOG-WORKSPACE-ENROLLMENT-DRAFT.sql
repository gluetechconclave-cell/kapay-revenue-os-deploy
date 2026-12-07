-- KAPAY Revenue OS — reference catalogue + workspace enrollment target schema.
-- REVIEW DRAFT ONLY. Isolated target model; do not apply to Production.
-- Existing affiliate_* legacy rows are intentionally not modified or backfilled.

do $preflight$
begin
  if to_regclass('public.workspaces') is null
     or to_regclass('public.affiliate_campaigns') is null then
    raise exception 'affiliate_catalog_requires_workspace_identity_and_campaigns';
  end if;
  if not exists(select 1 from information_schema.columns where table_schema='public' and table_name='affiliate_campaigns' and column_name='workspace_id')
     or not exists(select 1 from information_schema.columns where table_schema='public' and table_name='affiliate_campaigns' and column_name='direction_id') then
    raise exception 'affiliate_catalog_campaign_tenant_columns_missing';
  end if;
  if to_regclass('public.workspace_members') is null then
    raise exception 'affiliate_catalog_requires_workspace_membership_contract';
  end if;
end
$preflight$;

create table if not exists public.affiliate_catalog_offers (
  id uuid primary key default gen_random_uuid(),
  provider_id text not null,
  external_offer_id text not null,
  network_name text,
  advertiser_name text not null,
  program_name text,
  offer_name text not null,
  category text,
  landing_url text,
  countries text[] not null default '{}',
  commission_terms jsonb not null default '{}'::jsonb check (jsonb_typeof(commission_terms)='object'),
  cookie_days integer check (cookie_days is null or cookie_days between 0 and 3650),
  source_url text not null,
  verified_at timestamptz not null,
  is_published boolean not null default false,
  source_updated_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint affiliate_catalog_provider_offer_uidx unique(provider_id,external_offer_id),
  constraint affiliate_catalog_provider_id_check check (provider_id ~ '^[a-z][a-z0-9_]{1,63}$')
);

create table if not exists public.affiliate_workspace_offers (
  id uuid primary key default gen_random_uuid(),
  workspace_id uuid not null references public.workspaces(id) on delete restrict,
  direction_id uuid not null references public.directions(id) on delete restrict,
  catalog_offer_id uuid references public.affiliate_catalog_offers(id) on delete restrict,
  offer_name_snapshot text not null,
  advertiser_name_snapshot text,
  program_name_snapshot text,
  commission_terms_snapshot jsonb not null default '{}'::jsonb
    check (jsonb_typeof(commission_terms_snapshot)='object'),
  affiliate_url text,
  external_account_ref text,
  enrollment_status text not null default 'draft'
    check (enrollment_status in ('draft','applied','approved','rejected','paused','ended')),
  approved_at timestamptz,
  terms_accepted_at timestamptz,
  created_by uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint affiliate_workspace_offers_workspace_id_id_uidx unique(workspace_id,id),
  constraint affiliate_workspace_offers_workspace_direction_id_id_uidx unique(workspace_id,direction_id,id),
  constraint affiliate_workspace_offers_workspace_direction_catalog_uidx unique(workspace_id,direction_id,catalog_offer_id),
  constraint affiliate_workspace_offers_snapshot_nonblank check (length(btrim(offer_name_snapshot)) between 1 and 240),
  constraint affiliate_workspace_offers_approved_consistency check (
    enrollment_status <> 'approved' or (approved_at is not null and terms_accepted_at is not null)
  )
);

-- Upgrade path for installations that applied the earlier draft's workspace-wide
-- uniqueness key. The same offer may be enrolled separately in different directions.
alter table public.affiliate_workspace_offers
  drop constraint if exists affiliate_workspace_offers_catalog_once_uidx;
do $catalog_unique$
begin
  if not exists(
    select 1 from pg_constraint
    where conname='affiliate_workspace_offers_workspace_direction_catalog_uidx'
      and conrelid='public.affiliate_workspace_offers'::regclass
  ) then
    alter table public.affiliate_workspace_offers
      add constraint affiliate_workspace_offers_workspace_direction_catalog_uidx
      unique(workspace_id,direction_id,catalog_offer_id);
  end if;
end
$catalog_unique$;

-- Additive campaign binding. Legacy offer_id remains untouched for historical reads.
alter table public.affiliate_campaigns add column if not exists workspace_offer_id uuid;
create index if not exists affiliate_campaigns_workspace_offer_idx
  on public.affiliate_campaigns(workspace_id,direction_id,workspace_offer_id)
  where workspace_offer_id is not null;
do $campaign_fk$
begin
  if not exists(select 1 from pg_constraint where conname='affiliate_campaigns_workspace_offer_same_tenant_fk' and conrelid='public.affiliate_campaigns'::regclass) then
    alter table public.affiliate_campaigns add constraint affiliate_campaigns_workspace_offer_same_tenant_fk
      foreign key(workspace_id,direction_id,workspace_offer_id)
      references public.affiliate_workspace_offers(workspace_id,direction_id,id)
      on delete restrict not valid;
  end if;
end
$campaign_fk$;

alter table public.affiliate_catalog_offers enable row level security;
alter table public.affiliate_catalog_offers force row level security;
alter table public.affiliate_workspace_offers enable row level security;
alter table public.affiliate_workspace_offers force row level security;

revoke all on public.affiliate_catalog_offers, public.affiliate_workspace_offers from public,anon,authenticated;
grant select on public.affiliate_catalog_offers to authenticated;
grant select,insert,update on public.affiliate_catalog_offers to service_role;
grant select,insert,update,delete on public.affiliate_workspace_offers to authenticated;

drop policy if exists affiliate_catalog_verified_read on public.affiliate_catalog_offers;
create policy affiliate_catalog_verified_read on public.affiliate_catalog_offers
  for select to authenticated using (is_published and verified_at is not null);

-- This assumes the established private.workspace_membership predicate is present
-- in the workspace identity draft; replace the function name only after reviewing
-- that contract. No role claim from user_metadata is trusted.
drop policy if exists affiliate_workspace_offers_member_read on public.affiliate_workspace_offers;
create policy affiliate_workspace_offers_member_read on public.affiliate_workspace_offers
  for select to authenticated
  using (private.is_workspace_member(workspace_id));

drop policy if exists affiliate_workspace_offers_manager_insert on public.affiliate_workspace_offers;
create policy affiliate_workspace_offers_manager_insert on public.affiliate_workspace_offers
  for insert to authenticated
  with check (private.can_write_workspace(workspace_id));

drop policy if exists affiliate_workspace_offers_manager_update on public.affiliate_workspace_offers;
create policy affiliate_workspace_offers_manager_update on public.affiliate_workspace_offers
  for update to authenticated
  using (private.can_write_workspace(workspace_id))
  with check (private.can_write_workspace(workspace_id));

drop policy if exists affiliate_workspace_offers_manager_delete on public.affiliate_workspace_offers;
create policy affiliate_workspace_offers_manager_delete on public.affiliate_workspace_offers
  for delete to authenticated
  using (private.can_write_workspace(workspace_id));

-- Do not grant authenticated writes to the shared catalogue. A controlled sync
-- role should own catalogue refreshes; never store provider secrets here.

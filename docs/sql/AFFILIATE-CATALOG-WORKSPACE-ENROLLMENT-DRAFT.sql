-- KAPAY Revenue OS — reference catalogue + workspace enrollment target schema.
-- REVIEW DRAFT ONLY. Isolated target model; do not apply to Production.
-- Existing affiliate_* legacy rows are intentionally not modified or backfilled.

do $preflight$
begin
  if to_regclass('public.workspaces') is null then
    raise exception 'affiliate_catalog_requires_workspace_identity';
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
  constraint affiliate_workspace_offers_catalog_once_uidx unique(workspace_id,catalog_offer_id),
  constraint affiliate_workspace_offers_snapshot_nonblank check (length(btrim(offer_name_snapshot)) between 1 and 240),
  constraint affiliate_workspace_offers_approved_consistency check (
    enrollment_status <> 'approved' or (approved_at is not null and terms_accepted_at is not null)
  )
);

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

-- KAPAY Revenue OS — Rewardful provider ledger target schema.
-- REVIEW DRAFT ONLY. NOT A Supabase migration. DO NOT APPLY TO PRODUCTION.
-- Depends on the workspace-aware target schema and trusted KAPAY click lineage.
-- Stores provider object identities and integer minor units; never raw webhook bodies.

do $preflight$
begin
  if to_regnamespace('private') is null
     or to_regclass('public.workspaces') is null
     or to_regclass('public.directions') is null
     or to_regclass('public.affiliate_clicks') is null then
    raise exception 'rewardful_ledger_prerequisites_missing';
  end if;

  if not exists (
    select 1 from information_schema.columns
    where table_schema='public' and table_name='affiliate_clicks'
      and column_name in ('workspace_id','direction_id','click_ref')
    group by table_name having count(*)=3
  ) then
    raise exception 'rewardful_ledger_click_tenant_columns_missing';
  end if;
end
$preflight$;

create table if not exists private.affiliate_provider_referral_attributions (
  id uuid primary key default gen_random_uuid(),
  provider_id text not null check (provider_id ~ '^[a-z][a-z0-9_]{1,63}$'),
  provider_referral_id text not null
    check (length(provider_referral_id) between 1 and 180),
  click_id uuid not null references public.affiliate_clicks(id) on delete restrict,
  workspace_id uuid not null references public.workspaces(id) on delete restrict,
  direction_id uuid not null references public.directions(id) on delete restrict,
  attribution_method text not null
    check (attribution_method in ('server_checkout_capture','verified_provider_sync','manual_review')),
  verification_state text not null default 'pending'
    check (verification_state in ('pending','verified','conflict','rejected')),
  verified_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint affiliate_provider_referral_attribution_uidx
    unique(provider_id,provider_referral_id),
  constraint affiliate_provider_referral_attribution_id_click_uidx
    unique(id,click_id),
  constraint affiliate_provider_referral_verified_consistency
    check ((verification_state='verified') = (verified_at is not null))
);

create table if not exists private.affiliate_provider_sales (
  id uuid primary key default gen_random_uuid(),
  provider_id text not null check (provider_id ~ '^[a-z][a-z0-9_]{1,63}$'),
  provider_sale_id text not null check (length(provider_sale_id) between 1 and 180),
  referral_attribution_id uuid,
  click_id uuid references public.affiliate_clicks(id) on delete restrict,
  workspace_id uuid not null references public.workspaces(id) on delete restrict,
  direction_id uuid not null references public.directions(id) on delete restrict,
  amount_minor bigint not null check (amount_minor >= 0),
  refund_amount_minor bigint not null default 0 check (refund_amount_minor >= 0),
  currency text not null check (currency ~ '^[A-Z]{3}$'),
  minor_unit_scale smallint not null default 2 check (minor_unit_scale between 0 and 6),
  provider_state text not null,
  provider_deleted boolean not null default false,
  occurred_at timestamptz,
  provider_updated_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint affiliate_provider_sales_provider_id_uidx
    unique(provider_id,provider_sale_id),
  constraint affiliate_provider_sales_referral_fk
    foreign key(referral_attribution_id,click_id)
    references private.affiliate_provider_referral_attributions(id,click_id)
    on delete restrict,
  constraint affiliate_provider_sales_refund_not_over_sale
    check (refund_amount_minor <= amount_minor),
  constraint affiliate_provider_sales_referral_click_pair
    check ((referral_attribution_id is null) = (click_id is null))
);

create table if not exists private.affiliate_provider_commissions (
  id uuid primary key default gen_random_uuid(),
  sale_id uuid not null references private.affiliate_provider_sales(id) on delete restrict,
  provider_id text not null check (provider_id ~ '^[a-z][a-z0-9_]{1,63}$'),
  provider_commission_id text not null
    check (length(provider_commission_id) between 1 and 180),
  amount_minor bigint not null check (amount_minor >= 0),
  currency text not null check (currency ~ '^[A-Z]{3}$'),
  minor_unit_scale smallint not null default 2 check (minor_unit_scale between 0 and 6),
  provider_state text not null,
  provider_deleted boolean not null default false,
  payable_eligible boolean not null default false,
  paid_at timestamptz,
  provider_updated_at timestamptz,
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint affiliate_provider_commissions_provider_id_uidx
    unique(provider_id,provider_commission_id),
  constraint affiliate_provider_commissions_sale_provider_uidx
    unique(sale_id,provider_id,provider_commission_id),
  constraint affiliate_provider_commissions_paid_consistency
    check (not payable_eligible or provider_state in ('due','paid')),
  constraint affiliate_provider_commissions_paid_at_consistency
    check (provider_state <> 'paid' or paid_at is not null)
);

create table if not exists private.affiliate_commission_adjustments (
  id uuid primary key default gen_random_uuid(),
  commission_id uuid not null
    references private.affiliate_provider_commissions(id) on delete restrict,
  provider_id text not null check (provider_id ~ '^[a-z][a-z0-9_]{1,63}$'),
  provider_adjustment_id text not null
    check (length(provider_adjustment_id) between 1 and 180),
  adjustment_type text not null
    check (adjustment_type in ('refund','reversal','correction')),
  amount_minor bigint not null check (amount_minor > 0),
  currency text not null check (currency ~ '^[A-Z]{3}$'),
  minor_unit_scale smallint not null default 2 check (minor_unit_scale between 0 and 6),
  provider_state text,
  effective_at timestamptz,
  source_event_id text not null,
  created_at timestamptz not null default now(),
  constraint affiliate_commission_adjustments_provider_uidx
    unique(provider_id,provider_adjustment_id)
);

create table if not exists private.affiliate_provider_event_receipts_v2 (
  id uuid primary key default gen_random_uuid(),
  provider_id text not null check (provider_id ~ '^[a-z][a-z0-9_]{1,63}$'),
  provider_event_id text not null check (length(provider_event_id) between 1 and 180),
  provider_request_id text,
  event_type text not null check (length(event_type) between 1 and 120),
  payload_sha256 bytea not null check (octet_length(payload_sha256)=32),
  processing_state text not null default 'received'
    check (processing_state in ('received','processed','quarantined')),
  outcome_code text,
  received_at timestamptz not null default now(),
  processed_at timestamptz,
  constraint affiliate_provider_event_receipts_v2_uidx
    unique(provider_id,provider_event_id),
  constraint affiliate_provider_event_receipts_v2_state_consistency
    check ((processing_state='received' and processed_at is null)
        or (processing_state in ('processed','quarantined') and processed_at is not null))
);

create index if not exists affiliate_provider_sales_referral_idx
  on private.affiliate_provider_sales(referral_attribution_id)
  where referral_attribution_id is not null;
create index if not exists affiliate_provider_commissions_sale_idx
  on private.affiliate_provider_commissions(sale_id);
create index if not exists affiliate_commission_adjustments_commission_idx
  on private.affiliate_commission_adjustments(commission_id);
create index if not exists affiliate_provider_event_receipts_v2_state_idx
  on private.affiliate_provider_event_receipts_v2(processing_state,received_at)
  where processing_state <> 'processed';

-- Private financial/attribution ledgers are service-only.
do $acl$
declare t text;
begin
  foreach t in array array[
    'affiliate_provider_referral_attributions',
    'affiliate_provider_sales',
    'affiliate_provider_commissions',
    'affiliate_commission_adjustments',
    'affiliate_provider_event_receipts_v2'
  ] loop
    execute format('alter table private.%I enable row level security',t);
    execute format('alter table private.%I force row level security',t);
    execute format('revoke all on table private.%I from public, anon, authenticated',t);
    execute format('grant select, insert, update on table private.%I to service_role',t);
  end loop;
end
$acl$;

-- IMPORTANT REVIEW ITEMS:
-- 1. Add a SECURITY INVOKER validation function/trigger that checks click_id's
--    workspace_id/direction_id equals attribution/sale tenant lineage. The FK
--    above guarantees referral-to-click identity, but not yet click tenant match.
-- 2. Add a composite FK from sale tenant columns to the click's tenant lineage
--    after the canonical workspace-aware click schema defines the required
--    unique key. Do not invent that key against today's Production schema.
-- 3. A reconciliation RPC must derive refund_amount_minor from immutable
--    adjustment rows and reject cumulative refunds above the sale amount.
-- 4. payable_eligible is an internal reviewed decision, never inferred solely
--    from a provider status string. The CHECK is a conservative guard, not the
--    complete finance policy.
-- 5. Provider event receipt, sale, commission, adjustments and referral binding
--    must be processed in one transaction by a later atomic RPC.
-- 6. No raw webhook body, API key, signing secret or customer PII is stored here.
-- 7. This file is documentation SQL only; no migration or live DDL was executed.

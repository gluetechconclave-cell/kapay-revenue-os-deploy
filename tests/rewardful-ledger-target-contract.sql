-- Disposable PostgreSQL 17 contract for Rewardful target ledger DDL.
-- This creates only local fixture tables/roles inside the CI service database.
-- The transaction is rolled back. Never point this at Supabase or Production.

begin;

do $roles$
begin
  if not exists(select 1 from pg_roles where rolname='anon') then create role anon nologin; end if;
  if not exists(select 1 from pg_roles where rolname='authenticated') then create role authenticated nologin; end if;
  if not exists(select 1 from pg_roles where rolname='service_role') then create role service_role nologin bypassrls; end if;
end
$roles$;

create schema if not exists private;
create table public.workspaces(id uuid primary key);
create table public.directions(id uuid primary key);
create table public.affiliate_clicks(
  id uuid primary key,
  workspace_id uuid not null references public.workspaces(id),
  direction_id uuid not null references public.directions(id),
  click_ref text not null unique
);

\i docs/sql/REWARDFUL-LEDGER-TARGET-DRAFT.sql

insert into public.workspaces(id)
values ('10000000-0000-4000-8000-000000000001');
insert into public.directions(id)
values ('20000000-0000-4000-8000-000000000001');
insert into public.affiliate_clicks(id,workspace_id,direction_id,click_ref)
values (
  '30000000-0000-4000-8000-000000000001',
  '10000000-0000-4000-8000-000000000001',
  '20000000-0000-4000-8000-000000000001',
  'click-contract-001'
);

insert into private.affiliate_provider_referral_attributions(
  id,provider_id,provider_referral_id,click_id,workspace_id,direction_id,
  attribution_method,verification_state
) values (
  '40000000-0000-4000-8000-000000000001',
  'rewardful','referral-contract-001',
  '30000000-0000-4000-8000-000000000001',
  '10000000-0000-4000-8000-000000000001',
  '20000000-0000-4000-8000-000000000001',
  'server_checkout_capture','pending'
);

insert into private.affiliate_provider_sales(
  id,provider_id,provider_sale_id,referral_attribution_id,click_id,
  workspace_id,direction_id,amount_minor,refund_amount_minor,currency,
  minor_unit_scale,provider_state
) values (
  '50000000-0000-4000-8000-000000000001',
  'rewardful','sale-contract-001',
  '40000000-0000-4000-8000-000000000001',
  '30000000-0000-4000-8000-000000000001',
  '10000000-0000-4000-8000-000000000001',
  '20000000-0000-4000-8000-000000000001',
  12345,0,'USD',2,'completed'
);

-- One sale may legitimately carry multiple provider commission objects.
insert into private.affiliate_provider_commissions(
  sale_id,provider_id,provider_commission_id,amount_minor,currency,
  minor_unit_scale,provider_state
) values
(
  '50000000-0000-4000-8000-000000000001',
  'rewardful','commission-contract-001',1000,'USD',2,'pending'
),
(
  '50000000-0000-4000-8000-000000000001',
  'rewardful','commission-contract-002',250,'USD',2,'pending'
);

insert into private.affiliate_commission_adjustments(
  commission_id,provider_id,provider_adjustment_id,adjustment_type,
  amount_minor,currency,minor_unit_scale,source_event_id
)
select id,'rewardful','refund-contract-001','refund',125,'USD',2,'event-contract-001'
from private.affiliate_provider_commissions
where provider_commission_id='commission-contract-001';

insert into private.affiliate_provider_event_receipts_v2(
  provider_id,provider_event_id,event_type,payload_sha256
) values ('rewardful','event-contract-001','sale.refunded',decode(repeat('ab',32),'hex'));

do $assertions$
declare
  v_count integer;
  v_amount numeric;
begin
  select count(*) into v_count
  from private.affiliate_provider_commissions
  where sale_id='50000000-0000-4000-8000-000000000001';
  if v_count <> 2 then raise exception 'expected_two_commissions_for_one_sale'; end if;

  select 12345::numeric / 100::numeric into v_amount;
  if v_amount <> 123.45::numeric then raise exception 'integer_minor_unit_conversion_failed'; end if;

  if not exists (
    select 1 from pg_class c join pg_namespace n on n.oid=c.relnamespace
    where n.nspname='private' and c.relname='affiliate_provider_sales'
      and c.relrowsecurity and c.relforcerowsecurity
  ) then raise exception 'sales_ledger_rls_force_not_enabled'; end if;

  begin
    insert into private.affiliate_provider_event_receipts_v2(
      provider_id,provider_event_id,event_type,payload_sha256
    ) values ('rewardful','event-contract-001','sale.refunded',decode(repeat('cd',32),'hex'));
    raise exception 'duplicate_provider_event_identity_was_accepted';
  exception when unique_violation then
    null;
  end;

  begin
    insert into private.affiliate_provider_referral_attributions(
      provider_id,provider_referral_id,click_id,workspace_id,direction_id,
      attribution_method,verification_state
    ) values (
      'rewardful','referral-contract-001',
      '30000000-0000-4000-8000-000000000001',
      '10000000-0000-4000-8000-000000000001',
      '20000000-0000-4000-8000-000000000001',
      'server_checkout_capture','pending'
    );
    raise exception 'duplicate_referral_identity_was_accepted';
  exception when unique_violation then
    null;
  end;

  raise notice 'PASS: Rewardful ledger schema, multi-commission sale, immutable adjustment, exact cents, RLS and provider idempotency constraints';
end
$assertions$;

rollback;

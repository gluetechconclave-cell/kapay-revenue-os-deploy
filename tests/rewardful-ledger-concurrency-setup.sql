-- Isolated PostgreSQL fixture for concurrent Rewardful refund/reversal guards.
-- Run only in a disposable CI database; never against Supabase or Production.
\set ON_ERROR_STOP on

do $roles$
begin
  if not exists(select 1 from pg_roles where rolname='anon') then create role anon nologin; end if;
  if not exists(select 1 from pg_roles where rolname='authenticated') then create role authenticated nologin; end if;
  if not exists(select 1 from pg_roles where rolname='service_role') then create role service_role nologin bypassrls; end if;
end
$roles$;
create schema private;

create table public.workspaces(id uuid primary key);
create table public.directions(id uuid primary key);
create table public.affiliate_clicks(
  id uuid primary key,
  workspace_id uuid not null references public.workspaces(id),
  direction_id uuid not null references public.directions(id),
  click_ref text not null unique
);

\ir ../docs/sql/REWARDFUL-LEDGER-TARGET-DRAFT.sql
\ir ../docs/sql/REWARDFUL-LEDGER-INTEGRITY-GUARDS-DRAFT.sql
\ir ../docs/sql/REWARDFUL-EVENT-CONFLICTS-DRAFT.sql
\ir ../docs/sql/REWARDFUL-ATOMIC-EVENT-INGESTION-RPC-DRAFT.sql
\ir ../docs/sql/REWARDFUL-PROVIDER-LIFECYCLE-RECONCILIATION-DRAFT.sql

insert into public.workspaces values ('10000000-0000-4000-8000-000000000001');
insert into public.directions values ('20000000-0000-4000-8000-000000000001');
insert into public.affiliate_clicks(id,workspace_id,direction_id,click_ref) values
 ('30000000-0000-4000-8000-000000000001',
  '10000000-0000-4000-8000-000000000001',
  '20000000-0000-4000-8000-000000000001','refund-race-click');

insert into private.affiliate_provider_sales(
 provider_id,provider_sale_id,click_id,workspace_id,direction_id,
 amount_minor,currency,minor_unit_scale,provider_state
) values (
 'rewardful','sale-refund-race',
 null,
 '10000000-0000-4000-8000-000000000001',
 '20000000-0000-4000-8000-000000000001',
 10000,'USD',2,'completed'
);

insert into private.affiliate_sale_adjustments(
 sale_id,provider_id,provider_adjustment_id,adjustment_type,amount_minor,
 currency,minor_unit_scale,source_event_id
) select id,'rewardful','sale-refund-seed','refund',6000,'USD',2,'event-sale-seed'
from private.affiliate_provider_sales where provider_sale_id='sale-refund-race';

insert into private.affiliate_provider_commissions(
 sale_id,provider_id,provider_commission_id,amount_minor,currency,
 minor_unit_scale,provider_state
) select id,'rewardful','commission-refund-race',1000,'USD',2,'pending'
from private.affiliate_provider_sales where provider_sale_id='sale-refund-race';

insert into private.affiliate_commission_adjustments(
 commission_id,provider_id,provider_adjustment_id,adjustment_type,amount_minor,
 currency,minor_unit_scale,source_event_id
) select id,'rewardful','commission-refund-seed','refund',600,'USD',2,'event-commission-seed'
from private.affiliate_provider_commissions
where provider_commission_id='commission-refund-race';

create table public.rewardful_concurrency_barrier(
 case_key text not null,worker text not null,primary key(case_key,worker)
);

-- RPC race fixture: trusted referral -> click -> workspace/direction lineage.
insert into private.affiliate_provider_referral_attributions(
 provider_id,provider_referral_id,click_id,workspace_id,direction_id,
 attribution_method,verification_state,verified_at
) values (
 'rewardful','referral-rpc-race',
 '30000000-0000-4000-8000-000000000001',
 '10000000-0000-4000-8000-000000000001',
 '20000000-0000-4000-8000-000000000001',
 'server_checkout_capture','verified',now()
);

insert into private.affiliate_provider_sales(
 provider_id,provider_sale_id,referral_attribution_id,click_id,
 workspace_id,direction_id,amount_minor,currency,minor_unit_scale,provider_state
) values (
 'rewardful','sale-rpc-race',
 (select id from private.affiliate_provider_referral_attributions
  where provider_referral_id='referral-rpc-race'),
 '30000000-0000-4000-8000-000000000001',
 '10000000-0000-4000-8000-000000000001',
 '20000000-0000-4000-8000-000000000001',
 10000,'USD',2,'completed'
);

insert into private.affiliate_sale_adjustments(
 sale_id,provider_id,provider_adjustment_id,adjustment_type,amount_minor,
 currency,minor_unit_scale,source_event_id
) select id,'rewardful','sale-rpc-race-seed','refund',6000,'USD',2,'event-rpc-sale-seed'
from private.affiliate_provider_sales where provider_sale_id='sale-rpc-race';

insert into private.affiliate_provider_commissions(
 sale_id,provider_id,provider_commission_id,amount_minor,currency,
 minor_unit_scale,provider_state
) select id,'rewardful','commission-rpc-race',1000,'USD',2,'pending'
from private.affiliate_provider_sales where provider_sale_id='sale-rpc-race';

insert into private.affiliate_commission_adjustments(
 commission_id,provider_id,provider_adjustment_id,adjustment_type,amount_minor,
 currency,minor_unit_scale,source_event_id
) select id,'rewardful','commission-rpc-race-seed','refund',600,'USD',2,'event-rpc-commission-seed'
from private.affiliate_provider_commissions
where provider_commission_id='commission-rpc-race';

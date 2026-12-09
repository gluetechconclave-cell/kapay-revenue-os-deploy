-- Isolated PostgreSQL contract; runs only in ephemeral CI.
\set ON_ERROR_STOP on
begin;
create role anon nologin nobypassrls;
create role authenticated nologin nobypassrls;
create role service_role nologin bypassrls;
create schema private;

create table public.workspaces(id uuid primary key);
create table public.affiliate_offers(id uuid primary key,workspace_id uuid not null,direction_id uuid not null);
create table public.affiliate_campaigns(id uuid primary key,workspace_id uuid not null,direction_id uuid not null,offer_id uuid not null);
create table public.affiliate_clicks(
 id uuid primary key default gen_random_uuid(),workspace_id uuid not null,direction_id uuid not null,
 campaign_id uuid not null,offer_id uuid not null,click_ref text not null unique,is_test boolean not null default false
);
create table public.affiliate_conversions(
 id uuid primary key default gen_random_uuid(),workspace_id uuid not null,direction_id uuid not null,
 campaign_id uuid not null,offer_id uuid not null,click_id uuid not null,
 source text not null,external_conversion_id text not null,conversion_type text not null,status text not null,
 amount numeric(14,2) not null,currency text not null,occurred_at timestamptz not null,
 created_at timestamptz not null default now(),unique(source,external_conversion_id),
 check(status in ('pending','approved','rejected','refunded')),
 check(conversion_type in ('lead','sale','trial','subscription','other')),check(amount>=0)
);
create table public.affiliate_commissions(
 id uuid primary key default gen_random_uuid(),workspace_id uuid not null,direction_id uuid not null,
 offer_id uuid not null,conversion_id uuid not null unique references public.affiliate_conversions(id),
 amount numeric(14,2) not null,currency text not null,status text not null,
 check(status in ('pending','approved','rejected','reversed','paid')),check(amount>=0)
);
grant usage on schema public to service_role;
grant select,insert,update on public.affiliate_clicks,public.affiliate_campaigns,
 public.affiliate_offers,public.affiliate_conversions,public.affiliate_commissions to service_role;

\ir ../docs/sql/AFFILIATE-POSTBACK-ATOMIC-INGESTION-DRAFT.sql

insert into public.workspaces values
 ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'),('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb');
insert into public.affiliate_offers values
 ('10000000-0000-4000-8000-000000000001','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','dddddddd-dddd-4ddd-8ddd-dddddddddddd'),
 ('10000000-0000-4000-8000-000000000002','bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb','eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee');
insert into public.affiliate_campaigns values
 ('20000000-0000-4000-8000-000000000001','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','dddddddd-dddd-4ddd-8ddd-dddddddddddd','10000000-0000-4000-8000-000000000001'),
 ('20000000-0000-4000-8000-000000000002','bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb','eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee','10000000-0000-4000-8000-000000000002');
insert into public.affiliate_clicks(id,workspace_id,direction_id,campaign_id,offer_id,click_ref,is_test) values
 ('30000000-0000-4000-8000-000000000001','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','dddddddd-dddd-4ddd-8ddd-dddddddddddd','20000000-0000-4000-8000-000000000001','10000000-0000-4000-8000-000000000001','click-workspace-a',false),
 ('30000000-0000-4000-8000-000000000002','bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb','eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee','20000000-0000-4000-8000-000000000002','10000000-0000-4000-8000-000000000002','click-workspace-b',false),
 ('30000000-0000-4000-8000-000000000003','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','dddddddd-dddd-4ddd-8ddd-dddddddddddd','20000000-0000-4000-8000-000000000001','10000000-0000-4000-8000-000000000002','click-cross-workspace',false),
 ('30000000-0000-4000-8000-000000000004','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','dddddddd-dddd-4ddd-8ddd-dddddddddddd','20000000-0000-4000-8000-000000000001','10000000-0000-4000-8000-000000000001','click-test-only',true);

update private.affiliate_provider_ingress_allowlist set enabled=true where provider_id='rewardful';
-- Trigger is installed as the database owner, before switching to service_role.
create function public.fail_test_commission_insert() returns trigger language plpgsql as $$
begin if new.amount=13.37 then raise exception 'simulated_commission_insert_failure'; end if; return new; end $$;
create trigger fail_test_commission_insert before insert on public.affiliate_commissions
for each row execute function public.fail_test_commission_insert();

set role service_role;

-- First delivery creates receipt, conversion and commission atomically.
do $$
declare v_result record;
begin
 select * into v_result from private.ingest_affiliate_conversion(
 'rewardful','evt-001',decode(repeat('11',32),'hex'),'click-workspace-a','conv-001',
 'sale','pending',120.00,'USD',12.00,'USD','2026-12-08T10:00:00Z');
 if v_result.outcome<>'accepted' or v_result.conversion_id is null then raise exception 'FAIL: first event not accepted'; end if;
 if (select count(*) from private.affiliate_provider_event_receipts where provider_event_id='evt-001' and state='processed')<>1 then raise exception 'FAIL: receipt missing'; end if;
 if (select count(*) from public.affiliate_conversions where external_conversion_id='conv-001')<>1 then raise exception 'FAIL: conversion count'; end if;
 if (select count(*) from public.affiliate_commissions where conversion_id=v_result.conversion_id)<>1 then raise exception 'FAIL: commission missing'; end if;
 if (select workspace_id from public.affiliate_conversions where id=v_result.conversion_id)<>'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa' then raise exception 'FAIL: tenant not derived from click'; end if;
end $$;

-- Exact duplicate is a no-op.
do $$ declare v_result record; begin
 select * into v_result from private.ingest_affiliate_conversion(
 'rewardful','evt-001',decode(repeat('11',32),'hex'),'click-workspace-a','conv-001',
 'sale','pending',120.00,'USD',12.00,'USD','2026-12-08T10:00:00Z');
 if v_result.outcome<>'duplicate' then raise exception 'FAIL: duplicate not deduplicated'; end if;
 if (select count(*) from public.affiliate_conversions where external_conversion_id='conv-001')<>1
 or (select count(*) from public.affiliate_commissions)<>1 then raise exception 'FAIL: duplicate wrote financial rows'; end if;
end $$;

-- Same event ID with different digest is a conflict and cannot mutate the record.
do $$ declare v_result record; begin
 select * into v_result from private.ingest_affiliate_conversion(
 'rewardful','evt-001',decode(repeat('22',32),'hex'),'click-workspace-a','conv-001',
 'sale','approved',120.00,'USD',12.00,'USD','2026-12-08T10:00:00Z');
 if v_result.outcome<>'conflict' then raise exception 'FAIL: conflicting duplicate accepted'; end if;
 if (select status from public.affiliate_conversions where external_conversion_id='conv-001')<>'pending' then raise exception 'FAIL: conflict changed status'; end if;
end $$;

-- A new provider event can advance pending to approved, updating commission together.
do $$ declare v_result record; begin
 select * into v_result from private.ingest_affiliate_conversion(
 'rewardful','evt-002',decode(repeat('33',32),'hex'),'click-workspace-a','conv-001',
 'sale','approved',120.00,'USD',12.00,'USD','2026-12-08T10:00:00Z');
 if v_result.outcome<>'accepted' then raise exception 'FAIL: valid transition rejected'; end if;
 if (select status from public.affiliate_conversions where external_conversion_id='conv-001')<>'approved'
 or (select status from public.affiliate_commissions where conversion_id=v_result.conversion_id)<>'approved' then raise exception 'FAIL: status update not atomic'; end if;
end $$;

-- Status-only provider events still advance an existing commission when amount is omitted.
do $$ declare v_result record; begin
 select * into v_result from private.ingest_affiliate_conversion(
 'rewardful','evt-002b',decode(repeat('39',32),'hex'),'click-workspace-a','conv-001',
 'sale','refunded',120.00,'USD',null,null,'2026-12-08T10:00:00Z');
 if v_result.outcome<>'accepted' then raise exception 'FAIL: status-only refund event rejected'; end if;
 if (select status from public.affiliate_conversions where external_conversion_id='conv-001')<>'refunded'
 or (select status from public.affiliate_commissions where conversion_id=v_result.conversion_id)<>'reversed' then
  raise exception 'FAIL: status-only event did not reverse commission';
 end if;
end $$;

-- Same conversion identity cannot be rebound to a click in another workspace.
do $$ begin
 begin
  perform * from private.ingest_affiliate_conversion(
  'rewardful','evt-identity-workspace',decode(repeat('3a',32),'hex'),'click-workspace-b','conv-001',
  'sale','refunded',120.00,'USD',12.00,'USD','2026-12-08T10:00:00Z');
  raise exception 'FAIL: conversion rebound to another tenant';
 exception when raise_exception then if sqlerrm<>'affiliate_postback_conversion_identity_conflict' then raise; end if; end;
 if exists(select 1 from private.affiliate_provider_event_receipts where provider_event_id='evt-identity-workspace') then
  raise exception 'FAIL: rejected identity receipt persisted';
 end if;
end $$;

-- Immutable conversion amount/currency and commission amount/currency cannot be silently overwritten.
do $$ begin
 begin
  perform * from private.ingest_affiliate_conversion(
  'rewardful','evt-identity-amount',decode(repeat('3b',32),'hex'),'click-workspace-a','conv-001',
  'sale','refunded',121.00,'USD',12.00,'USD','2026-12-08T10:00:00Z');
  raise exception 'FAIL: conversion amount mutation accepted';
 exception when raise_exception then if sqlerrm<>'affiliate_postback_conversion_identity_conflict' then raise; end if; end;
 if exists(select 1 from private.affiliate_provider_event_receipts where provider_event_id='evt-identity-amount') then
  raise exception 'FAIL: amount conflict receipt persisted';
 end if;
end $$;

do $$ begin
 begin
  perform * from private.ingest_affiliate_conversion(
  'rewardful','evt-identity-commission',decode(repeat('3c',32),'hex'),'click-workspace-a','conv-001',
  'sale','refunded',120.00,'USD',12.50,'USD','2026-12-08T10:00:00Z');
  raise exception 'FAIL: commission amount mutation accepted';
 exception when raise_exception then if sqlerrm<>'affiliate_postback_commission_identity_conflict' then raise; end if; end;
 if exists(select 1 from private.affiliate_provider_event_receipts where provider_event_id='evt-identity-commission') then
  raise exception 'FAIL: commission conflict receipt persisted';
 end if;
end $$;

-- Backward transition is rejected and receipt is rolled back.
do $$ begin
 begin
  perform * from private.ingest_affiliate_conversion(
  'rewardful','evt-003',decode(repeat('44',32),'hex'),'click-workspace-a','conv-001',
  'sale','pending',120.00,'USD',12.00,'USD','2026-12-08T10:00:00Z');
  raise exception 'FAIL: backward transition accepted';
 exception when raise_exception then if sqlerrm<>'affiliate_conversion_status_transition_invalid' then raise; end if; end;
 if exists(select 1 from private.affiliate_provider_event_receipts where provider_event_id='evt-003') then raise exception 'FAIL: rejected receipt persisted'; end if;
end $$;

-- Click whose campaign and offer cross workspaces is rejected before writes.
do $$ begin
 begin
  perform * from private.ingest_affiliate_conversion(
  'rewardful','evt-cross',decode(repeat('55',32),'hex'),'click-cross-workspace','conv-cross',
  'sale','pending',50.00,'USD',5.00,'USD','2026-12-08T10:00:00Z');
  raise exception 'FAIL: cross-workspace attribution accepted';
 exception when raise_exception then if sqlerrm<>'affiliate_postback_click_unresolved_or_workspace_mismatch' then raise; end if; end;
 if exists(select 1 from private.affiliate_provider_event_receipts where provider_event_id='evt-cross')
 or exists(select 1 from public.affiliate_conversions where external_conversion_id='conv-cross') then raise exception 'FAIL: cross-workspace partial writes'; end if;
end $$;

-- Test clicks cannot create financial conversions.
do $$ begin
 begin
  perform * from private.ingest_affiliate_conversion(
  'rewardful','evt-test',decode(repeat('66',32),'hex'),'click-test-only','conv-test',
  'sale','pending',10.00,'USD',1.00,'USD','2026-12-08T10:00:00Z');
  raise exception 'FAIL: test click accepted';
 exception when raise_exception then if sqlerrm<>'affiliate_postback_click_unresolved_or_workspace_mismatch' then raise; end if; end;
end $$;

-- Injected commission trigger above simulates a failure; receipt and conversion must roll back.
do $$ begin
 begin
  perform * from private.ingest_affiliate_conversion(
  'rewardful','evt-rollback',decode(repeat('77',32),'hex'),'click-workspace-a','conv-rollback',
  'sale','pending',42.00,'USD',13.37,'USD','2026-12-08T10:00:00Z');
  raise exception 'FAIL: simulated commission error did not abort';
 exception when raise_exception then if sqlerrm<>'simulated_commission_insert_failure' then raise; end if; end;
 if exists(select 1 from private.affiliate_provider_event_receipts where provider_event_id='evt-rollback')
 or exists(select 1 from public.affiliate_conversions where external_conversion_id='conv-rollback')
 or exists(select 1 from public.affiliate_commissions where amount=13.37) then raise exception 'FAIL: partial write survived rollback'; end if;
end $$;

-- Only the database owner changes provider configuration; the runtime role cannot.
reset role;
update private.affiliate_provider_ingress_allowlist set enabled=false where provider_id='rewardful';
set role service_role;
-- Disabled provider cannot write.
do $$ begin
 begin
  perform * from private.ingest_affiliate_conversion(
  'rewardful','evt-disabled',decode(repeat('88',32),'hex'),'click-workspace-a','conv-disabled',
  'sale','pending',10.00,'USD',1.00,'USD','2026-12-08T10:00:00Z');
  raise exception 'FAIL: disabled provider accepted';
 exception when raise_exception then if sqlerrm<>'affiliate_postback_provider_disabled' then raise; end if; end;
end $$;

-- Browser roles have neither RPC execution nor receipt-table access.
do $$
begin
 if has_function_privilege('authenticated','private.ingest_affiliate_conversion(text,text,bytea,text,text,text,text,numeric,text,numeric,text,timestamp with time zone)','EXECUTE')
 or has_function_privilege('anon','private.ingest_affiliate_conversion(text,text,bytea,text,text,text,text,numeric,text,numeric,text,timestamp with time zone)','EXECUTE') then raise exception 'FAIL: browser can execute RPC'; end if;
 if has_table_privilege('authenticated','private.affiliate_provider_event_receipts','SELECT')
 or has_table_privilege('authenticated','private.affiliate_provider_event_receipts','INSERT')
 or has_table_privilege('anon','private.affiliate_provider_event_receipts','SELECT') then raise exception 'FAIL: browser can access receipt table'; end if;
end $$;

reset role;
rollback;

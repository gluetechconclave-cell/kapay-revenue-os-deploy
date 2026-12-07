-- Isolated PostgreSQL 17 contract for workspace enrollment attribution + atomic postback v2.
\set ON_ERROR_STOP on
begin;
create role anon nologin nobypassrls;
create role authenticated nologin nobypassrls;
create role service_role nologin bypassrls;
create schema private;
create schema auth;
create table auth.users(id uuid primary key);
create function private.is_workspace_member(uuid) returns boolean language sql stable as $fn$ select true $fn$;
create function private.can_write_workspace(uuid) returns boolean language sql stable as $fn$ select true $fn$;
grant usage on schema private to authenticated,service_role;
grant usage on schema auth to authenticated;
grant execute on function private.is_workspace_member(uuid),private.can_write_workspace(uuid) to authenticated;

create table public.workspaces(id uuid primary key);
create table public.directions(id uuid primary key);
create table public.workspace_members(workspace_id uuid,user_id uuid);
create table public.affiliate_campaigns(
 id uuid primary key,workspace_id uuid not null,direction_id uuid not null,
 offer_id uuid,unique(workspace_id,id)
);
create table public.affiliate_tracking_links(
 id uuid primary key default gen_random_uuid(),workspace_id uuid,direction_id uuid not null,
 campaign_id uuid not null,offer_id uuid,status text not null default 'active',
 source text,medium text,campaign text,content text,term text
);
create table public.affiliate_clicks(
 id uuid primary key default gen_random_uuid(),workspace_id uuid,direction_id uuid,
 campaign_id uuid,offer_id uuid,workspace_offer_id uuid,tracking_link_id uuid,
 click_ref text not null unique,is_test boolean not null default false,
 source text,medium text,campaign text,content text,term text,
 clicked_at timestamptz,created_at timestamptz not null default now()
);
create table public.affiliate_conversions(
 id uuid primary key default gen_random_uuid(),workspace_id uuid not null,direction_id uuid not null,
 campaign_id uuid not null,offer_id uuid,workspace_offer_id uuid,click_id uuid not null,
 source text not null,external_conversion_id text not null,conversion_type text not null,status text not null,
 amount numeric(14,2),currency text not null,occurred_at timestamptz not null,
 created_at timestamptz not null default now(),unique(source,external_conversion_id),
 check(status in ('pending','approved','rejected','refunded')),
 check(conversion_type in ('lead','sale','trial','subscription','other')),check(amount>=0)
);
create table public.affiliate_commissions(
 id uuid primary key default gen_random_uuid(),workspace_id uuid not null,direction_id uuid not null,
 offer_id uuid,workspace_offer_id uuid,conversion_id uuid not null unique references public.affiliate_conversions(id),
 amount numeric(14,2) not null,currency text not null,status text not null,
 check(status in ('pending','approved','rejected','reversed','paid')),check(amount>=0)
);
\ir ../docs/sql/AFFILIATE-CATALOG-WORKSPACE-ENROLLMENT-DRAFT.sql
\ir ../docs/sql/AFFILIATE-ENROLLMENT-TRACKING-DRAFT.sql
\ir ../docs/sql/AFFILIATE-ENROLLMENT-POSTBACK-ATOMIC-DRAFT.sql

insert into public.workspaces values
 ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'),('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb');
insert into public.directions values
 ('dddddddd-dddd-4ddd-8ddd-dddddddddddd'),('eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee');
insert into public.affiliate_workspace_offers
 (id,workspace_id,direction_id,offer_name_snapshot,affiliate_url,enrollment_status,approved_at,terms_accepted_at)
values
 ('11000000-0000-4000-8000-000000000001','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','dddddddd-dddd-4ddd-8ddd-dddddddddddd','Offer A','https://aff.example/a','approved',now(),now()),
 ('11000000-0000-4000-8000-000000000002','bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb','eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee','Offer B','https://aff.example/b','approved',now(),now()),
 ('11000000-0000-4000-8000-000000000003','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','dddddddd-dddd-4ddd-8ddd-dddddddddddd','Pending Offer','https://aff.example/pending','applied',null,null);
insert into public.affiliate_campaigns(id,workspace_id,direction_id,offer_id,workspace_offer_id) values
 ('22000000-0000-4000-8000-000000000001','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','dddddddd-dddd-4ddd-8ddd-dddddddddddd',null,'11000000-0000-4000-8000-000000000001'),
 ('22000000-0000-4000-8000-000000000002','bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb','eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee',null,'11000000-0000-4000-8000-000000000002'),
 ('22000000-0000-4000-8000-000000000003','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','dddddddd-dddd-4ddd-8ddd-dddddddddddd',null,'11000000-0000-4000-8000-000000000003');

-- Tracking-link attribution is derived from campaign/enrollment, not caller fields.
insert into public.affiliate_tracking_links(id,workspace_id,direction_id,campaign_id,status,source,medium,campaign)
values
 ('33000000-0000-4000-8000-000000000001','bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb','eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee','22000000-0000-4000-8000-000000000001','active','newsletter','email','spring'),
 ('33000000-0000-4000-8000-000000000002',null,'eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee','22000000-0000-4000-8000-000000000002','active','newsletter','email','spring');
do $$
begin
 if (select workspace_id from public.affiliate_tracking_links where id='33000000-0000-4000-8000-000000000001')<>'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'
 or (select workspace_offer_id from public.affiliate_tracking_links where id='33000000-0000-4000-8000-000000000001')<>'11000000-0000-4000-8000-000000000001' then
  raise exception 'FAIL: tracking link trusted spoofed workspace/enrollment';
 end if;
 begin
  insert into public.affiliate_tracking_links(id,direction_id,campaign_id,status)
  values('33000000-0000-4000-8000-000000000003','dddddddd-dddd-4ddd-8ddd-dddddddddddd','22000000-0000-4000-8000-000000000003','active');
  raise exception 'FAIL: unapproved enrollment created tracking link';
 exception when raise_exception then
  if sqlerrm<>'affiliate_tracking_link_enrollment_not_approved' then raise; end if;
 end;
end $$;

insert into public.affiliate_clicks(tracking_link_id,click_ref)
values
 ('33000000-0000-4000-8000-000000000001','click-a'),
 ('33000000-0000-4000-8000-000000000002','click-b');
do $$
begin
 if (select workspace_id from public.affiliate_clicks where click_ref='click-a')<>'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'
 or (select workspace_offer_id from public.affiliate_clicks where click_ref='click-a')<>'11000000-0000-4000-8000-000000000001' then
  raise exception 'FAIL: click attribution not derived from tracking link';
 end if;
end $$;

do $admitad_default$ begin
 if (select enabled from private.affiliate_provider_ingress_allowlist where provider_id='admitad') is distinct from false then
  raise exception 'FAIL: Admitad must be disabled by default';
 end if;
end $admitad_default$;
update private.affiliate_provider_ingress_allowlist set enabled=true where provider_id in ('rewardful','admitad');
create function public.fail_test_commission_insert() returns trigger language plpgsql as $$
begin if new.amount=13.37 then raise exception 'simulated_commission_insert_failure'; end if; return new; end $$;
create trigger fail_test_commission_insert before insert on public.affiliate_commissions
for each row execute function public.fail_test_commission_insert();
set role service_role;

-- Valid event: receipt, conversion and commission share the enrollment derived from click.
do $$
declare v record;
begin
 select * into v from public.ingest_affiliate_conversion_v2(
 'rewardful','evt-a1',decode(repeat('11',32),'hex'),'click-a','conv-a1',
 'sale','pending',120.00,'USD',12.00,'USD','2026-12-08T10:00:00Z');
 if v.outcome<>'accepted' then raise exception 'FAIL: valid enrollment event rejected'; end if;
 if (select workspace_id from public.affiliate_conversions where id=v.conversion_id)<>'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'
 or (select workspace_offer_id from public.affiliate_conversions where id=v.conversion_id)<>'11000000-0000-4000-8000-000000000001'
 or (select workspace_offer_id from public.affiliate_commissions where conversion_id=v.conversion_id)<>'11000000-0000-4000-8000-000000000001' then
  raise exception 'FAIL: enrollment lineage not persisted end-to-end';
 end if;
end $$;

-- Admitad lead events may legitimately omit order/cart value; no fake zero is stored.
do $lead$ declare v record; begin
 select * into v from public.ingest_affiliate_conversion_v2(
 'admitad','action-101-rev1',decode(repeat('19',32),'hex'),'click-a','101',
 'lead','pending',null,'RUB',null,null,'2026-12-08T10:00:00Z');
 if v.outcome<>'accepted'
 or (select amount from public.affiliate_conversions where id=v.conversion_id) is not null
 or exists(select 1 from public.affiliate_commissions where conversion_id=v.conversion_id) then
  raise exception 'FAIL: lead without cart value was not stored safely';
 end if;
end $lead$;

-- Duplicate delivery is idempotent; a changed digest conflicts.
do $dup$ declare v record; begin
 select * into v from public.ingest_affiliate_conversion_v2(
 'rewardful','evt-a1',decode(repeat('11',32),'hex'),'click-a','conv-a1',
 'sale','pending',120.00,'USD',12.00,'USD','2026-12-08T10:00:00Z');
 if v.outcome<>'duplicate' then raise exception 'FAIL: exact duplicate not deduplicated'; end if;
 select * into v from public.ingest_affiliate_conversion_v2(
 'rewardful','evt-a1',decode(repeat('22',32),'hex'),'click-a','conv-a1',
 'sale','approved',120.00,'USD',12.00,'USD','2026-12-08T10:00:00Z');
 if v.outcome<>'conflict' then raise exception 'FAIL: digest conflict not detected'; end if;
end $dup$;

-- Lifecycle status-only event updates conversion and commission without changing financial identity.
do $$ declare v record; begin
 select * into v from public.ingest_affiliate_conversion_v2(
 'rewardful','evt-a2',decode(repeat('33',32),'hex'),'click-a','conv-a1',
 'sale','approved',120.00,'USD',null,null,'2026-12-08T10:00:00Z');
 if v.outcome<>'accepted'
 or (select status from public.affiliate_conversions where id=v.conversion_id)<>'approved'
 or (select status from public.affiliate_commissions where conversion_id=v.conversion_id)<>'approved' then
  raise exception 'FAIL: status-only lifecycle update failed';
 end if;
 select * into v from public.ingest_affiliate_conversion_v2(
 'rewardful','evt-a3',decode(repeat('44',32),'hex'),'click-a','conv-a1',
 'sale','refunded',120.00,'USD',null,null,'2026-12-08T10:00:00Z');
 if v.outcome<>'accepted'
 or (select status from public.affiliate_commissions where conversion_id=v.conversion_id)<>'reversed' then
  raise exception 'FAIL: refund status failed';
 end if;
end $$;

-- The same conversion cannot be replayed against a click from another workspace.
do $body$ begin
 begin
  perform * from public.ingest_affiliate_conversion_v2(
  'rewardful','evt-cross',decode(repeat('55',32),'hex'),'click-b','conv-a1',
  'sale','pending',120.00,'USD',12.00,'USD','2026-12-08T10:00:00Z');
  raise exception 'FAIL: cross-workspace conversion identity accepted';
 exception when raise_exception then
  if sqlerrm<>'affiliate_postback_conversion_identity_conflict' then raise; end if;
 end;
end $body$;
-- Unknown click references are rejected without creating receipts or conversions.
do $body$ begin
 begin
  perform * from public.ingest_affiliate_conversion_v2(
  'rewardful','evt-unknown',decode(repeat('56',32),'hex'),'not-a-click','conv-unknown',
  'sale','pending',50.00,'USD',5.00,'USD','2026-12-08T10:00:00Z');
  raise exception 'FAIL: unknown click accepted';
 exception when raise_exception then
  if sqlerrm<>'affiliate_postback_click_unresolved_or_workspace_mismatch' then raise; end if;
 end;
 if exists(select 1 from private.affiliate_provider_event_receipts where provider_event_id='evt-unknown') then
  raise exception 'FAIL: rejected event receipt persisted';
 end if;
end $body$;

-- A legacy/test marker cannot create a financial event.
reset role;
alter table public.affiliate_clicks disable trigger affiliate_click_derive_enrollment;
insert into public.affiliate_clicks(id,workspace_id,direction_id,campaign_id,offer_id,workspace_offer_id,tracking_link_id,click_ref,is_test)
values ('44000000-0000-4000-8000-000000000099','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',
 'dddddddd-dddd-4ddd-8ddd-dddddddddddd','22000000-0000-4000-8000-000000000001',null,
 '11000000-0000-4000-8000-000000000001','33000000-0000-4000-8000-000000000001','click-test',true);
alter table public.affiliate_clicks enable trigger affiliate_click_derive_enrollment;
set role service_role;
do $body$ begin
 begin
  perform * from public.ingest_affiliate_conversion_v2(
  'rewardful','evt-test',decode(repeat('66',32),'hex'),'click-test','conv-test',
  'sale','pending',10.00,'USD',1.00,'USD','2026-12-08T10:00:00Z');
  raise exception 'FAIL: test click accepted';
 exception when raise_exception then
  if sqlerrm<>'affiliate_postback_click_unresolved_or_workspace_mismatch' then raise; end if;
 end;
end $body$;
reset role;
update private.affiliate_provider_ingress_allowlist set enabled=false where provider_id='rewardful';
set role service_role;
do $$ begin
 begin
  perform * from public.ingest_affiliate_conversion_v2(
  'rewardful','evt-disabled',decode(repeat('77',32),'hex'),'click-b','conv-disabled',
  'sale','pending',10.00,'USD',1.00,'USD','2026-12-08T10:00:00Z');
  raise exception 'FAIL: disabled provider accepted';
 exception when raise_exception then
  if sqlerrm<>'affiliate_postback_provider_disabled' then raise; end if;
 end;
end $$;

-- Injected commission failure rolls back receipt + conversion.
reset role;
update private.affiliate_provider_ingress_allowlist set enabled=true where provider_id='rewardful';
set role service_role;
do $body$ begin
 begin
  perform * from public.ingest_affiliate_conversion_v2(
  'rewardful','evt-rollback',decode(repeat('88',32),'hex'),'click-a','conv-rollback',
  'sale','pending',42.00,'USD',13.37,'USD','2026-12-08T10:00:00Z');
  raise exception 'FAIL: simulated commission failure did not abort';
 exception when raise_exception then
  if sqlerrm<>'simulated_commission_insert_failure' then raise; end if;
 end;
 if exists(select 1 from private.affiliate_provider_event_receipts where provider_event_id='evt-rollback')
 or exists(select 1 from public.affiliate_conversions where external_conversion_id='conv-rollback') then
  raise exception 'FAIL: partial financial transaction survived';
 end if;
end $body$;

-- Admitad is registered in the allowlist but remains disabled until OAuth and sandbox verification.
reset role;
update private.affiliate_provider_ingress_allowlist set enabled=false where provider_id='admitad';
do $admitad_disabled$ begin
 if (select enabled from private.affiliate_provider_ingress_allowlist where provider_id='admitad') is distinct from false then
  raise exception 'FAIL: Admitad must remain disabled after contract test';
 end if;
end $admitad_disabled$;

-- Browser roles cannot invoke the ingestion RPC or read provider receipts.
reset role;
do $$
begin
 if has_function_privilege('authenticated','public.ingest_affiliate_conversion_v2(text,text,bytea,text,text,text,text,numeric,text,numeric,text,timestamp with time zone)','EXECUTE')
 or has_function_privilege('anon','public.ingest_affiliate_conversion_v2(text,text,bytea,text,text,text,text,numeric,text,numeric,text,timestamp with time zone)','EXECUTE')
 or has_function_privilege('service_role','private.ingest_affiliate_conversion_v2(text,text,bytea,text,text,text,text,numeric,text,numeric,text,timestamp with time zone)','EXECUTE') then
  raise exception 'FAIL: private ingestion function is exposed outside its owner';
 end if;
 if has_table_privilege('authenticated','private.affiliate_provider_event_receipts','SELECT')
 or has_table_privilege('anon','private.affiliate_provider_event_receipts','SELECT') then
  raise exception 'FAIL: browser role can directly read provider receipts';
 end if;
 if not has_table_privilege('service_role','private.affiliate_provider_event_receipts','SELECT')
 or has_table_privilege('service_role','private.affiliate_provider_event_receipts','INSERT')
 or has_table_privilege('service_role','private.affiliate_provider_event_receipts','UPDATE') then
  raise exception 'FAIL: service role receipt privileges are not read-only';
 end if;
 if not has_function_privilege('service_role','public.ingest_affiliate_conversion_v2(text,text,bytea,text,text,text,text,numeric,text,numeric,text,timestamp with time zone)','EXECUTE') then
  raise exception 'FAIL: service role cannot invoke secured ingestion RPC';
 end if;
end $$;
rollback;

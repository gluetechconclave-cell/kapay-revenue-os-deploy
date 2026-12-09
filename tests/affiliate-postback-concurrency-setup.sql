-- Disposable PostgreSQL 17 concurrency fixture. Never run against shared/Production databases.
\set ON_ERROR_STOP on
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

insert into public.workspaces values ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa');
insert into public.affiliate_offers values
 ('10000000-0000-4000-8000-000000000001','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','dddddddd-dddd-4ddd-8ddd-dddddddddddd');
insert into public.affiliate_campaigns values
 ('20000000-0000-4000-8000-000000000001','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','dddddddd-dddd-4ddd-8ddd-dddddddddddd','10000000-0000-4000-8000-000000000001');
insert into public.affiliate_clicks(id,workspace_id,direction_id,campaign_id,offer_id,click_ref,is_test) values
 ('30000000-0000-4000-8000-000000000001','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','dddddddd-dddd-4ddd-8ddd-dddddddddddd','20000000-0000-4000-8000-000000000001','10000000-0000-4000-8000-000000000001','concurrency-click',false);
update private.affiliate_provider_ingress_allowlist set enabled=true where provider_id='rewardful';
create table public.concurrency_barrier(case_key text not null,worker text not null,primary key(case_key,worker));
create function public.fail_test_commission_insert() returns trigger language plpgsql as $$
begin if new.amount=13.37 then raise exception 'simulated_commission_insert_failure'; end if; return new; end $$;
create trigger fail_test_commission_insert before insert on public.affiliate_commissions
for each row execute function public.fail_test_commission_insert();

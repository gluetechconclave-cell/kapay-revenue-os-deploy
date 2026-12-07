-- Isolated PostgreSQL 17 contract for tracking-link, click and conversion tenancy.
-- CI-only fixture. Never connects to Supabase or Production.
\set ON_ERROR_STOP on
begin;

create role anon nologin nobypassrls;
create role authenticated nologin nobypassrls;
create role service_role nologin bypassrls;
create schema auth;
create schema private;
create table auth.users(id uuid primary key);
create function auth.uid() returns uuid language sql stable set search_path=''
as $fn$ select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid $fn$;
grant usage on schema auth to authenticated;
grant execute on function auth.uid() to authenticated;

create table public.directions(id uuid primary key);
insert into public.directions values
 ('dddddddd-dddd-4ddd-8ddd-dddddddddddd'),
 ('eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee');
create table public.workspaces(id uuid primary key,name text not null,kind text not null,owner_user_id uuid not null references auth.users(id));
create table private.workspace_memberships(workspace_id uuid not null references public.workspaces(id),user_id uuid not null references auth.users(id),role text not null,status text not null,primary key(workspace_id,user_id));
create function private.is_workspace_member(p_workspace_id uuid) returns boolean language sql stable security definer set search_path=''
as $fn$ select exists(select 1 from private.workspace_memberships m where m.workspace_id=p_workspace_id and m.user_id=(select auth.uid()) and m.status='active') $fn$;
create function private.can_write_workspace(p_workspace_id uuid) returns boolean language sql stable security definer set search_path=''
as $fn$ select exists(select 1 from private.workspace_memberships m where m.workspace_id=p_workspace_id and m.user_id=(select auth.uid()) and m.status='active' and m.role in ('owner','admin','manager','operator')) $fn$;
grant execute on function private.is_workspace_member(uuid),private.can_write_workspace(uuid) to authenticated;

create table private.direction_memberships(user_id uuid,direction_id uuid,can_edit boolean,primary key(user_id,direction_id));
create function private.has_direction_access(p_direction_id uuid) returns boolean language sql stable security definer set search_path=''
as $fn$ select exists(select 1 from private.direction_memberships m where m.user_id=(select auth.uid()) and m.direction_id=p_direction_id) $fn$;
create function private.can_edit_direction(p_direction_id uuid) returns boolean language sql stable security definer set search_path=''
as $fn$ select exists(select 1 from private.direction_memberships m where m.user_id=(select auth.uid()) and m.direction_id=p_direction_id and m.can_edit) $fn$;

create table public.affiliate_offers(id uuid primary key,direction_id uuid not null references public.directions(id));
insert into public.affiliate_offers values
 ('60000000-0000-4000-8000-000000000001','dddddddd-dddd-4ddd-8ddd-dddddddddddd'),
 ('60000000-0000-4000-8000-000000000002','eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee');
create table public.affiliate_campaigns(id uuid primary key,direction_id uuid not null references public.directions(id),offer_id uuid references public.affiliate_offers(id),name text not null,channel text not null,budget numeric not null default 0,budget_currency char(3) not null default 'USD',status text not null default 'draft',workspace_id uuid);
create unique index affiliate_campaigns_workspace_id_id_uidx on public.affiliate_campaigns(workspace_id,id);
create table public.affiliate_tracking_links(
 id uuid primary key,direction_id uuid not null references public.directions(id),campaign_id uuid references public.affiliate_campaigns(id),
 offer_id uuid,label text not null,tracking_id text not null unique,destination_url text not null,tracking_url text,
 channel text,source text,medium text,campaign text,content text,term text,status text not null default 'draft',
 verified_at timestamptz,notes text,created_by uuid,created_at timestamptz not null default now(),updated_at timestamptz not null default now(),
 click_id_parameter text,workspace_id uuid
);
create table public.affiliate_clicks(
 id uuid primary key,direction_id uuid not null references public.directions(id),campaign_id uuid references public.affiliate_campaigns(id),
 offer_id uuid,click_ref text not null unique,clicked_at timestamptz not null default now(),source text,medium text,campaign text,
 content text,term text,country_code char(2),device_type text,landing_path text,referrer_host text,
 is_test boolean not null default false,created_at timestamptz not null default now(),workspace_id uuid,tracking_link_id uuid
);
create table public.affiliate_conversions(
 id uuid primary key,direction_id uuid not null references public.directions(id),campaign_id uuid references public.affiliate_campaigns(id),
 offer_id uuid,click_id uuid,external_conversion_id text,conversion_type text not null default 'sale',
 occurred_at timestamptz not null default now(),amount numeric,currency char(3),status text not null default 'pending',
 source text,notes text,created_at timestamptz not null default now(),workspace_id uuid,idempotency_key text,
 constraint affiliate_conversions_offer_id_external_conversion_id_key unique(offer_id,external_conversion_id)
);

alter table public.affiliate_campaigns enable row level security;
create policy campaign_direction_select on public.affiliate_campaigns for select to authenticated using((select private.has_direction_access(direction_id)));
create policy campaign_direction_insert on public.affiliate_campaigns for insert to authenticated with check((select private.can_edit_direction(direction_id)));
create policy campaign_direction_update on public.affiliate_campaigns for update to authenticated using((select private.can_edit_direction(direction_id))) with check((select private.can_edit_direction(direction_id)));
create policy campaign_direction_delete on public.affiliate_campaigns for delete to authenticated using((select private.can_edit_direction(direction_id)));

alter table public.affiliate_tracking_links enable row level security;
create policy links_direction_select on public.affiliate_tracking_links for select to authenticated using((select private.has_direction_access(direction_id)));
create policy links_direction_insert on public.affiliate_tracking_links for insert to authenticated with check((select private.can_edit_direction(direction_id)));
create policy links_direction_update on public.affiliate_tracking_links for update to authenticated using((select private.can_edit_direction(direction_id))) with check((select private.can_edit_direction(direction_id)));
create policy links_direction_delete on public.affiliate_tracking_links for delete to authenticated using((select private.can_edit_direction(direction_id)));

alter table public.affiliate_clicks enable row level security;
create policy clicks_direction_select on public.affiliate_clicks for select to authenticated using((select private.has_direction_access(direction_id)));
create policy clicks_direction_insert on public.affiliate_clicks for insert to authenticated with check((select private.can_edit_direction(direction_id)));
create policy clicks_direction_update on public.affiliate_clicks for update to authenticated using((select private.can_edit_direction(direction_id))) with check((select private.can_edit_direction(direction_id)));
create policy clicks_direction_delete on public.affiliate_clicks for delete to authenticated using((select private.can_edit_direction(direction_id)));

alter table public.affiliate_conversions enable row level security;
create policy conversions_direction_select on public.affiliate_conversions for select to authenticated using((select private.has_direction_access(direction_id)));
create policy conversions_direction_insert on public.affiliate_conversions for insert to authenticated with check((select private.can_edit_direction(direction_id)));
create policy conversions_direction_update on public.affiliate_conversions for update to authenticated using((select private.can_edit_direction(direction_id))) with check((select private.can_edit_direction(direction_id)));
create policy conversions_direction_delete on public.affiliate_conversions for delete to authenticated using((select private.can_edit_direction(direction_id)));

grant select,insert,update,delete on public.affiliate_campaigns,public.affiliate_tracking_links,public.affiliate_clicks,public.affiliate_conversions to authenticated;
grant select,insert,update,delete on public.affiliate_tracking_links,public.affiliate_clicks,public.affiliate_conversions to service_role;

\i docs/sql/AFFILIATE-TRACKING-EVENTS-TENANT-DRAFT.sql

insert into auth.users values
 ('11111111-1111-4111-8111-111111111111'),
 ('22222222-2222-4222-8222-222222222222'),
 ('33333333-3333-4333-8333-333333333333');
insert into public.workspaces values
 ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','A','organization','11111111-1111-4111-8111-111111111111'),
 ('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb','B','organization','22222222-2222-4222-8222-222222222222');
insert into private.workspace_memberships values
 ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','11111111-1111-4111-8111-111111111111','owner','active'),
 ('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb','22222222-2222-4222-8222-222222222222','owner','active'),
 ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','33333333-3333-4333-8333-333333333333','analyst','active');
insert into private.direction_memberships values
 ('11111111-1111-4111-8111-111111111111','dddddddd-dddd-4ddd-8ddd-dddddddddddd',true),
 ('22222222-2222-4222-8222-222222222222','dddddddd-dddd-4ddd-8ddd-dddddddddddd',true),
 ('33333333-3333-4333-8333-333333333333','dddddddd-dddd-4ddd-8ddd-dddddddddddd',false);
insert into public.affiliate_campaigns(id,direction_id,offer_id,name,channel,budget,budget_currency,status,workspace_id)
values('10000000-0000-4000-8000-000000000001','dddddddd-dddd-4ddd-8ddd-dddddddddddd','60000000-0000-4000-8000-000000000001','A campaign','social',0,'USD','draft','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'),
      ('10000000-0000-4000-8000-000000000002','dddddddd-dddd-4ddd-8ddd-dddddddddddd','60000000-0000-4000-8000-000000000001','B campaign','social',0,'USD','draft','bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb');

-- Owner creates a link; forged workspace_id is replaced from campaign.
set local role authenticated;
select set_config('request.jwt.claim.sub','11111111-1111-4111-8111-111111111111',true);
insert into public.affiliate_tracking_links(id,direction_id,campaign_id,offer_id,label,tracking_id,destination_url,status,workspace_id,source,medium,campaign,content,term)
values('30000000-0000-4000-8000-000000000001','dddddddd-dddd-4ddd-8ddd-dddddddddddd','10000000-0000-4000-8000-000000000001',null,'A link','track-a','https://example.test/a','active','bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb','newsletter','email','spring-launch','hero','brand');
do $owner$
declare n integer;
begin
 select count(*) into n from public.affiliate_tracking_links where id='30000000-0000-4000-8000-000000000001' and workspace_id='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'
   and offer_id='60000000-0000-4000-8000-000000000001';
 if n<>1 then raise exception 'FAIL: link workspace/offer derivation'; end if;
 begin
   insert into public.affiliate_tracking_links(id,direction_id,campaign_id,offer_id,label,tracking_id,destination_url)
   values('30000000-0000-4000-8000-000000000004','dddddddd-dddd-4ddd-8ddd-dddddddddddd','10000000-0000-4000-8000-000000000001','60000000-0000-4000-8000-000000000002','Wrong offer','track-wrong','https://example.test');
   raise exception 'FAIL: cross-direction offer accepted';
 exception when raise_exception then
   if sqlerrm='FAIL: cross-direction offer accepted' then raise; end if;
 end;
 begin
   insert into public.affiliate_tracking_links(id,direction_id,label,tracking_id,destination_url,workspace_id)
   values('30000000-0000-4000-8000-000000000002','dddddddd-dddd-4ddd-8ddd-dddddddddddd','No campaign','track-null','https://example.test','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa');
   raise exception 'FAIL: workspace link without campaign accepted';
 exception when raise_exception then
   if sqlerrm='FAIL: workspace link without campaign accepted' then raise; end if;
 end;
end
$owner$;
reset role;

-- Server runtime inserts click. Trigger derives all ownership and campaign fields.
set local role service_role;
insert into public.affiliate_clicks(id,direction_id,tracking_link_id,click_ref,campaign_id,offer_id,source,medium,campaign,content,term,is_test)
values('40000000-0000-4000-8000-000000000001','bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb','30000000-0000-4000-8000-000000000001','server-click-a','10000000-0000-4000-8000-000000000002',null,'forged-source','forged-medium','forged-campaign','forged-content','forged-term',true);
do $server$
declare n integer;
begin
 select count(*) into n from public.affiliate_clicks
 where id='40000000-0000-4000-8000-000000000001'
   and workspace_id='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'
   and direction_id='dddddddd-dddd-4ddd-8ddd-dddddddddddd'
   and campaign_id='10000000-0000-4000-8000-000000000001'
   and offer_id='60000000-0000-4000-8000-000000000001'
   and source='newsletter' and medium='email' and campaign='spring-launch'
   and content='hero' and term='brand' and is_test=false;
 if n<>1 then raise exception 'FAIL: click ownership/UTM derivation'; end if;

 insert into public.affiliate_conversions(id,direction_id,click_id,conversion_type,idempotency_key,amount,currency)
 values('50000000-0000-4000-8000-000000000001','bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb','40000000-0000-4000-8000-000000000001','sale','network-a:conversion-1',25,'USD');
 select count(*) into n from public.affiliate_conversions
 where id='50000000-0000-4000-8000-000000000001'
   and workspace_id='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'
   and direction_id='dddddddd-dddd-4ddd-8ddd-dddddddddddd'
   and campaign_id='10000000-0000-4000-8000-000000000001'
   and offer_id='60000000-0000-4000-8000-000000000001';
 if n<>1 then raise exception 'FAIL: conversion ownership derivation'; end if;

 begin
   update public.affiliate_clicks set source='tampered'
   where id='40000000-0000-4000-8000-000000000001';
   raise exception 'FAIL: click event update accepted';
 exception when raise_exception then
   if sqlerrm='FAIL: click event update accepted' then raise; end if;
 end;
 begin
   delete from public.affiliate_clicks where id='40000000-0000-4000-8000-000000000001';
   raise exception 'FAIL: click event delete accepted';
 exception when raise_exception then
   if sqlerrm='FAIL: click event delete accepted' then raise; end if;
 end;

 begin
   insert into public.affiliate_conversions(id,direction_id,click_id,conversion_type,idempotency_key)
   values('50000000-0000-4000-8000-000000000002','dddddddd-dddd-4ddd-8ddd-dddddddddddd','40000000-0000-4000-8000-000000000001','sale','network-a:conversion-1');
   raise exception 'FAIL: duplicate idempotency key accepted';
 exception when unique_violation then null;
 end;
end
$server$;
reset role;

-- Browser cannot create or mutate event rows, even with direction edit access.
set local role authenticated;
select set_config('request.jwt.claim.sub','11111111-1111-4111-8111-111111111111',true);
do $browser$
begin
 begin
   insert into public.affiliate_clicks(id,direction_id,tracking_link_id,click_ref)
   values('40000000-0000-4000-8000-000000000002','dddddddd-dddd-4ddd-8ddd-dddddddddddd','30000000-0000-4000-8000-000000000001','browser-click');
   raise exception 'FAIL: browser click insert accepted';
 exception when insufficient_privilege then null;
 end;
 begin
   insert into public.affiliate_conversions(id,direction_id,click_id,conversion_type,idempotency_key)
   values('50000000-0000-4000-8000-000000000003','dddddddd-dddd-4ddd-8ddd-dddddddddddd','40000000-0000-4000-8000-000000000001','sale','browser-conversion');
   raise exception 'FAIL: browser conversion insert accepted';
 exception when insufficient_privilege then null;
 end;
end
$browser$;
reset role;

-- Analyst sees only workspace A events and cannot create links.
set local role authenticated;
select set_config('request.jwt.claim.sub','33333333-3333-4333-8333-333333333333',true);
do $analyst$
declare n integer;
begin
 select count(*) into n from public.affiliate_clicks;
 if n<>1 then raise exception 'FAIL: analyst event visibility'; end if;
 begin
   insert into public.affiliate_tracking_links(id,direction_id,campaign_id,label,tracking_id,destination_url)
   values('30000000-0000-4000-8000-000000000003','dddddddd-dddd-4ddd-8ddd-dddddddddddd','10000000-0000-4000-8000-000000000001','Analyst','track-analyst','https://example.test');
   raise exception 'FAIL: analyst link write accepted';
 exception when insufficient_privilege then null;
 end;
end
$analyst$;
reset role;

rollback;

-- Isolated PostgreSQL 17 contract for affiliate campaign/content workspace boundary.
-- This test runs in CI only. It does not connect to Supabase or Production.
\set ON_ERROR_STOP on
begin;

create role anon nologin nobypassrls;
create role authenticated nologin nobypassrls;
create schema auth;
create schema private;
create table auth.users(id uuid primary key);
create function auth.uid() returns uuid language sql stable set search_path=''
as $fn$ select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid $fn$;
grant usage on schema auth to authenticated;
grant execute on function auth.uid() to authenticated;

create table public.directions(id uuid primary key);
insert into public.directions values ('dddddddd-dddd-4ddd-8ddd-dddddddddddd');
create table public.workspaces(
 id uuid primary key, name text not null, kind text not null,
 owner_user_id uuid not null references auth.users(id)
);
create table private.workspace_memberships(
 workspace_id uuid not null references public.workspaces(id),
 user_id uuid not null references auth.users(id),
 role text not null,status text not null,
 primary key(workspace_id,user_id)
);
create function private.is_workspace_member(p_workspace_id uuid)
returns boolean language sql stable security definer set search_path=''
as $fn$ select exists(select 1 from private.workspace_memberships m where m.workspace_id=p_workspace_id and m.user_id=(select auth.uid()) and m.status='active') $fn$;
create function private.can_write_workspace(p_workspace_id uuid)
returns boolean language sql stable security definer set search_path=''
as $fn$ select exists(select 1 from private.workspace_memberships m where m.workspace_id=p_workspace_id and m.user_id=(select auth.uid()) and m.status='active' and m.role in ('owner','admin','manager','operator')) $fn$;
grant execute on function private.is_workspace_member(uuid),private.can_write_workspace(uuid) to authenticated;

create table private.direction_memberships(user_id uuid,direction_id uuid,can_edit boolean,primary key(user_id,direction_id));
create function private.has_direction_access(p_direction_id uuid)
returns boolean language sql stable security definer set search_path=''
as $fn$ select exists(select 1 from private.direction_memberships m where m.user_id=(select auth.uid()) and m.direction_id=p_direction_id) $fn$;
create function private.can_edit_direction(p_direction_id uuid)
returns boolean language sql stable security definer set search_path=''
as $fn$ select exists(select 1 from private.direction_memberships m where m.user_id=(select auth.uid()) and m.direction_id=p_direction_id and m.can_edit) $fn$;

create table public.affiliate_campaigns(
 id uuid primary key,direction_id uuid not null references public.directions(id),
 offer_id uuid,name text not null,channel text not null,budget numeric not null default 0,
 budget_currency char(3) not null default 'USD',status text not null default 'draft'
);
create table public.affiliate_content(
 id uuid primary key,direction_id uuid not null references public.directions(id),
 campaign_id uuid references public.affiliate_campaigns(id),offer_id uuid,title text not null,
 content_type text not null,disclosure_required boolean not null default false,
 disclosure_checked boolean not null default false,status text not null default 'draft'
);

-- Existing direction policies remain permissive and must intersect with tenant policies.
alter table public.affiliate_campaigns enable row level security;
create policy campaign_legacy_select on public.affiliate_campaigns for select to authenticated using((select private.has_direction_access(direction_id)));
create policy campaign_legacy_insert on public.affiliate_campaigns for insert to authenticated with check((select private.can_edit_direction(direction_id)));
create policy campaign_legacy_update on public.affiliate_campaigns for update to authenticated using((select private.can_edit_direction(direction_id))) with check((select private.can_edit_direction(direction_id)));
create policy campaign_legacy_delete on public.affiliate_campaigns for delete to authenticated using((select private.can_edit_direction(direction_id)));
alter table public.affiliate_content enable row level security;
create policy content_legacy_select on public.affiliate_content for select to authenticated using((select private.has_direction_access(direction_id)));
create policy content_legacy_insert on public.affiliate_content for insert to authenticated with check((select private.can_edit_direction(direction_id)));
create policy content_legacy_update on public.affiliate_content for update to authenticated using((select private.can_edit_direction(direction_id))) with check((select private.can_edit_direction(direction_id)));
create policy content_legacy_delete on public.affiliate_content for delete to authenticated using((select private.can_edit_direction(direction_id)));
grant select,insert,update,delete on public.affiliate_campaigns,public.affiliate_content to authenticated;

\i docs/sql/AFFILIATE-CAMPAIGN-CONTENT-TENANT-DRAFT.sql

insert into auth.users values
 ('11111111-1111-4111-8111-111111111111'),
 ('22222222-2222-4222-8222-222222222222'),
 ('33333333-3333-4333-8333-333333333333');
insert into public.workspaces values
 ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','Tenant A','organization','11111111-1111-4111-8111-111111111111'),
 ('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb','Tenant B','organization','22222222-2222-4222-8222-222222222222');
insert into private.workspace_memberships values
 ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','11111111-1111-4111-8111-111111111111','owner','active'),
 ('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb','22222222-2222-4222-8222-222222222222','owner','active'),
 ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','33333333-3333-4333-8333-333333333333','analyst','active');
insert into private.direction_memberships values
 ('11111111-1111-4111-8111-111111111111','dddddddd-dddd-4ddd-8ddd-dddddddddddd',true),
 ('22222222-2222-4222-8222-222222222222','dddddddd-dddd-4ddd-8ddd-dddddddddddd',true),
 ('33333333-3333-4333-8333-333333333333','dddddddd-dddd-4ddd-8ddd-dddddddddddd',false);
insert into public.affiliate_campaigns(id,direction_id,name,channel,workspace_id) values
 ('10000000-0000-4000-8000-000000000001','dddddddd-dddd-4ddd-8ddd-dddddddddddd','A campaign','social','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'),
 ('10000000-0000-4000-8000-000000000002','dddddddd-dddd-4ddd-8ddd-dddddddddddd','B campaign','social','bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb');
insert into public.affiliate_content(id,direction_id,campaign_id,title,content_type,workspace_id) values
 ('20000000-0000-4000-8000-000000000001','dddddddd-dddd-4ddd-8ddd-dddddddddddd','10000000-0000-4000-8000-000000000001','A content','post','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'),
 ('20000000-0000-4000-8000-000000000002','dddddddd-dddd-4ddd-8ddd-dddddddddddd','10000000-0000-4000-8000-000000000002','B content','post','bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb');

set local role authenticated;
select set_config('request.jwt.claim.sub','11111111-1111-4111-8111-111111111111',true);
do $owner$
declare n integer;
begin
 select count(*) into n from public.affiliate_campaigns;
 if n<>1 then raise exception 'FAIL: campaign isolation'; end if;
 select count(*) into n from public.affiliate_content;
 if n<>1 then raise exception 'FAIL: content isolation'; end if;

 -- Campaign-linked content derives workspace from parent, ignoring forged client input.
 insert into public.affiliate_content(id,direction_id,campaign_id,title,content_type,workspace_id)
 values('20000000-0000-4000-8000-000000000003','dddddddd-dddd-4ddd-8ddd-dddddddddddd',
        '10000000-0000-4000-8000-000000000001','Derived','post','bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb');
 select count(*) into n from public.affiliate_content
 where id='20000000-0000-4000-8000-000000000003' and workspace_id='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa';
 if n<>1 then raise exception 'FAIL: content workspace was not derived'; end if;

 -- A user cannot attach content to another workspace's campaign.
 begin
   insert into public.affiliate_content(id,direction_id,campaign_id,title,content_type)
   values('20000000-0000-4000-8000-000000000004','dddddddd-dddd-4ddd-8ddd-dddddddddddd',
          '10000000-0000-4000-8000-000000000002','Cross tenant','post');
   raise exception 'FAIL: cross-workspace campaign link accepted';
 exception when insufficient_privilege then null;
 end;
end
$owner$;
reset role;

set local role authenticated;
select set_config('request.jwt.claim.sub','33333333-3333-4333-8333-333333333333',true);
do $analyst$
declare n integer;
begin
 select count(*) into n from public.affiliate_campaigns;
 if n<>1 then raise exception 'FAIL: analyst campaign read'; end if;
 begin
   insert into public.affiliate_campaigns(id,direction_id,name,channel,workspace_id)
   values('10000000-0000-4000-8000-000000000003','dddddddd-dddd-4ddd-8ddd-dddddddddddd','Analyst','social','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa');
   raise exception 'FAIL: analyst campaign write accepted';
 exception when insufficient_privilege then null;
 end;
end
$analyst$;
reset role;

update private.workspace_memberships set status='suspended'
where workspace_id='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa' and user_id='33333333-3333-4333-8333-333333333333';
set local role authenticated;
select set_config('request.jwt.claim.sub','33333333-3333-4333-8333-333333333333',true);
do $suspended$
declare n integer;
begin
 select count(*) into n from public.affiliate_campaigns;
 if n<>0 then raise exception 'FAIL: suspended analyst retains campaign access'; end if;
end
$suspended$;
reset role;

rollback;

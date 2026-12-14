-- Isolated PostgreSQL 17 contract aligned to WORKSPACE-IDENTITY-CORE-DRAFT helpers.
-- Regression covers migration from workspace-wide offer uniqueness to per-direction enrollment.
\set ON_ERROR_STOP on
begin;
create role anon nologin nobypassrls;
create role authenticated nologin nobypassrls;
create role service_role nologin bypassrls;
create schema auth;
create schema private;
create table auth.users(id uuid primary key);
create function auth.uid() returns uuid language sql stable as $$
 select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid
$$;
create table public.workspaces(id uuid primary key);
create table public.directions(id uuid primary key);
create table private.workspace_memberships(
 workspace_id uuid not null references public.workspaces(id),
 user_id uuid not null references auth.users(id),
 role text not null check(role in ('owner','admin','manager','operator','analyst','finance_viewer')),
 status text not null default 'active' check(status in ('invited','active','suspended')),
 primary key(workspace_id,user_id)
);
alter table private.workspace_memberships enable row level security;
revoke all on private.workspace_memberships from public,anon,authenticated;
grant usage on schema private to authenticated;
grant usage on schema auth to authenticated;
grant execute on function auth.uid() to authenticated;

-- Same narrow, database-derived membership predicates as the workspace identity draft.
create function private.is_workspace_member(p_workspace_id uuid)
returns boolean language sql stable security definer set search_path=''
as $$
 select exists(select 1 from private.workspace_memberships wm
  where wm.workspace_id=p_workspace_id and wm.user_id=(select auth.uid()) and wm.status='active')
$$;
create function private.can_write_workspace(p_workspace_id uuid)
returns boolean language sql stable security definer set search_path=''
as $$
 select exists(select 1 from private.workspace_memberships wm
  where wm.workspace_id=p_workspace_id and wm.user_id=(select auth.uid())
   and wm.status='active' and wm.role in ('owner','admin','manager','operator'))
$$;
revoke all on function private.is_workspace_member(uuid),private.can_write_workspace(uuid) from public,anon;
grant execute on function private.is_workspace_member(uuid),private.can_write_workspace(uuid) to authenticated;

insert into auth.users values
 ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'),
 ('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb');
insert into public.workspaces values
 ('10000000-0000-4000-8000-000000000001'),
 ('10000000-0000-4000-8000-000000000002');
insert into public.directions values
 ('20000000-0000-4000-8000-000000000001'),
 ('20000000-0000-4000-8000-000000000002'),
 ('20000000-0000-4000-8000-000000000003');
insert into private.workspace_memberships values
 ('10000000-0000-4000-8000-000000000001','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','owner','active'),
 ('10000000-0000-4000-8000-000000000002','bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb','owner','active');

create table public.affiliate_catalog_offers(
 id uuid primary key,provider_id text not null,external_offer_id text not null,
 advertiser_name text not null,offer_name text not null,source_url text not null,
 verified_at timestamptz not null,is_published boolean not null default false,
 unique(provider_id,external_offer_id)
);
create table public.affiliate_workspace_offers(
 id uuid primary key,workspace_id uuid not null references public.workspaces(id),
 direction_id uuid not null references public.directions(id),
 catalog_offer_id uuid references public.affiliate_catalog_offers(id),
 offer_name_snapshot text not null,affiliate_url text,
 unique(workspace_id,id),unique(workspace_id,direction_id,id),
 unique(workspace_id,direction_id,catalog_offer_id)
);
create table public.affiliate_campaigns(
 id uuid primary key,workspace_id uuid not null references public.workspaces(id),
 direction_id uuid not null references public.directions(id),workspace_offer_id uuid not null,
 unique(workspace_id,id),
 foreign key(workspace_id,direction_id,workspace_offer_id)
  references public.affiliate_workspace_offers(workspace_id,direction_id,id)
);
alter table public.affiliate_catalog_offers enable row level security;
alter table public.affiliate_catalog_offers force row level security;
alter table public.affiliate_workspace_offers enable row level security;
alter table public.affiliate_workspace_offers force row level security;
alter table public.affiliate_campaigns enable row level security;
alter table public.affiliate_campaigns force row level security;
create policy catalog_read_verified on public.affiliate_catalog_offers
 for select to authenticated using(is_published and verified_at is not null);
create policy workspace_offer_read on public.affiliate_workspace_offers
 for select to authenticated using(private.is_workspace_member(workspace_id));
create policy workspace_offer_write on public.affiliate_workspace_offers
 for all to authenticated using(private.can_write_workspace(workspace_id))
 with check(private.can_write_workspace(workspace_id));
create policy campaign_read on public.affiliate_campaigns
 for select to authenticated using(private.is_workspace_member(workspace_id));
create policy campaign_write on public.affiliate_campaigns
 for insert to authenticated with check(private.can_write_workspace(workspace_id));
grant usage on schema public to authenticated;
grant select on public.affiliate_catalog_offers,public.affiliate_workspace_offers,public.affiliate_campaigns to authenticated;
grant insert,update,delete on public.affiliate_workspace_offers to authenticated;
grant insert on public.affiliate_campaigns to authenticated;

insert into public.affiliate_catalog_offers values
 ('30000000-0000-4000-8000-000000000001','rewardful','catalog-001','Advertiser A','Offer A','https://example.test/source',now(),true),
 ('30000000-0000-4000-8000-000000000002','rewardful','catalog-002','Advertiser B','Unpublished offer','https://example.test/source2',now(),false);
insert into public.affiliate_workspace_offers values
 ('40000000-0000-4000-8000-000000000001','10000000-0000-4000-8000-000000000001','20000000-0000-4000-8000-000000000001','30000000-0000-4000-8000-000000000001','Offer A — Workspace A','https://affiliate.example/a'),
 ('40000000-0000-4000-8000-000000000002','10000000-0000-4000-8000-000000000002','20000000-0000-4000-8000-000000000002','30000000-0000-4000-8000-000000000001','Offer A — Workspace B','https://affiliate.example/b'),
 ('40000000-0000-4000-8000-000000000003','10000000-0000-4000-8000-000000000001','20000000-0000-4000-8000-000000000003','30000000-0000-4000-8000-000000000001','Offer A — Workspace A Direction 2','https://affiliate.example/a2');
insert into public.affiliate_campaigns values
 ('50000000-0000-4000-8000-000000000001','10000000-0000-4000-8000-000000000001','20000000-0000-4000-8000-000000000001','40000000-0000-4000-8000-000000000001'),
 ('50000000-0000-4000-8000-000000000002','10000000-0000-4000-8000-000000000002','20000000-0000-4000-8000-000000000002','40000000-0000-4000-8000-000000000002');

set role authenticated;
set request.jwt.claim.sub='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa';
do $$
begin
 if (select count(*) from public.affiliate_catalog_offers)<>1 then raise exception 'FAIL: unpublished catalogue row visible'; end if;
 if (select count(*) from public.affiliate_workspace_offers)<>2 then raise exception 'FAIL: cross-workspace enrollment visible or same offer cannot be enrolled in another direction'; end if;
 if (select count(*) from public.affiliate_campaigns)<>1 then raise exception 'FAIL: cross-workspace campaign visible'; end if;
 if (select affiliate_url from public.affiliate_workspace_offers where direction_id='20000000-0000-4000-8000-000000000001')<>'https://affiliate.example/a' then raise exception 'FAIL: own enrollment URL unavailable'; end if;
 begin
  insert into public.affiliate_workspace_offers values
   ('40000000-0000-4000-8000-000000000005','10000000-0000-4000-8000-000000000002','20000000-0000-4000-8000-000000000002','30000000-0000-4000-8000-000000000001','Injected cross-tenant','https://affiliate.example/x');
  raise exception 'FAIL: cross-tenant enrollment write succeeded';
 exception when insufficient_privilege then null;
 end;
 begin
  insert into public.affiliate_workspace_offers values
   ('40000000-0000-4000-8000-000000000004','10000000-0000-4000-8000-000000000001','20000000-0000-4000-8000-000000000001','30000000-0000-4000-8000-000000000001','Duplicate same direction','https://affiliate.example/duplicate');
  raise exception 'FAIL: duplicate workspace/direction enrollment succeeded';
 exception when unique_violation then null;
 end;
 begin
  insert into public.affiliate_campaigns values
   ('50000000-0000-4000-8000-000000000003','10000000-0000-4000-8000-000000000001','20000000-0000-4000-8000-000000000001','40000000-0000-4000-8000-000000000002');
  raise exception 'FAIL: cross-workspace campaign FK succeeded';
 exception when foreign_key_violation then null;
 end;
 begin
  insert into public.affiliate_campaigns values
   ('50000000-0000-4000-8000-000000000004','10000000-0000-4000-8000-000000000001','20000000-0000-4000-8000-000000000002','40000000-0000-4000-8000-000000000001');
  raise exception 'FAIL: cross-direction campaign FK succeeded';
 exception when foreign_key_violation then null;
 end;
 begin
  insert into public.affiliate_catalog_offers values
   ('30000000-0000-4000-8000-000000000003','rewardful','catalog-003','Advertiser C','Injected','https://example.test',now(),true);
  raise exception 'FAIL: authenticated user wrote shared catalogue';
 exception when insufficient_privilege then null;
 end;
end $$;
reset role;

set role authenticated;
set request.jwt.claim.sub='bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb';
do $$
begin
 if (select count(*) from public.affiliate_workspace_offers)<>1 then raise exception 'FAIL: workspace B cannot read its own enrollment'; end if;
 if (select affiliate_url from public.affiliate_workspace_offers limit 1)<>'https://affiliate.example/b' then raise exception 'FAIL: workspace B received another workspace URL'; end if;
end $$;
reset role;
rollback;

-- Isolated explicit legacy owner-to-workspace backfill contract.
-- This is a simulation only; no live Supabase rows are touched.
\set ON_ERROR_STOP on
begin;

create table public.workspaces (
  id uuid primary key
);
create table public.legacy_owner_workspace_map (
  auth_user_id uuid primary key,
  workspace_id uuid not null unique references public.workspaces(id)
);
create table public.accounts (
  id uuid primary key,
  created_by uuid,
  workspace_id uuid references public.workspaces(id)
);
create table public.contacts (
  id uuid primary key,
  created_by uuid,
  workspace_id uuid references public.workspaces(id)
);
create table public.affiliate_catalogue (
  id uuid primary key,
  created_by uuid,
  workspace_id uuid references public.workspaces(id)
);
create table public.touchpoints (
  id uuid primary key,
  account_id uuid,
  contact_id uuid,
  workspace_id uuid references public.workspaces(id)
);

insert into public.workspaces values
 ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'),
 ('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb');

-- The mapping must be explicit, one Auth user to one legacy workspace.
insert into public.legacy_owner_workspace_map values
 ('11111111-1111-4111-8111-111111111111','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'),
 ('22222222-2222-4222-8222-222222222222','bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb');

insert into public.accounts(id,created_by) values
 ('10000000-0000-4000-8000-000000000001','11111111-1111-4111-8111-111111111111'),
 ('10000000-0000-4000-8000-000000000002','22222222-2222-4222-8222-222222222222'),
 ('10000000-0000-4000-8000-000000000003',null);
insert into public.contacts(id,created_by) values
 ('20000000-0000-4000-8000-000000000001','11111111-1111-4111-8111-111111111111'),
 ('20000000-0000-4000-8000-000000000002',null);
insert into public.affiliate_catalogue(id,created_by) values
 ('30000000-0000-4000-8000-000000000001',null),
 ('30000000-0000-4000-8000-000000000002',null);
insert into public.touchpoints(id,account_id,contact_id) values
 ('40000000-0000-4000-8000-000000000001','10000000-0000-4000-8000-000000000001',null),
 ('40000000-0000-4000-8000-000000000002',null,'20000000-0000-4000-8000-000000000001'),
 ('40000000-0000-4000-8000-000000000003','10000000-0000-4000-8000-000000000001','20000000-0000-4000-8000-000000000001'),
 ('40000000-0000-4000-8000-000000000004',null,null);

-- Core owner backfill uses only explicit Auth mapping; no first-user/default fallback.
update public.accounts a
set workspace_id=m.workspace_id
from public.legacy_owner_workspace_map m
where a.created_by=m.auth_user_id and a.workspace_id is null;

update public.contacts c
set workspace_id=m.workspace_id
from public.legacy_owner_workspace_map m
where c.created_by=m.auth_user_id and c.workspace_id is null;

-- Affiliate records with no creator mapping remain unmapped.
update public.affiliate_catalogue a
set workspace_id=m.workspace_id
from public.legacy_owner_workspace_map m
where a.created_by=m.auth_user_id and a.workspace_id is null;

-- Touchpoints map only when at least one parent exists and all populated
-- parent references resolve to the same workspace.
update public.touchpoints t
set workspace_id=coalesce(
  (select a.workspace_id from public.accounts a where a.id=t.account_id),
  (select c.workspace_id from public.contacts c where c.id=t.contact_id)
)
where t.workspace_id is null
  and (t.account_id is not null or t.contact_id is not null)
  and (
    t.account_id is null
    or exists (
      select 1 from public.accounts a
      where a.id=t.account_id and a.workspace_id is not null
    )
  )
  and (
    t.contact_id is null
    or exists (
      select 1 from public.contacts c
      where c.id=t.contact_id and c.workspace_id is not null
    )
  )
  and (
    t.account_id is null
    or t.contact_id is null
    or (
      (select a.workspace_id from public.accounts a where a.id=t.account_id)
      =
      (select c.workspace_id from public.contacts c where c.id=t.contact_id)
    )
  );

do $$
begin
  if (select count(*) from public.accounts where workspace_id is not null) <> 2 then
    raise exception 'FAIL: only explicitly mapped account owners may be backfilled';
  end if;
  if (select count(*) from public.contacts where workspace_id is not null) <> 1 then
    raise exception 'FAIL: unmapped contact owner was assigned a workspace';
  end if;
  if (select count(*) from public.affiliate_catalogue where workspace_id is not null) <> 0 then
    raise exception 'FAIL: affiliate catalogue without owner evidence was assigned';
  end if;
  if (select count(*) from public.touchpoints where workspace_id is not null) <> 3 then
    raise exception 'FAIL: touchpoint mapping did not require consistent parent workspace';
  end if;
  if exists (
    select 1 from public.touchpoints
    where id='40000000-0000-4000-8000-000000000004' and workspace_id is not null
  ) then
    raise exception 'FAIL: orphan touchpoint received inferred workspace';
  end if;
end $$;

-- Duplicate owner mapping must fail; no ambiguous one-to-many mapping.
do $$
begin
  begin
    insert into public.legacy_owner_workspace_map values
    ('11111111-1111-4111-8111-111111111111','bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb');
    raise exception 'FAIL: duplicate Auth owner mapping accepted';
  exception when unique_violation then null;
  end;
end $$;

rollback;

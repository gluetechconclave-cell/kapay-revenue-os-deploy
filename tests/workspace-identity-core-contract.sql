-- Executes the exact Workspace Identity Core draft against a disposable PostgreSQL model.
-- No production project or user data is used.
\set ON_ERROR_STOP on
begin;

create role authenticated nologin;
create role anon nologin;
create schema auth;
create schema private;

create table auth.users (
  id uuid primary key,
  raw_user_meta_data jsonb not null default '{}'::jsonb,
  created_at timestamptz not null default now()
);
create or replace function auth.uid()
returns uuid language sql stable set search_path = ''
as $$ select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid $$;
grant usage on schema auth to authenticated;
grant execute on function auth.uid() to authenticated;

create table public.profiles (
  id uuid primary key references auth.users(id) on delete cascade,
  full_name text,
  created_at timestamptz not null default now()
);
create or replace function public.handle_new_user()
returns trigger language plpgsql security definer set search_path = ''
as $$
begin
  insert into public.profiles(id, full_name)
  values (new.id, coalesce(new.raw_user_meta_data ->> 'full_name', ''))
  on conflict (id) do nothing;
  return new;
end
$$;
create trigger on_auth_user_created
after insert on auth.users
for each row execute function public.handle_new_user();

create table public.directions (
  id uuid primary key,
  code text not null unique,
  name text not null
);
grant select on public.directions to authenticated;

\ir ../docs/sql/WORKSPACE-IDENTITY-CORE-DRAFT.sql

insert into public.directions(id, code, name) values
('aaaaaaaa-0000-4000-8000-000000000001', 'DIR-01', 'Traffic'),
('aaaaaaaa-0000-4000-8000-000000000002', 'DIR-02', 'Analytics');

insert into auth.users(id, raw_user_meta_data) values
('11111111-1111-4111-8111-111111111111', '{"full_name":"Owner A"}'),
('22222222-2222-4222-8222-222222222222', '{"full_name":"Owner B"}');

do $$
begin
  if (select count(*) from public.profiles) <> 2 then
    raise exception 'FAIL: existing profile trigger was replaced or bypassed';
  end if;
  if (select count(*) from public.workspaces) <> 2 then
    raise exception 'FAIL: signup did not provision one personal workspace per user';
  end if;
  if (select count(*) from private.workspace_memberships where role='owner' and status='active') <> 2 then
    raise exception 'FAIL: signup did not create active owner memberships';
  end if;
end $$;

-- Assign two directions to A's workspace as the owner.
set local role authenticated;
select set_config('request.jwt.claim.sub', '11111111-1111-4111-8111-111111111111', true);
insert into public.workspace_direction_access(workspace_id, direction_id, created_by)
select w.id, d.id, auth.uid()
from public.workspaces w cross join public.directions d
where w.owner_user_id = auth.uid() and w.kind = 'personal';

do $$
begin
  if (select count(*) from public.get_my_workspace_memberships()) <> 1 then
    raise exception 'FAIL: owner membership discovery did not return exactly one workspace';
  end if;
  if (select role from public.get_my_workspace_memberships() limit 1) <> 'owner' then
    raise exception 'FAIL: owner membership role was not returned';
  end if;
  if (select count(*) from public.workspaces) <> 1 then
    raise exception 'FAIL: owner can see another workspace';
  end if;
  if (select count(*) from public.workspace_direction_access) <> 2 then
    raise exception 'FAIL: owner cannot manage own module access';
  end if;
  update public.workspace_direction_access
    set is_enabled = false
    where direction_id = 'aaaaaaaa-0000-4000-8000-000000000001';
  if (select count(*) from public.workspace_direction_access where is_enabled = false) <> 1 then
    raise exception 'FAIL: workspace admin cannot update module settings';
  end if;
  begin
    update public.workspace_direction_access
      set created_by = '22222222-2222-4222-8222-222222222222'
      where direction_id = 'aaaaaaaa-0000-4000-8000-000000000001';
    raise exception 'FAIL: module creator was mutable';
  exception when raise_exception then
    if sqlerrm = 'FAIL: module creator was mutable' then raise; end if;
  end;
  begin
    insert into public.workspaces(name, kind, owner_user_id)
    values ('Forged', 'personal', auth.uid());
    raise exception 'FAIL: browser role created workspace directly';
  exception when insufficient_privilege then null;
  end;
  begin
    select count(*) from private.workspace_memberships;
    raise exception 'FAIL: browser role directly read private memberships';
  exception when insufficient_privilege then null;
  end;
end $$;
reset role;

-- Anonymous browser sessions cannot call the membership discovery API.
set local role anon;
do $$
begin
  begin
    perform * from public.get_my_workspace_memberships();
    raise exception 'FAIL: anonymous role called workspace membership API';
  exception when insufficient_privilege then null;
  end;
end $$;
reset role;

-- Test-only snapshot lets the second identity attempt a known cross-workspace write.
create temporary table test_workspace_ids as
select owner_user_id, id as workspace_id from public.workspaces;
grant select on test_workspace_ids to authenticated;

-- User B cannot see or change A's workspace/module settings.
set local role authenticated;
select set_config('request.jwt.claim.sub', '22222222-2222-4222-8222-222222222222', true);
do $$
begin
  if (select count(*) from public.get_my_workspace_memberships()) <> 1 then
    raise exception 'FAIL: user B membership discovery leaked or omitted workspace membership';
  end if;
  if exists (
    select 1 from public.get_my_workspace_memberships()
    where owner_user_id='11111111-1111-4111-8111-111111111111'
  ) then
    raise exception 'FAIL: user B discovered user A workspace through membership API';
  end if;
  if (select count(*) from public.workspaces) <> 1 then
    raise exception 'FAIL: user B can see another workspace';
  end if;
  if (select count(*) from public.workspace_direction_access) <> 0 then
    raise exception 'FAIL: user B can see another workspace module settings';
  end if;
  begin
    insert into public.workspace_direction_access(workspace_id, direction_id, created_by)
    select workspace_id, 'aaaaaaaa-0000-4000-8000-000000000001', auth.uid()
    from pg_temp.test_workspace_ids
    where owner_user_id='11111111-1111-4111-8111-111111111111';
    raise exception 'FAIL: user B modified another workspace';
  exception when insufficient_privilege then null;
  end;
end $$;
reset role;

-- Analyst has their own personal workspace plus invited membership in A's workspace.
-- Both are visible; module settings remain read-only.
insert into auth.users(id) values ('33333333-3333-4333-8333-333333333333');
insert into private.workspace_memberships(workspace_id,user_id,role,status)
select id, '33333333-3333-4333-8333-333333333333', 'analyst', 'active'
from public.workspaces where owner_user_id='11111111-1111-4111-8111-111111111111';

set local role authenticated;
select set_config('request.jwt.claim.sub', '33333333-3333-4333-8333-333333333333', true);
do $$
begin
  if (select count(*) from public.get_my_workspace_memberships()) <> 2 then
    raise exception 'FAIL: analyst cannot discover personal and invited workspace memberships';
  end if;
  if (select count(*) from public.get_my_workspace_memberships() where role='analyst') <> 1 then
    raise exception 'FAIL: analyst membership role was not returned';
  end if;
  if (select count(*) from public.workspaces) <> 2 then
    raise exception 'FAIL: analyst cannot read personal and assigned workspaces';
  end if;
  begin
    insert into public.workspace_direction_access(workspace_id, direction_id, created_by)
    select w.id, 'aaaaaaaa-0000-4000-8000-000000000002', auth.uid()
    from public.workspaces w;
    raise exception 'FAIL: analyst unexpectedly managed workspace modules';
  exception when insufficient_privilege then null;
  end;
end $$;
reset role;

rollback;

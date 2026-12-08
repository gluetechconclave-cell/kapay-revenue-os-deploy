-- Disposable PostgreSQL contract for shared demo snapshots and per-user assignment.
-- Applies the migration to an isolated test schema only; never targets Supabase.
\set ON_ERROR_STOP on
begin;

create role authenticated nologin;
create role anon nologin;
create schema auth;
create schema private;

create table auth.users (
  id uuid primary key,
  created_at timestamptz not null default now()
);
create or replace function auth.uid()
returns uuid language sql stable set search_path = ''
as $$ select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid $$;
grant usage on schema auth to authenticated;
grant execute on function auth.uid() to authenticated;

\ir ../supabase/migrations/20261207100000_user_demo_workspaces.sql

-- Auth signup trigger assigns the same immutable snapshot to each account,
-- while creating a separate owner assignment.
insert into auth.users(id, created_at) values
  ('11111111-1111-4111-8111-111111111111','2026-12-07T00:00:00Z'),
  ('22222222-2222-4222-8222-222222222222','2026-12-07T01:00:00Z');

do $$
begin
  if (select count(*) from public.demo_workspaces) <> 2 then
    raise exception 'FAIL: signup did not assign a demo workspace to each user';
  end if;
  if (select count(distinct template_id) from public.demo_workspaces) <> 1 then
    raise exception 'FAIL: accounts do not share one immutable demo template';
  end if;
  if (select count(*) from public.demo_template_records) <> 17 then
    raise exception 'FAIL: expected 17 demo template records';
  end if;
end $$;

-- User A sees only their assignment and the assigned snapshot.
set local role authenticated;
select set_config('request.jwt.claim.sub', '11111111-1111-4111-8111-111111111111', true);
do $$
declare
  v_bundle jsonb;
begin
  if (select count(*) from public.demo_workspaces) <> 1 then
    raise exception 'FAIL: user A can see another user assignment';
  end if;
  if (select count(*) from public.demo_templates) <> 1 then
    raise exception 'FAIL: assigned template is not readable';
  end if;
  if (select count(*) from public.demo_template_records) <> 17 then
    raise exception 'FAIL: assigned demo records are not readable';
  end if;
  v_bundle := public.get_demo_workspace_bundle();
  if v_bundle #>> '{workspace,owner_id}' <> '11111111-1111-4111-8111-111111111111' then
    raise exception 'FAIL: bundle returned another owner';
  end if;
  if jsonb_array_length(v_bundle -> 'records') <> 17 then
    raise exception 'FAIL: bundle omitted demo records';
  end if;
  begin
    insert into public.demo_workspaces(owner_id,template_id,template_version,registered_at)
    select '11111111-1111-4111-8111-111111111111',id,version,now()
    from public.demo_templates limit 1;
    raise exception 'FAIL: browser role directly inserted demo assignment';
  exception when insufficient_privilege then null;
  end;
  begin
    update public.demo_template_records set title='tampered'
    where record_key='accounts-01';
    raise exception 'FAIL: browser role changed shared demo template';
  exception when insufficient_privilege then null;
  end;
end $$;

-- Deleting one's own assignment is recoverable through the authenticated RPC.
delete from public.demo_workspaces
where owner_id = auth.uid();
select public.restore_demo_workspace();
do $$
begin
  if (select count(*) from public.demo_workspaces) <> 1 then
    raise exception 'FAIL: restore RPC did not recreate the caller assignment';
  end if;
  if (select count(*) from public.demo_template_records) <> 17 then
    raise exception 'FAIL: restored assignment cannot read template records';
  end if;
end $$;
reset role;

-- User B receives the same snapshot, but cannot inspect A's assignment.
set local role authenticated;
select set_config('request.jwt.claim.sub', '22222222-2222-4222-8222-222222222222', true);
do $$
declare
  v_bundle jsonb;
begin
  if (select count(*) from public.demo_workspaces) <> 1 then
    raise exception 'FAIL: user B can see another user assignment';
  end if;
  if (select count(*) from public.demo_template_records) <> 17 then
    raise exception 'FAIL: user B cannot read their assigned shared template';
  end if;
  v_bundle := public.get_demo_workspace_bundle();
  if v_bundle #>> '{workspace,owner_id}' <> '22222222-2222-4222-8222-222222222222' then
    raise exception 'FAIL: user B bundle returned another owner';
  end if;
end $$;
reset role;

-- Signup remains non-blocking when no current demo template is available.
update public.demo_templates set is_current = false;
insert into auth.users(id, created_at) values
  ('33333333-3333-4333-8333-333333333333','2026-12-07T02:00:00Z');
do $$
begin
  if exists (select 1 from public.demo_workspaces where owner_id='33333333-3333-4333-8333-333333333333') then
    raise exception 'FAIL: signup unexpectedly assigned an unpublished template';
  end if;
end $$;

-- Anonymous users cannot invoke authenticated demo RPCs.
set local role anon;
do $$
begin
  begin
    perform public.get_demo_workspace_bundle();
    raise exception 'FAIL: anonymous role called demo bundle RPC';
  exception when insufficient_privilege then null;
  end;
  begin
    perform public.restore_demo_workspace();
    raise exception 'FAIL: anonymous role called demo restore RPC';
  exception when insufficient_privilege then null;
  end;
end $$;
reset role;

rollback;

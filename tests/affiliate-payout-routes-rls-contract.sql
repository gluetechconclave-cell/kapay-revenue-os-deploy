-- Isolated role-matrix contract for the payout-route RLS optimization draft.
-- Runs only in ephemeral PostgreSQL 17 CI. Never connects to Supabase.
\set ON_ERROR_STOP on
begin;

create role authenticated nologin;
create role anon nologin;
create schema auth;
create schema private;

create or replace function auth.uid()
returns uuid language sql stable set search_path = ''
as $function$
  select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid
$function$;
grant usage on schema auth to authenticated;
grant execute on function auth.uid() to authenticated;
grant usage on schema private to authenticated;

create table private.user_roles (
  user_id uuid not null,
  role text not null check (role in ('admin','direction_manager','specialist','analyst')),
  primary key (user_id, role)
);
create table private.direction_memberships (
  user_id uuid not null,
  direction_id uuid not null,
  primary key (user_id, direction_id)
);

-- These authorization helpers reproduce the inspected Production definitions.
create or replace function private.is_admin()
returns boolean language sql stable security definer set search_path = ''
as $function$
  select exists (
    select 1 from private.user_roles r
    where r.user_id = (select auth.uid()) and r.role = 'admin'
  )
$function$;

create or replace function private.has_direction_access(p_direction_id uuid)
returns boolean language sql stable security definer set search_path = ''
as $function$
  select private.is_admin() or exists (
    select 1 from private.direction_memberships m
    where m.user_id = (select auth.uid()) and m.direction_id = p_direction_id
  )
$function$;

create or replace function private.can_edit_direction(p_direction_id uuid)
returns boolean language sql stable security definer set search_path = ''
as $function$
  select private.is_admin() or exists (
    select 1
    from private.direction_memberships m
    join private.user_roles r on r.user_id = m.user_id
    where m.user_id = (select auth.uid())
      and m.direction_id = p_direction_id
      and r.role in ('direction_manager','specialist')
  )
$function$;

revoke all on function private.is_admin() from public, anon;
revoke all on function private.has_direction_access(uuid) from public, anon;
revoke all on function private.can_edit_direction(uuid) from public, anon;
grant execute on function private.is_admin() to authenticated;
grant execute on function private.has_direction_access(uuid) to authenticated;
grant execute on function private.can_edit_direction(uuid) to authenticated;

create table public.affiliate_payout_routes (
  id uuid primary key,
  direction_id uuid not null,
  label text not null
);
alter table public.affiliate_payout_routes enable row level security;
grant select, insert, update, delete on public.affiliate_payout_routes to authenticated;

-- Seed identities: admin, direction manager, specialist, ordinary member,
-- and a user with no membership. The manager/specialist/member share D1.
insert into private.user_roles(user_id, role) values
 ('10000000-0000-4000-8000-000000000001','admin'),
 ('20000000-0000-4000-8000-000000000002','direction_manager'),
 ('30000000-0000-4000-8000-000000000003','specialist'),
 ('40000000-0000-4000-8000-000000000004','analyst');
insert into private.direction_memberships(user_id, direction_id) values
 ('20000000-0000-4000-8000-000000000002','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'),
 ('30000000-0000-4000-8000-000000000003','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'),
 ('40000000-0000-4000-8000-000000000004','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa');
insert into public.affiliate_payout_routes(id,direction_id,label) values
 ('aaaaaaaa-0000-4000-8000-000000000001','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','D1 route'),
 ('bbbbbbbb-0000-4000-8000-000000000002','bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb','D2 route');

-- Mirror the reviewed policy DDL here. The source draft ends in ROLLBACK by design,
-- so it is not directly executable as an applied migration in this disposable test.
create policy "DIR06 members read payout routes"
  on public.affiliate_payout_routes
  for select to authenticated
  using (private.has_direction_access(direction_id));
create policy "DIR06 editors insert payout routes"
  on public.affiliate_payout_routes
  for insert to authenticated
  with check (private.can_edit_direction(direction_id));
create policy "DIR06 editors update payout routes"
  on public.affiliate_payout_routes
  for update to authenticated
  using (private.can_edit_direction(direction_id))
  with check (private.can_edit_direction(direction_id));
create policy "DIR06 editors delete payout routes"
  on public.affiliate_payout_routes
  for delete to authenticated
  using (private.can_edit_direction(direction_id));

-- Ordinary direction member: can read own direction, cannot write.
set local role authenticated;
select set_config('request.jwt.claim.sub','40000000-0000-4000-8000-000000000004',true);
do $member$
declare n integer;
begin
  select count(*) into n from public.affiliate_payout_routes;
  if n <> 1 then raise exception 'FAIL: ordinary member should read exactly one assigned route, got %', n; end if;
  insert into public.affiliate_payout_routes values
    ('40000000-0000-4000-8000-000000000040','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','forbidden');
  raise exception 'FAIL: ordinary member INSERT unexpectedly succeeded';
exception when insufficient_privilege then
  null;
end
$member$;
update public.affiliate_payout_routes set label='member-tamper'
where id='aaaaaaaa-0000-4000-8000-000000000001';
do $member_update$
begin
  if (select label from public.affiliate_payout_routes where id='aaaaaaaa-0000-4000-8000-000000000001') <> 'D1 route' then
    raise exception 'FAIL: ordinary member changed a payout route';
  end if;
end
$member_update$;
delete from public.affiliate_payout_routes where id='aaaaaaaa-0000-4000-8000-000000000001';
do $member_delete$
begin
  if not exists (select 1 from public.affiliate_payout_routes where id='aaaaaaaa-0000-4000-8000-000000000001') then
    raise exception 'FAIL: ordinary member deleted a payout route';
  end if;
end
$member_delete$;

-- Specialist can write within D1 but cannot see or mutate D2.
select set_config('request.jwt.claim.sub','30000000-0000-4000-8000-000000000003',true);
insert into public.affiliate_payout_routes values
 ('30000000-0000-4000-8000-000000000030','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','specialist-created');
update public.affiliate_payout_routes set label='specialist-updated'
where id='aaaaaaaa-0000-4000-8000-000000000001';
do $specialist_cross_direction$
begin
  begin
    update public.affiliate_payout_routes
    set direction_id='bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb'
    where id='aaaaaaaa-0000-4000-8000-000000000001';
    raise exception 'FAIL: specialist moved a payout route outside assigned direction';
  exception when insufficient_privilege then
    null;
  end;
  if not exists (
    select 1 from public.affiliate_payout_routes
    where id='aaaaaaaa-0000-4000-8000-000000000001'
      and direction_id='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'
  ) then
    raise exception 'FAIL: cross-direction update changed the route direction';
  end if;
end
$specialist_cross_direction$;
do $specialist$
declare n integer;
begin
  select count(*) into n from public.affiliate_payout_routes;
  if n <> 2 then raise exception 'FAIL: specialist should see only two D1 routes, got %', n; end if;
  if exists (select 1 from public.affiliate_payout_routes where id='bbbbbbbb-0000-4000-8000-000000000002') then
    raise exception 'FAIL: specialist saw an unassigned direction route';
  end if;
end
$specialist$;
delete from public.affiliate_payout_routes where id='30000000-0000-4000-8000-000000000030';

-- Direction manager has the same scoped write capability.
select set_config('request.jwt.claim.sub','20000000-0000-4000-8000-000000000002',true);
insert into public.affiliate_payout_routes values
 ('20000000-0000-4000-8000-000000000020','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','manager-created');
update public.affiliate_payout_routes set label='manager-updated'
where id='aaaaaaaa-0000-4000-8000-000000000001';
delete from public.affiliate_payout_routes where id='20000000-0000-4000-8000-000000000020';

-- Admin is global and can read/write across directions.
select set_config('request.jwt.claim.sub','10000000-0000-4000-8000-000000000001',true);
do $admin_read$
begin
  if (select count(*) from public.affiliate_payout_routes) <> 2 then
    raise exception 'FAIL: admin should see routes across directions';
  end if;
end
$admin_read$;
insert into public.affiliate_payout_routes values
 ('10000000-0000-4000-8000-000000000010','bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb','admin-created');
update public.affiliate_payout_routes set label='admin-updated'
where id='bbbbbbbb-0000-4000-8000-000000000002';
delete from public.affiliate_payout_routes where id='10000000-0000-4000-8000-000000000010';

-- Non-member cannot read any row or write.
select set_config('request.jwt.claim.sub','50000000-0000-4000-8000-000000000005',true);
do $outsider$
begin
  if (select count(*) from public.affiliate_payout_routes) <> 0 then
    raise exception 'FAIL: non-member read payout routes';
  end if;
  begin
    insert into public.affiliate_payout_routes values
      ('50000000-0000-4000-8000-000000000050','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','outsider');
    raise exception 'FAIL: non-member INSERT unexpectedly succeeded';
  exception when insufficient_privilege then
    null;
  end;
end
$outsider$;

reset role;
rollback;

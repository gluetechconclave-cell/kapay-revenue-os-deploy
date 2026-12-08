-- G44 shared-user membership and client workspace-claim isolation contract.
-- Disposable PostgreSQL only. No hosted Supabase objects or user data.
begin;
create schema if not exists auth;
create schema if not exists private;
do $roles$ begin
 create role authenticated nologin;
exception when duplicate_object then null;
end $roles$;
create or replace function auth.uid() returns uuid language sql stable set search_path=''
as $fn$ select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid $fn$;
grant usage on schema auth,private,public to authenticated;
grant execute on function auth.uid() to authenticated;

create table private.g44_memberships(
 workspace_id uuid not null,
 user_id uuid not null,
 role text not null check(role in('owner','admin','manager','operator','analyst','finance_viewer')),
 status text not null default 'active' check(status in('active','suspended')),
 primary key(workspace_id,user_id)
);
create function private.g44_has_membership(p_workspace uuid)
returns boolean language sql stable security definer set search_path=''
as $fn$ select exists(
 select 1 from private.g44_memberships m
 where m.workspace_id=p_workspace and m.user_id=auth.uid() and m.status='active'
) $fn$;
create function private.g44_has_role(p_workspace uuid,p_roles text[])
returns boolean language sql stable security definer set search_path=''
as $fn$ select exists(
 select 1 from private.g44_memberships m
 where m.workspace_id=p_workspace and m.user_id=auth.uid()
 and m.status='active' and m.role=any(p_roles)
) $fn$;
revoke all on private.g44_memberships from public,authenticated;
revoke all on function private.g44_has_membership(uuid),private.g44_has_role(uuid,text[]) from public;
grant execute on function private.g44_has_membership(uuid),private.g44_has_role(uuid,text[]) to authenticated;

create table public.g44_records(
 id uuid primary key,
 workspace_id uuid not null,
 label text not null,
 unique(workspace_id,id)
);
create function private.g44_guard_workspace_immutable()
returns trigger language plpgsql set search_path=''
as $fn$ begin
 if new.workspace_id is distinct from old.workspace_id then
  raise exception 'workspace_identity_immutable' using errcode='23514';
 end if;
 return new;
end $fn$;
create trigger g44_workspace_immutable before update on public.g44_records
for each row execute function private.g44_guard_workspace_immutable();

alter table public.g44_records enable row level security;
alter table public.g44_records force row level security;
create policy g44_read_member on public.g44_records for select to authenticated
 using(private.g44_has_membership(workspace_id));
create policy g44_insert_managers on public.g44_records for insert to authenticated
 with check(private.g44_has_role(workspace_id,array['owner','admin','manager']));
create policy g44_update_managers on public.g44_records for update to authenticated
 using(private.g44_has_role(workspace_id,array['owner','admin','manager']))
 with check(private.g44_has_role(workspace_id,array['owner','admin','manager']));
grant select,insert,update on public.g44_records to authenticated;

insert into private.g44_memberships values
 ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','11111111-1111-4111-8111-111111111111','owner','active'),
 ('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb','11111111-1111-4111-8111-111111111111','analyst','active'),
 ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','22222222-2222-4222-8222-222222222222','owner','active'),
 ('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb','33333333-3333-4333-8333-333333333333','operator','active'),
 ('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb','44444444-4444-4444-8444-444444444444','finance_viewer','active');
insert into public.g44_records values
 ('10000000-0000-4000-8000-000000000001','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','alpha-1'),
 ('10000000-0000-4000-8000-000000000002','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','alpha-2'),
 ('20000000-0000-4000-8000-000000000001','bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb','beta-1');

-- Shared identity is owner in Alpha and analyst in Beta: membership, not the
-- client-supplied active-workspace claim, determines the maximum RLS scope.
set role authenticated;
select set_config('request.jwt.claim.sub','11111111-1111-4111-8111-111111111111',true);
select set_config('request.jwt.claim.workspace_id','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',true);
do $test$ declare n integer;
begin
 select count(*) into n from public.g44_records where workspace_id='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa';
 if n<>2 then raise exception 'shared_identity_alpha_membership_failed'; end if;
 select count(*) into n from public.g44_records where workspace_id='bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb';
 if n<>1 then raise exception 'shared_identity_beta_membership_failed'; end if;
 update public.g44_records set label='alpha-updated'
 where id='10000000-0000-4000-8000-000000000001';
 get diagnostics n=row_count;
 if n<>1 then raise exception 'owner_update_failed'; end if;
 update public.g44_records set label='beta-should-not-change'
 where id='20000000-0000-4000-8000-000000000001';
 get diagnostics n=row_count;
 if n<>0 then raise exception 'analyst_write_boundary_failed'; end if;
 begin
  update public.g44_records set workspace_id='bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb'
  where id='10000000-0000-4000-8000-000000000002';
  raise exception 'workspace_reparenting_was_allowed';
 exception when check_violation then
  if sqlerrm<>'workspace_identity_immutable' then raise; end if;
 end;
end $test$;

-- Alpha-only owner cannot gain Beta access by spoofing the client workspace claim.
select set_config('request.jwt.claim.sub','22222222-2222-4222-8222-222222222222',true);
select set_config('request.jwt.claim.workspace_id','bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb',true);
do $test$ declare n integer;
begin
 select count(*) into n from public.g44_records where workspace_id='bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb';
 if n<>0 then raise exception 'client_workspace_claim_granted_access'; end if;
 begin
  insert into public.g44_records values(
   '30000000-0000-4000-8000-000000000001',
   'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb','spoofed-beta-write'
  );
  raise exception 'cross_workspace_insert_was_allowed';
 exception when insufficient_privilege then null;
 end;
end $test$;

-- Finance viewer and operator can read only by membership; neither can write
-- these operational records under the intentionally narrow G44 policy.
select set_config('request.jwt.claim.sub','44444444-4444-4444-8444-444444444444',true);
do $test$ declare n integer;
begin
 select count(*) into n from public.g44_records where workspace_id='bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb';
 if n<>1 then raise exception 'finance_viewer_membership_read_failed'; end if;
 insert into public.g44_records values(
  '40000000-0000-4000-8000-000000000001',
  'bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb','finance-viewer-write'
 );
 raise exception 'finance_viewer_write_was_allowed';
exception when insufficient_privilege then null;
end $test$;

reset role;
do $catalog$ begin
 if not (select relrowsecurity and relforcerowsecurity from pg_class where oid='public.g44_records'::regclass) then
  raise exception 'G44_RLS_FORCE_RLS_not_enabled';
 end if;
 if has_table_privilege('authenticated','private.g44_memberships','SELECT') then
  raise exception 'membership_table_exposed_to_authenticated';
 end if;
end $catalog$;
rollback;

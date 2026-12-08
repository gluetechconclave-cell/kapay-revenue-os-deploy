-- G45 assigned-record authorization for operator CRM/sales scope.
-- Disposable PostgreSQL only. Synthetic identities and records; no live data.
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

create table private.g45_memberships(
 workspace_id uuid not null,
 user_id uuid not null,
 role text not null check(role in('owner','admin','manager','operator','analyst','finance_viewer')),
 status text not null default 'active' check(status in('active','suspended')),
 primary key(workspace_id,user_id)
);
create function private.g45_role(p_workspace uuid)
returns text language sql stable security definer set search_path=''
as $fn$ select m.role from private.g45_memberships m
 where m.workspace_id=p_workspace and m.user_id=auth.uid() and m.status='active' $fn$;
revoke all on private.g45_memberships from public,authenticated;
revoke all on function private.g45_role(uuid) from public;
grant execute on function private.g45_role(uuid) to authenticated;

create table public.g45_assigned_records(
 id uuid primary key,
 workspace_id uuid not null,
 module text not null check(module in('crm','sales')),
 assigned_to uuid not null,
 title text not null,
 status text not null default 'open',
 unique(workspace_id,id),
 foreign key(workspace_id,assigned_to) references private.g45_memberships(workspace_id,user_id)
);
create function private.g45_guard_workspace_immutable()
returns trigger language plpgsql set search_path=''
as $fn$ begin
 if new.workspace_id is distinct from old.workspace_id then
  raise exception 'workspace_identity_immutable' using errcode='23514';
 end if;
 return new;
end $fn$;
create trigger g45_workspace_immutable before update on public.g45_assigned_records
for each row execute function private.g45_guard_workspace_immutable();

alter table public.g45_assigned_records enable row level security;
alter table public.g45_assigned_records force row level security;
create policy g45_read_scope on public.g45_assigned_records for select to authenticated
 using(
  private.g45_role(workspace_id) in('owner','admin','manager','analyst')
  or (private.g45_role(workspace_id)='operator' and assigned_to=auth.uid())
 );
create policy g45_insert_scope on public.g45_assigned_records for insert to authenticated
 with check(
  private.g45_role(workspace_id) in('owner','admin','manager')
  or (private.g45_role(workspace_id)='operator' and assigned_to=auth.uid())
 );
create policy g45_update_scope on public.g45_assigned_records for update to authenticated
 using(
  private.g45_role(workspace_id) in('owner','admin','manager')
  or (private.g45_role(workspace_id)='operator' and assigned_to=auth.uid())
 )
 with check(
  private.g45_role(workspace_id) in('owner','admin','manager')
  or (private.g45_role(workspace_id)='operator' and assigned_to=auth.uid())
 );
grant select,insert,update on public.g45_assigned_records to authenticated;

insert into private.g45_memberships values
 ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','11111111-1111-4111-8111-111111111111','owner','active'),
 ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','22222222-2222-4222-8222-222222222222','manager','active'),
 ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','33333333-3333-4333-8333-333333333333','operator','active'),
 ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','44444444-4444-4444-8444-444444444444','operator','active'),
 ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','55555555-5555-4555-8555-555555555555','analyst','active'),
 ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','66666666-6666-4666-8666-666666666666','finance_viewer','active'),
 ('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb','77777777-7777-4777-8777-777777777777','operator','active');
insert into public.g45_assigned_records values
 ('10000000-0000-4000-8000-000000000001','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','crm','33333333-3333-4333-8333-333333333333','CRM assigned to A','open'),
 ('10000000-0000-4000-8000-000000000002','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','crm','44444444-4444-4444-8444-444444444444','CRM assigned to B','open'),
 ('20000000-0000-4000-8000-000000000001','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','sales','33333333-3333-4333-8333-333333333333','Sales assigned to A','open'),
 ('20000000-0000-4000-8000-000000000002','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','sales','44444444-4444-4444-8444-444444444444','Sales assigned to B','open');

set role authenticated;
select set_config('request.jwt.claim.sub','33333333-3333-4333-8333-333333333333',true);
do $operator_a$ declare n integer;
begin
 select count(*) into n from public.g45_assigned_records;
 if n<>2 then raise exception 'operator_a_visibility_not_assignment_scoped'; end if;
 update public.g45_assigned_records set status='in_progress'
 where id='10000000-0000-4000-8000-000000000001';
 get diagnostics n=row_count;
 if n<>1 then raise exception 'operator_a_own_update_failed'; end if;
 update public.g45_assigned_records set status='tampered'
 where id='10000000-0000-4000-8000-000000000002';
 get diagnostics n=row_count;
 if n<>0 then raise exception 'operator_a_changed_other_assignment'; end if;
 begin
  update public.g45_assigned_records set assigned_to='44444444-4444-4444-8444-444444444444'
  where id='10000000-0000-4000-8000-000000000001';
  raise exception 'operator_reassignment_was_allowed';
 exception when insufficient_privilege then null;
 end;
 insert into public.g45_assigned_records values(
  '30000000-0000-4000-8000-000000000001','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',
  'crm','33333333-3333-4333-8333-333333333333','Operator A self-assigned','open'
 );
 begin
  insert into public.g45_assigned_records values(
   '30000000-0000-4000-8000-000000000002','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',
   'sales','44444444-4444-4444-8444-444444444444','Operator A tries B assignment','open'
  );
  raise exception 'operator_created_for_another_user';
 exception when insufficient_privilege then null;
 end;
end $operator_a$;

select set_config('request.jwt.claim.sub','44444444-4444-4444-8444-444444444444',true);
do $operator_b$ declare n integer;
begin
 select count(*) into n from public.g45_assigned_records;
 if n<>2 then raise exception 'operator_b_visibility_not_assignment_scoped'; end if;
end $operator_b$;

select set_config('request.jwt.claim.sub','22222222-2222-4222-8222-222222222222',true);
do $manager$ declare n integer;
begin
 select count(*) into n from public.g45_assigned_records;
 if n<>5 then raise exception 'manager_workspace_read_failed'; end if;
 insert into public.g45_assigned_records values(
  '30000000-0000-4000-8000-000000000003','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',
  'sales','44444444-4444-4444-8444-444444444444','Manager assigns to B','open'
 );
 begin
  insert into public.g45_assigned_records values(
   '30000000-0000-4000-8000-000000000004','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',
   'crm','77777777-7777-4777-8777-777777777777','Cross-workspace assignee','open'
  );
  raise exception 'cross_workspace_assignee_was_allowed';
 exception when foreign_key_violation then null;
 end;
end $manager$;

select set_config('request.jwt.claim.sub','55555555-5555-4555-8555-555555555555',true);
do $analyst$ declare n integer;
begin
 select count(*) into n from public.g45_assigned_records;
 if n<>6 then raise exception 'analyst_read_scope_failed'; end if;
 update public.g45_assigned_records set status='analyst-write'
 where id='10000000-0000-4000-8000-000000000001';
 get diagnostics n=row_count;
 if n<>0 then raise exception 'analyst_write_was_allowed'; end if;
end $analyst$;

select set_config('request.jwt.claim.sub','66666666-6666-4666-8666-666666666666',true);
do $finance_viewer$ declare n integer;
begin
 select count(*) into n from public.g45_assigned_records;
 if n<>0 then raise exception 'finance_viewer_saw_operational_rows'; end if;
end $finance_viewer$;

reset role;
do $catalog$ begin
 if not (select relrowsecurity and relforcerowsecurity from pg_class where oid='public.g45_assigned_records'::regclass) then
  raise exception 'G45_RLS_FORCE_RLS_not_enabled';
 end if;
 if has_table_privilege('authenticated','private.g45_memberships','SELECT') then
  raise exception 'G45_membership_table_exposed';
 end if;
end $catalog$;
rollback;

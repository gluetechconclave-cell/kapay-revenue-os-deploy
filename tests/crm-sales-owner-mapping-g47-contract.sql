-- G47: actual CRM/sales column semantics in a disposable PostgreSQL contract.
-- No hosted schema changes. All rows are synthetic and rolled back.
begin;
create schema if not exists auth;
create schema if not exists private;
do $role$ begin
  create role authenticated nologin;
exception when duplicate_object then null;
end $role$;
create or replace function auth.uid()
returns uuid language sql stable set search_path=''
as $fn$ select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid $fn$;
grant usage on schema auth, private, public to authenticated;
grant execute on function auth.uid() to authenticated;

create table private.g47_memberships(
  workspace_id uuid not null,
  user_id uuid not null,
  role text not null check(role in('owner','admin','manager','operator','analyst','finance_viewer')),
  status text not null default 'active' check(status in('active','suspended')),
  primary key(workspace_id,user_id)
);
create or replace function private.g47_role(p_workspace uuid)
returns text language sql stable security definer set search_path=''
as $fn$ select m.role from private.g47_memberships m
 where m.workspace_id=p_workspace and m.user_id=auth.uid() and m.status='active' $fn$;
revoke all on private.g47_memberships from public, authenticated;
revoke all on function private.g47_role(uuid) from public;
grant execute on function private.g47_role(uuid) to authenticated;

create table public.g47_accounts(
 id uuid primary key, workspace_id uuid not null, created_by uuid, name text not null,
 unique(workspace_id,id)
);
create table public.g47_contacts(
 id uuid primary key, workspace_id uuid not null, created_by uuid, account_id uuid, full_name text not null,
 unique(workspace_id,id),
 foreign key(workspace_id,account_id) references public.g47_accounts(workspace_id,id)
);
create table public.g47_leads(
 id uuid primary key, workspace_id uuid not null, owner_id uuid, title text not null,
 unique(workspace_id,id),
 foreign key(workspace_id,owner_id) references private.g47_memberships(workspace_id,user_id)
);
create table public.g47_opportunities(
 id uuid primary key, workspace_id uuid not null, owner_id uuid, title text not null,
 unique(workspace_id,id),
 foreign key(workspace_id,owner_id) references private.g47_memberships(workspace_id,user_id)
);

create function private.g47_guard_identity()
returns trigger language plpgsql set search_path=''
as $fn$ begin
 if new.workspace_id is distinct from old.workspace_id then
  raise exception 'workspace_identity_immutable' using errcode='23514';
 end if;
 if tg_table_name in ('g47_accounts','g47_contacts') then
  if new.created_by is distinct from old.created_by then
   raise exception 'creator_identity_immutable' using errcode='23514';
  end if;
 end if;
 return new;
end $fn$;
create trigger g47_accounts_identity before update on public.g47_accounts
for each row execute function private.g47_guard_identity();
create trigger g47_contacts_identity before update on public.g47_contacts
for each row execute function private.g47_guard_identity();
create trigger g47_leads_identity before update on public.g47_leads
for each row execute function private.g47_guard_identity();
create trigger g47_opportunities_identity before update on public.g47_opportunities
for each row execute function private.g47_guard_identity();

alter table public.g47_accounts enable row level security;
alter table public.g47_accounts force row level security;
alter table public.g47_contacts enable row level security;
alter table public.g47_contacts force row level security;
alter table public.g47_leads enable row level security;
alter table public.g47_leads force row level security;
alter table public.g47_opportunities enable row level security;
alter table public.g47_opportunities force row level security;

-- Creator provenance is not operator assignment. Operators can read but cannot write these tables.
create policy g47_accounts_read on public.g47_accounts for select to authenticated
 using(private.g47_role(workspace_id) in('owner','admin','manager','operator','analyst'));
create policy g47_accounts_insert on public.g47_accounts for insert to authenticated
 with check(private.g47_role(workspace_id) in('owner','admin','manager'));
create policy g47_accounts_update on public.g47_accounts for update to authenticated
 using(private.g47_role(workspace_id) in('owner','admin','manager'))
 with check(private.g47_role(workspace_id) in('owner','admin','manager'));
create policy g47_contacts_read on public.g47_contacts for select to authenticated
 using(private.g47_role(workspace_id) in('owner','admin','manager','operator','analyst'));
create policy g47_contacts_insert on public.g47_contacts for insert to authenticated
 with check(private.g47_role(workspace_id) in('owner','admin','manager'));
create policy g47_contacts_update on public.g47_contacts for update to authenticated
 using(private.g47_role(workspace_id) in('owner','admin','manager'))
 with check(private.g47_role(workspace_id) in('owner','admin','manager'));

-- Leads/opportunities: owner_id is the explicit assignment field.
-- Operator SELECT is intentionally workspace-wide per G14 crm.read/sales.read; writes remain owner_id-assigned only.
create policy g47_leads_read on public.g47_leads for select to authenticated
 using(private.g47_role(workspace_id) in('owner','admin','manager','operator','analyst'));
create policy g47_leads_insert on public.g47_leads for insert to authenticated
 with check(
  private.g47_role(workspace_id) in('owner','admin','manager')
  or (private.g47_role(workspace_id)='operator' and owner_id=auth.uid())
 );
create policy g47_leads_update on public.g47_leads for update to authenticated
 using(
  private.g47_role(workspace_id) in('owner','admin','manager')
  or (private.g47_role(workspace_id)='operator' and owner_id=auth.uid())
 )
 with check(
  private.g47_role(workspace_id) in('owner','admin','manager')
  or (private.g47_role(workspace_id)='operator' and owner_id=auth.uid())
 );

create policy g47_opportunities_read on public.g47_opportunities for select to authenticated
 using(private.g47_role(workspace_id) in('owner','admin','manager','operator','analyst'));
create policy g47_opportunities_insert on public.g47_opportunities for insert to authenticated
 with check(
  private.g47_role(workspace_id) in('owner','admin','manager')
  or (private.g47_role(workspace_id)='operator' and owner_id=auth.uid())
 );
create policy g47_opportunities_update on public.g47_opportunities for update to authenticated
 using(
  private.g47_role(workspace_id) in('owner','admin','manager')
  or (private.g47_role(workspace_id)='operator' and owner_id=auth.uid())
 )
 with check(
  private.g47_role(workspace_id) in('owner','admin','manager')
  or (private.g47_role(workspace_id)='operator' and owner_id=auth.uid())
 );

grant select,insert,update on public.g47_accounts,public.g47_contacts,
 public.g47_leads,public.g47_opportunities to authenticated;

insert into private.g47_memberships values
 ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','11111111-1111-4111-8111-111111111111','owner','active'),
 ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','22222222-2222-4222-8222-222222222222','manager','active'),
 ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','33333333-3333-4333-8333-333333333333','operator','active'),
 ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','44444444-4444-4444-8444-444444444444','operator','active'),
 ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','55555555-5555-4555-8555-555555555555','analyst','active'),
 ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','66666666-6666-4666-8666-666666666666','finance_viewer','active'),
 ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','88888888-8888-4888-8888-888888888888','operator','suspended'),
 ('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb','77777777-7777-4777-8777-777777777777','operator','active');

insert into public.g47_accounts values
 ('10000000-0000-4000-8000-000000000001','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','33333333-3333-4333-8333-333333333333','Created by operator A'),
 ('10000000-0000-4000-8000-000000000002','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','22222222-2222-4222-8222-222222222222','Created by manager');
insert into public.g47_contacts values
 ('11000000-0000-4000-8000-000000000001','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','33333333-3333-4333-8333-333333333333','10000000-0000-4000-8000-000000000001','Operator-created contact');
insert into public.g47_leads values
 ('20000000-0000-4000-8000-000000000001','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','33333333-3333-4333-8333-333333333333','Lead owned by A'),
 ('20000000-0000-4000-8000-000000000002','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','44444444-4444-4444-8444-444444444444','Lead owned by B');
insert into public.g47_opportunities values
 ('30000000-0000-4000-8000-000000000001','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','33333333-3333-4333-8333-333333333333','Opportunity owned by A'),
 ('30000000-0000-4000-8000-000000000002','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','44444444-4444-4444-8444-444444444444','Opportunity owned by B');
insert into public.g47_leads values
 ('20000000-0000-4000-8000-000000000004','bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb','77777777-7777-4777-8777-777777777777','Beta-only lead');
insert into public.g47_opportunities values
 ('30000000-0000-4000-8000-000000000004','bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb','77777777-7777-4777-8777-777777777777','Beta-only opportunity');

-- Creator provenance is server-derived; active owner assignment is membership-validated.
create function private.g47_set_creator()
returns trigger language plpgsql set search_path=''
as $fn$ begin
 if auth.uid() is null then raise exception 'authenticated_creator_required' using errcode='42501'; end if;
 new.created_by := auth.uid();
 return new;
end $fn$;
create trigger g47_accounts_set_creator before insert on public.g47_accounts
for each row execute function private.g47_set_creator();
create trigger g47_contacts_set_creator before insert on public.g47_contacts
for each row execute function private.g47_set_creator();

create function private.g47_validate_active_owner()
returns trigger language plpgsql security definer set search_path=''
as $fn$ declare member_status text;
begin
 if new.owner_id is null then return new; end if;
 select m.status into member_status from private.g47_memberships m
 where m.workspace_id=new.workspace_id and m.user_id=new.owner_id;
 if found and member_status<>'active' then
  raise exception 'owner_membership_not_active' using errcode='23514';
 end if;
 -- If no membership row exists, the composite FK rejects the write.
 return new;
end $fn$;
revoke all on function private.g47_validate_active_owner() from public;
create trigger g47_leads_active_owner before insert or update of workspace_id,owner_id on public.g47_leads
for each row execute function private.g47_validate_active_owner();
create trigger g47_opportunities_active_owner before insert or update of workspace_id,owner_id on public.g47_opportunities
for each row execute function private.g47_validate_active_owner();

set role authenticated;
select set_config('request.jwt.claim.sub','33333333-3333-4333-8333-333333333333',true);
do $operator_a$ declare n integer;
begin
 select count(*) into n from public.g47_accounts;
 if n<>2 then raise exception 'operator_should_read_workspace_accounts'; end if;
 update public.g47_accounts set name='tampered creator record'
 where id='10000000-0000-4000-8000-000000000001';
 get diagnostics n=row_count;
 if n<>0 then raise exception 'created_by_was_misused_as_assignment'; end if;
 insert into public.g47_accounts values(
  '10000000-0000-4000-8000-000000000003','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',
  '33333333-3333-4333-8333-333333333333','Operator must not create CRM company'
 );
 raise exception 'operator_account_insert_was_allowed';
exception when insufficient_privilege then null;
end $operator_a$;

do $operator_a_sales$ declare n integer;
begin
 select count(*) into n from public.g47_leads;
 if n<>2 then raise exception 'operator_should_read_workspace_leads'; end if;
 update public.g47_leads set title='Updated own lead'
 where id='20000000-0000-4000-8000-000000000001';
 get diagnostics n=row_count;
 if n<>1 then raise exception 'operator_cannot_update_own_lead'; end if;
 update public.g47_leads set title='tamper other owner'
 where id='20000000-0000-4000-8000-000000000002';
 get diagnostics n=row_count;
 if n<>0 then raise exception 'operator_updated_other_lead'; end if;
 begin
  update public.g47_leads set owner_id='44444444-4444-4444-8444-444444444444'
  where id='20000000-0000-4000-8000-000000000001';
  raise exception 'operator_reassigned_lead';
 exception when insufficient_privilege then null;
 end;
 begin
  insert into public.g47_leads values(
   '20000000-0000-4000-8000-000000000003','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',
   '44444444-4444-4444-8444-444444444444','operator creates for another'
  );
  raise exception 'operator_created_lead_for_other';
 exception when insufficient_privilege then null;
 end;
 insert into public.g47_leads values(
  '20000000-0000-4000-8000-000000000005','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',
  '33333333-3333-4333-8333-333333333333','Operator self-assigned lead'
 );
end $operator_a_sales$;

do $operator_a_opps$ declare n integer;
begin
 update public.g47_opportunities set title='Updated own opportunity'
 where id='30000000-0000-4000-8000-000000000001';
 get diagnostics n=row_count;
 if n<>1 then raise exception 'operator_cannot_update_own_opportunity'; end if;
 update public.g47_opportunities set title='tamper other opportunity'
 where id='30000000-0000-4000-8000-000000000002';
 get diagnostics n=row_count;
 if n<>0 then raise exception 'operator_updated_other_opportunity'; end if;
 insert into public.g47_opportunities values(
  '30000000-0000-4000-8000-000000000005','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',
  '33333333-3333-4333-8333-333333333333','Operator self-assigned opportunity'
 );
end $operator_a_opps$;

select set_config('request.jwt.claim.sub','22222222-2222-4222-8222-222222222222',true);
do $manager$ declare n integer;
begin
 update public.g47_leads set owner_id='44444444-4444-4444-8444-444444444444'
 where id='20000000-0000-4000-8000-000000000001';
 get diagnostics n=row_count;
 if n<>1 then raise exception 'manager_cannot_reassign_to_workspace_member'; end if;
 begin
  update public.g47_leads set owner_id='77777777-7777-4777-8777-777777777777'
  where id='20000000-0000-4000-8000-000000000001';
  raise exception 'cross_workspace_owner_reassignment_was_allowed';
 exception when foreign_key_violation then null;
 end;
 update public.g47_accounts set name='manager update'
 where id='10000000-0000-4000-8000-000000000001';
 get diagnostics n=row_count;
 if n<>1 then raise exception 'manager_cannot_update_account'; end if;
 insert into public.g47_accounts values(
  '10000000-0000-4000-8000-000000000003','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',
  '44444444-4444-4444-8444-444444444444','Manager-created with spoofed creator'
 );
 if (select created_by from public.g47_accounts where id='10000000-0000-4000-8000-000000000003')
    is distinct from '22222222-2222-4222-8222-222222222222'::uuid then
  raise exception 'account_creator_not_server_derived';
 end if;
 insert into public.g47_contacts values(
  '11000000-0000-4000-8000-000000000002','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',
  '44444444-4444-4444-8444-444444444444','10000000-0000-4000-8000-000000000001','Manager-created contact'
 );
 if (select created_by from public.g47_contacts where id='11000000-0000-4000-8000-000000000002')
    is distinct from '22222222-2222-4222-8222-222222222222'::uuid then
  raise exception 'contact_creator_not_server_derived';
 end if;
 begin
  update public.g47_leads set owner_id='88888888-8888-4888-8888-888888888888'
  where id='20000000-0000-4000-8000-000000000001';
  raise exception 'suspended_owner_assignment_was_allowed';
 exception when check_violation then
  if sqlerrm<>'owner_membership_not_active' then raise; end if;
 end;
 begin
  update public.g47_accounts set created_by='44444444-4444-4444-8444-444444444444'
  where id='10000000-0000-4000-8000-000000000001';
  raise exception 'creator_provenance_mutation_was_allowed';
 exception when check_violation then
  if sqlerrm<>'creator_identity_immutable' then raise; end if;
 end;
end $manager$;

select set_config('request.jwt.claim.sub','55555555-5555-4555-8555-555555555555',true);
do $analyst$ declare n integer;
begin
 select count(*) into n from public.g47_leads;
 if n<>3 then raise exception 'analyst_read_scope_failed'; end if;
 update public.g47_leads set title='analyst write'
 where id='20000000-0000-4000-8000-000000000001';
 get diagnostics n=row_count;
 if n<>0 then raise exception 'analyst_write_was_allowed'; end if;
end $analyst$;

select set_config('request.jwt.claim.sub','66666666-6666-4666-8666-666666666666',true);
do $finance_viewer$ declare n integer;
begin
 select count(*) into n from public.g47_accounts;
 if n<>0 then raise exception 'finance_viewer_saw_accounts'; end if;
 select count(*) into n from public.g47_opportunities;
 if n<>0 then raise exception 'finance_viewer_saw_opportunities'; end if;
end $finance_viewer$;

reset role;
do $catalog$ begin
 if has_table_privilege('authenticated','private.g47_memberships','SELECT') then
  raise exception 'private_memberships_exposed';
 end if;
 if not (select relrowsecurity and relforcerowsecurity from pg_class where oid='public.g47_accounts'::regclass) then
  raise exception 'accounts_RLS_missing';
 end if;
 if not (select relrowsecurity and relforcerowsecurity from pg_class where oid='public.g47_leads'::regclass) then
  raise exception 'leads_RLS_missing';
 end if;
end $catalog$;
rollback;

-- G23 CRM audit producer contract. PostgreSQL 17 ephemeral CI only.
-- Models the reviewed target contract; does not apply to Supabase.
\set ON_ERROR_STOP on
begin;

create role authenticated nologin nobypassrls;
create role anon nologin;
create schema auth;
create schema private;

create or replace function auth.uid()
returns uuid language sql stable set search_path = ''
as $$ select nullif(current_setting('request.jwt.claim.sub', true), '')::uuid $$;
grant usage on schema auth, private to authenticated;
grant execute on function auth.uid() to authenticated;

create table public.workspaces(id uuid primary key);
create table private.workspace_memberships(
  workspace_id uuid not null references public.workspaces(id),
  user_id uuid not null,
  role text not null check(role in ('owner','admin','manager','operator','analyst','finance_viewer')),
  status text not null check(status in ('invited','active','suspended')),
  primary key(workspace_id,user_id)
);
alter table private.workspace_memberships enable row level security;
alter table private.workspace_memberships force row level security;
revoke all on private.workspace_memberships from public,anon,authenticated;

create function private.is_workspace_member(p_workspace_id uuid)
returns boolean language sql stable security definer set search_path = ''
as $$
 select exists(select 1 from private.workspace_memberships wm
  where wm.workspace_id=p_workspace_id and wm.user_id=(select auth.uid()) and wm.status='active')
$$;
create function private.can_write_workspace(p_workspace_id uuid)
returns boolean language sql stable security definer set search_path = ''
as $$
 select exists(select 1 from private.workspace_memberships wm
  where wm.workspace_id=p_workspace_id and wm.user_id=(select auth.uid())
    and wm.status='active' and wm.role in ('owner','admin','manager','operator'))
$$;
revoke all on function private.is_workspace_member(uuid) from public,anon;
revoke all on function private.can_write_workspace(uuid) from public,anon;
grant execute on function private.is_workspace_member(uuid) to authenticated;
grant execute on function private.can_write_workspace(uuid) to authenticated;

insert into public.workspaces values
 ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'),
 ('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb');
insert into private.workspace_memberships values
 ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','11111111-1111-4111-8111-111111111111','owner','active'),
 ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','22222222-2222-4222-8222-222222222222','analyst','active'),
 ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','33333333-3333-4333-8333-333333333333','owner','suspended'),
 ('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb','44444444-4444-4444-8444-444444444444','owner','active');

create table public.workspace_audit_events(
 id uuid primary key default gen_random_uuid(),
 workspace_id uuid not null references public.workspaces(id),
 actor_user_id uuid,
 event_domain text not null check(event_domain in ('operations','finance','security')),
 event_type text not null check(event_type in ('account.created','account.updated','contact.created','contact.updated')),
 entity_table text not null check(entity_table in ('accounts','contacts')),
 entity_id uuid not null,
 status_before text,
 status_after text,
 created_at timestamptz not null default now()
);
alter table public.workspace_audit_events enable row level security;
alter table public.workspace_audit_events force row level security;
revoke all on public.workspace_audit_events from public,anon,authenticated;
grant select on public.workspace_audit_events to authenticated;
create policy workspace_audit_read on public.workspace_audit_events
 for select to authenticated using (
  event_domain='operations' and (select private.is_workspace_member(workspace_id))
);

create table public.accounts(
 id uuid primary key,
 workspace_id uuid not null references public.workspaces(id),
 name text not null,
 email text,
 phone text,
 notes text,
 status text not null,
 unique(workspace_id,id)
);
create table public.contacts(
 id uuid primary key,
 workspace_id uuid not null references public.workspaces(id),
 account_id uuid not null,
 name text not null,
 email text,
 phone text,
 notes text,
 status text not null,
 unique(workspace_id,id),
 foreign key(workspace_id,account_id) references public.accounts(workspace_id,id)
);
grant select,insert,update,delete on public.accounts,public.contacts to authenticated;
alter table public.accounts enable row level security;
alter table public.accounts force row level security;
alter table public.contacts enable row level security;
alter table public.contacts force row level security;

create policy accounts_legacy_contract on public.accounts as permissive for all to authenticated using(true) with check(true);
create policy contacts_legacy_contract on public.contacts as permissive for all to authenticated using(true) with check(true);
create policy accounts_member_read on public.accounts as restrictive for select to authenticated using((select private.is_workspace_member(workspace_id)));
create policy accounts_member_write on public.accounts as restrictive for all to authenticated using((select private.can_write_workspace(workspace_id))) with check((select private.can_write_workspace(workspace_id)));
create policy contacts_member_read on public.contacts as restrictive for select to authenticated using((select private.is_workspace_member(workspace_id)));
create policy contacts_member_write on public.contacts as restrictive for all to authenticated using((select private.can_write_workspace(workspace_id))) with check((select private.can_write_workspace(workspace_id)));

create function private.emit_crm_audit_event()
returns trigger
language plpgsql
security definer
set search_path = ''
as $function$
declare
 v_workspace_id uuid;
 v_entity_id uuid;
 v_actor_id uuid;
 v_event_type text;
 v_status_before text;
 v_status_after text;
begin
 if tg_op='DELETE' then
  raise exception 'crm_audit_delete_not_supported';
 end if;
 v_workspace_id := new.workspace_id;
 v_entity_id := new.id;
 v_actor_id := (select auth.uid());

 if v_workspace_id is null then
  raise exception 'crm_audit_workspace_required';
 end if;
 if tg_op='UPDATE' and new.workspace_id is distinct from old.workspace_id then
  raise exception 'crm_audit_workspace_immutable';
 end if;

 if tg_op='INSERT' then
  v_event_type := case tg_table_name
   when 'accounts' then 'account.created'
   when 'contacts' then 'contact.created'
   else null end;
  v_status_before := null;
  v_status_after := new.status;
 else
  if tg_table_name='contacts' then
   if new.name is not distinct from old.name
     and new.email is not distinct from old.email
     and new.phone is not distinct from old.phone
     and new.notes is not distinct from old.notes
     and new.status is not distinct from old.status
     and new.account_id is not distinct from old.account_id then
    return new;
   end if;
  else
   if new.name is not distinct from old.name
     and new.email is not distinct from old.email
     and new.phone is not distinct from old.phone
     and new.notes is not distinct from old.notes
     and new.status is not distinct from old.status then
    return new;
   end if;
  end if;
  v_event_type := case tg_table_name
   when 'accounts' then 'account.updated'
   when 'contacts' then 'contact.updated'
   else null end;
  if new.status is distinct from old.status then
   v_status_before := old.status;
   v_status_after := new.status;
  end if;
 end if;

 if v_event_type is null then
  raise exception 'crm_audit_unknown_source';
 end if;

 insert into public.workspace_audit_events(
  workspace_id,actor_user_id,event_domain,event_type,entity_table,entity_id,status_before,status_after
 ) values (
  v_workspace_id,v_actor_id,'operations',v_event_type,tg_table_name,v_entity_id,v_status_before,v_status_after
 );
 return new;
end
$function$;

-- Test fixture owner is postgres (BYPASSRLS in this disposable cluster).
-- Production must verify the actual trusted migration role and BYPASSRLS attribute.
alter function private.emit_crm_audit_event() owner to postgres;
revoke all on function private.emit_crm_audit_event() from public,anon,authenticated;

create trigger accounts_audit_after_write
 after insert or update on public.accounts
 for each row execute function private.emit_crm_audit_event();
create trigger contacts_audit_after_write
 after insert or update on public.contacts
 for each row execute function private.emit_crm_audit_event();

-- Audit feed intentionally has no PII or arbitrary JSON columns.
do $$
begin
 if exists(select 1 from information_schema.columns
  where table_schema='public' and table_name='workspace_audit_events'
   and column_name in ('name','email','phone','address','notes','payload','metadata','before_data','after_data')) then
  raise exception 'FAIL: audit feed contains a prohibited PII/raw payload column';
 end if;
 if not (select prosecdef from pg_proc where oid='private.emit_crm_audit_event()'::regprocedure) then
  raise exception 'FAIL: producer is not SECURITY DEFINER';
 end if;
 if (select coalesce(array_to_string(proconfig,','),'') from pg_proc where oid='private.emit_crm_audit_event()'::regprocedure) not in ('search_path=""','search_path=') then
  raise exception 'FAIL: producer search_path is not fixed empty';
 end if;
 if not (select rolbypassrls from pg_roles where rolname=(select r.rolname from pg_proc p join pg_roles r on r.oid=p.proowner where p.oid='private.emit_crm_audit_event()'::regprocedure)) then
  raise exception 'FAIL: producer owner does not bypass FORCE RLS in disposable fixture';
 end if;
end $$;

-- Seed tenant B outside the authenticated workspace-A session.
insert into public.accounts(id,workspace_id,name,status)
values('10000000-0000-4000-8000-000000000002','bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb','Tenant B','prospect');

-- Two tenant fixtures; workspace-A writes run through the authenticated trigger path.
set local role authenticated;
select set_config('request.jwt.claim.sub','11111111-1111-4111-8111-111111111111',true);
insert into public.accounts(id,workspace_id,name,email,phone,notes,status)
values('10000000-0000-4000-8000-000000000001','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',
 'Acme confidential','private@example.test','+10000000000','sensitive note','prospect');
insert into public.contacts(id,workspace_id,account_id,name,email,phone,notes,status)
values('20000000-0000-4000-8000-000000000001','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',
 '10000000-0000-4000-8000-000000000001','Contact confidential','person@example.test',
 '+10000000001','private contact note','active');
reset role;

-- Exactly one created event per source row, and no sensitive values in event columns.
do $$
begin
 if (select count(*) from public.workspace_audit_events where workspace_id='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa') <> 2 then
  raise exception 'FAIL: expected exactly two CRM create events for workspace A';
 end if;
 if exists(select 1 from public.workspace_audit_events where status_before is not null) then
  raise exception 'FAIL: create event unexpectedly has a prior status';
 end if;
end $$;

-- Status change is recorded as a safe allowlisted delta; PII is not copied.
set local role authenticated;
select set_config('request.jwt.claim.sub','11111111-1111-4111-8111-111111111111',true);
update public.contacts set status='qualified', email='changed@example.test',
 phone='+19999999999', notes='changed private note'
where id='20000000-0000-4000-8000-000000000001';
reset role;
do $$
begin
 if (select count(*) from public.workspace_audit_events where event_type='contact.updated') <> 1 then
  raise exception 'FAIL: contact update event missing or duplicated';
 end if;
 if not exists(select 1 from public.workspace_audit_events
  where event_type='contact.updated' and status_before='active' and status_after='qualified') then
  raise exception 'FAIL: safe status delta not recorded';
 end if;
end $$;

-- PII-only change is auditable, but event payload contains no PII/status delta.
set local role authenticated;
select set_config('request.jwt.claim.sub','11111111-1111-4111-8111-111111111111',true);
update public.accounts set email='new-private@example.test', phone='+18888888888',
 notes='new private note' where id='10000000-0000-4000-8000-000000000001';
-- A no-op update must not emit a new event.
update public.accounts set email='new-private@example.test', phone='+18888888888',
 notes='new private note' where id='10000000-0000-4000-8000-000000000001';
reset role;
do $$
begin
 if (select count(*) from public.workspace_audit_events where event_type='account.updated') <> 1 then
  raise exception 'FAIL: PII-only update must emit exactly one redacted event and no-op none';
 end if;
 if exists(select 1 from public.workspace_audit_events
  where event_type='account.updated' and (status_before is not null or status_after is not null)) then
  raise exception 'FAIL: PII-only update leaked a status delta';
 end if;
end $$;

-- Cross-workspace contact/account relationship is rejected by composite FK.
set local role authenticated;
select set_config('request.jwt.claim.sub','11111111-1111-4111-8111-111111111111',true);
do $$
begin
 begin
  insert into public.contacts(id,workspace_id,account_id,name,status)
  values('20000000-0000-4000-8000-000000000099','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',
   '10000000-0000-4000-8000-000000000002','forbidden','active');
  raise exception 'FAIL: cross-workspace contact parent accepted';
 exception when foreign_key_violation then null;
 end;
end $$;
reset role;

-- Verify the NOT NULL invariant independently of browser RLS rejection.
do $$
begin
 begin
  insert into public.accounts(id,workspace_id,name,status)
  values('10000000-0000-4000-8000-000000000099',null,'missing workspace','prospect');
  raise exception 'FAIL: missing workspace accepted';
 exception when not_null_violation then null;
 end;
end $$;

-- An audit write failure aborts and rolls back the CRM source mutation.
create function private.reject_selected_audit_event()
returns trigger language plpgsql set search_path=''
as $$
begin
 if current_setting('test.fail_audit',true)='on' then
  raise exception 'injected_audit_failure';
 end if;
 return new;
end $$;
create trigger fail_audit_for_test before insert on public.workspace_audit_events
 for each row execute function private.reject_selected_audit_event();

set local role authenticated;
select set_config('request.jwt.claim.sub','11111111-1111-4111-8111-111111111111',true);
select set_config('test.fail_audit','on',true);
do $$
begin
 begin
  update public.accounts set status='customer'
  where id='10000000-0000-4000-8000-000000000001';
  raise exception 'FAIL: injected audit failure did not abort CRM update';
 exception when others then
  if sqlerrm='FAIL: injected audit failure did not abort CRM update' then raise; end if;
  if sqlerrm <> 'injected_audit_failure' then raise; end if;
 end;
end $$;
select set_config('test.fail_audit','off',true);
reset role;
do $$
begin
 if (select status from public.accounts where id='10000000-0000-4000-8000-000000000001') <> 'prospect' then
  raise exception 'FAIL: CRM source update survived failed audit insert';
 end if;
end $$;

-- Workspace A owner cannot read workspace B audit events; suspended member loses access next statement.
set local role authenticated;
select set_config('request.jwt.claim.sub','11111111-1111-4111-8111-111111111111',true);
do $$
begin
 if exists(select 1 from public.workspace_audit_events where workspace_id='bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb') then
  raise exception 'FAIL: workspace A owner saw workspace B events';
 end if;
 if (select count(*) from public.workspace_audit_events where workspace_id='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa') <> 4 then
  raise exception 'FAIL: workspace A owner expected four redacted CRM events';
 end if;
end $$;
reset role;

set local role authenticated;
select set_config('request.jwt.claim.sub','33333333-3333-4333-8333-333333333333',true);
do $$
begin
 if (select count(*) from public.workspace_audit_events) <> 0 then
  raise exception 'FAIL: suspended member can read CRM audit events';
 end if;
end $$;
reset role;

do $$
begin
 if has_table_privilege('authenticated','public.workspace_audit_events','INSERT')
  or has_table_privilege('authenticated','public.workspace_audit_events','UPDATE')
  or has_table_privilege('authenticated','public.workspace_audit_events','DELETE') then
  raise exception 'FAIL: browser role can mutate audit feed';
 end if;
end $$;

rollback;

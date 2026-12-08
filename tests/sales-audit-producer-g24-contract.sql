-- G24 Sales audit producer contract. Disposable PostgreSQL 17 only.
-- No live Supabase schema, migration, trigger or data is changed.
\set ON_ERROR_STOP on
begin;
create role authenticated nologin nobypassrls;
create schema auth; create schema private;
create or replace function auth.uid() returns uuid language sql stable set search_path=''
as $$ select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid $$;
grant usage on schema auth,private to authenticated;
grant execute on function auth.uid() to authenticated;
create table public.workspaces(id uuid primary key);
create table private.workspace_memberships(workspace_id uuid not null,user_id uuid not null,role text not null,status text not null,primary key(workspace_id,user_id));
create function private.is_workspace_member(p_workspace_id uuid) returns boolean language sql stable security definer set search_path=''
as $$ select exists(select 1 from private.workspace_memberships m where m.workspace_id=p_workspace_id and m.user_id=(select auth.uid()) and m.status='active') $$;
create function private.can_write_workspace(p_workspace_id uuid) returns boolean language sql stable security definer set search_path=''
as $$ select exists(select 1 from private.workspace_memberships m where m.workspace_id=p_workspace_id and m.user_id=(select auth.uid()) and m.status='active' and m.role in ('owner','admin','manager','operator')) $$;
revoke all on function private.is_workspace_member(uuid) from public;
revoke all on function private.can_write_workspace(uuid) from public;
grant execute on function private.is_workspace_member(uuid) to authenticated;
grant execute on function private.can_write_workspace(uuid) to authenticated;
insert into public.workspaces values ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'),('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb');
insert into private.workspace_memberships values
('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','11111111-1111-4111-8111-111111111111','owner','active'),
('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb','22222222-2222-4222-8222-222222222222','owner','active'),
('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','33333333-3333-4333-8333-333333333333','analyst','active');
create table public.accounts(id uuid primary key,workspace_id uuid not null references public.workspaces(id),unique(workspace_id,id));
create table public.contacts(id uuid primary key,workspace_id uuid not null references public.workspaces(id),account_id uuid,unique(workspace_id,id),foreign key(workspace_id,account_id) references public.accounts(workspace_id,id));
create table public.leads(id uuid primary key,workspace_id uuid not null references public.workspaces(id),direction_id uuid not null,account_id uuid,contact_id uuid,title text not null,status text not null,source text,score integer,notes text,unique(workspace_id,id),foreign key(workspace_id,account_id) references public.accounts(workspace_id,id),foreign key(workspace_id,contact_id) references public.contacts(workspace_id,id));
create table public.opportunities(id uuid primary key,workspace_id uuid not null references public.workspaces(id),direction_id uuid not null,account_id uuid not null,contact_id uuid,title text not null,stage text not null,amount numeric(14,2) not null,currency text not null,probability integer,expected_close_date date,notes text,unique(workspace_id,id),foreign key(workspace_id,account_id) references public.accounts(workspace_id,id),foreign key(workspace_id,contact_id) references public.contacts(workspace_id,id));
create table public.workspace_audit_events(id bigint generated always as identity primary key,workspace_id uuid not null,actor_id uuid,domain text not null,event_type text not null,entity_table text not null,entity_id uuid not null,status_before text,status_after text,created_at timestamptz not null default now(),check(domain='operations'),check(event_type in ('lead.created','lead.updated','opportunity.created','opportunity.updated')),check(entity_table in ('leads','opportunities')));
insert into public.accounts values ('10000000-0000-4000-8000-000000000001','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'),('10000000-0000-4000-8000-000000000002','bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb');
insert into public.contacts values ('20000000-0000-4000-8000-000000000001','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','10000000-0000-4000-8000-000000000001'),('20000000-0000-4000-8000-000000000002','bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb','10000000-0000-4000-8000-000000000002');
create function private.emit_sales_audit() returns trigger language plpgsql security definer set search_path=''
as $fn$
declare v_event text; v_before text; v_after text;
begin
 if tg_table_name='leads' then
  if tg_op='INSERT' then
   v_event:='lead.created'; v_before:=null; v_after:=new.status;
  else
   if new.workspace_id is distinct from old.workspace_id then raise exception 'workspace_ownership_immutable'; end if;
   if new is not distinct from old then return new; end if;
   v_event:='lead.updated'; v_before:=old.status; v_after:=new.status;
   if v_before is not distinct from v_after then v_before:=null; v_after:=null; end if;
  end if;
 elsif tg_table_name='opportunities' then
  if tg_op='INSERT' then
   v_event:='opportunity.created'; v_before:=null; v_after:=new.stage;
  else
   if new.workspace_id is distinct from old.workspace_id then raise exception 'workspace_ownership_immutable'; end if;
   if new is not distinct from old then return new; end if;
   v_event:='opportunity.updated'; v_before:=old.stage; v_after:=new.stage;
   if v_before is not distinct from v_after then v_before:=null; v_after:=null; end if;
  end if;
 else
  raise exception 'unsupported_sales_audit_source';
 end if;
 insert into public.workspace_audit_events(workspace_id,actor_id,domain,event_type,entity_table,entity_id,status_before,status_after)
 values(new.workspace_id,(select auth.uid()),'operations',v_event,tg_table_name,new.id,v_before,v_after);
 return new;
end $fn$;
create trigger leads_audit after insert or update on public.leads for each row execute function private.emit_sales_audit();
create trigger opportunities_audit after insert or update on public.opportunities for each row execute function private.emit_sales_audit();
alter table public.workspace_audit_events enable row level security; alter table public.workspace_audit_events force row level security;
grant select on public.workspace_audit_events to authenticated;
create policy audit_select on public.workspace_audit_events for select to authenticated using (private.is_workspace_member(workspace_id));
revoke insert,update,delete on public.workspace_audit_events from authenticated;
do $policies$ declare t text; begin
 foreach t in array array['leads','opportunities'] loop
  execute format('grant select,insert,update on public.%I to authenticated',t);
  execute format('alter table public.%I enable row level security',t);
  execute format('alter table public.%I force row level security',t);
  execute format('create policy %I on public.%I for select to authenticated using (private.is_workspace_member(workspace_id))',t||'_read',t);
  execute format('create policy %I on public.%I for insert to authenticated with check (private.can_write_workspace(workspace_id))',t||'_insert',t);
  execute format('create policy %I on public.%I for update to authenticated using (private.can_write_workspace(workspace_id)) with check (private.can_write_workspace(workspace_id))',t||'_update',t);
 end loop;
end $policies$;
set local role authenticated;
select set_config('request.jwt.claim.sub','11111111-1111-4111-8111-111111111111',true);
insert into public.leads values ('40000000-0000-4000-8000-000000000001','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','aaaaaaaa-0000-4000-8000-000000000001','10000000-0000-4000-8000-000000000001','20000000-0000-4000-8000-000000000001','Sensitive lead title','new','private source',85,'private lead notes');
insert into public.opportunities values ('30000000-0000-4000-8000-000000000001','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','aaaaaaaa-0000-4000-8000-000000000001','10000000-0000-4000-8000-000000000001','20000000-0000-4000-8000-000000000001','Confidential deal title','new',98765.43,'USD',40,'2027-01-01','commercially sensitive notes');
update public.leads set status='qualified',title='changed private title',notes='changed private note' where id='40000000-0000-4000-8000-000000000001';
update public.opportunities set stage='negotiation',amount=123456.78,currency='EUR',notes='updated confidential note' where id='30000000-0000-4000-8000-000000000001';
update public.leads set title='PII-like title',notes='secret changed' where id='40000000-0000-4000-8000-000000000001';
update public.leads set title='PII-like title',notes='secret changed' where id='40000000-0000-4000-8000-000000000001';
reset role;
do $assert$ begin
 if (select count(*) from public.workspace_audit_events where workspace_id='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa')<>5 then raise exception 'FAIL: expected five sales events'; end if;
 if not exists(select 1 from public.workspace_audit_events where event_type='lead.updated' and status_before='new' and status_after='qualified') then raise exception 'FAIL: lead status delta missing'; end if;
 if not exists(select 1 from public.workspace_audit_events where event_type='opportunity.updated' and status_before='new' and status_after='negotiation') then raise exception 'FAIL: opportunity stage delta missing'; end if;
 if exists(select 1 from public.workspace_audit_events where status_before='qualified' or status_after='PII-like title') then raise exception 'FAIL: private fields leaked'; end if;
end $assert$;
do $fk$ begin
 begin
  insert into public.opportunities values ('30000000-0000-4000-8000-000000000002','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','aaaaaaaa-0000-4000-8000-000000000001','10000000-0000-4000-8000-000000000002',null,'invalid','new',1,'USD',1,null,null);
  raise exception 'FAIL: cross-workspace account accepted';
 exception when foreign_key_violation then null; end;
 begin
  insert into public.leads values ('40000000-0000-4000-8000-000000000002','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','aaaaaaaa-0000-4000-8000-000000000001',null,'20000000-0000-4000-8000-000000000002','invalid','new',null,null,null);
  raise exception 'FAIL: cross-workspace contact accepted';
 exception when foreign_key_violation then null; end;
end $fk$;
do $immutable$ begin
 begin update public.leads set workspace_id='bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb', account_id='10000000-0000-4000-8000-000000000002', contact_id='20000000-0000-4000-8000-000000000002' where id='40000000-0000-4000-8000-000000000001';
  raise exception 'FAIL: workspace reassignment accepted';
 exception when others then if sqlerrm='FAIL: workspace reassignment accepted' then raise; end if; if sqlerrm<>'workspace_ownership_immutable' then raise; end if; end;
 begin insert into public.leads(id,workspace_id,direction_id,title,status) values ('40000000-0000-4000-8000-000000000003',null,'aaaaaaaa-0000-4000-8000-000000000001','missing','new');
  raise exception 'FAIL: missing workspace accepted';
 exception when not_null_violation then null; end;
end $immutable$;
set local role authenticated; select set_config('request.jwt.claim.sub','11111111-1111-4111-8111-111111111111',true);
do $isolation$ begin if exists(select 1 from public.workspace_audit_events where workspace_id='bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb') then raise exception 'FAIL: workspace A read B audit'; end if; end $isolation$;
reset role;
update private.workspace_memberships set status='suspended' where workspace_id='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa' and user_id='11111111-1111-4111-8111-111111111111';
set local role authenticated; select set_config('request.jwt.claim.sub','11111111-1111-4111-8111-111111111111',true);
do $revoked$ begin if (select count(*) from public.workspace_audit_events)<>0 then raise exception 'FAIL: suspended member still reads audit'; end if; end $revoked$;
reset role;
do $acl$ begin
 if has_table_privilege('authenticated','public.workspace_audit_events','INSERT') or has_table_privilege('authenticated','public.workspace_audit_events','UPDATE') or has_table_privilege('authenticated','public.workspace_audit_events','DELETE') then raise exception 'FAIL: browser can mutate audit'; end if;
 if not (select prosecdef from pg_proc where oid='private.emit_sales_audit()'::regprocedure) then raise exception 'FAIL: trigger not SECURITY DEFINER'; end if;
 if (select proconfig from pg_proc where oid='private.emit_sales_audit()'::regprocedure) is distinct from array['search_path=""'] then raise exception 'FAIL: trigger search_path not empty'; end if;
end $acl$;

-- Injected audit failure must roll back the source mutation atomically.
create function private.reject_audit_for_test()
returns trigger language plpgsql set search_path=''
as $reject$
begin
 if current_setting('test.fail_audit',true)='on' then raise exception 'injected_audit_failure'; end if;
 return new;
end $reject$;
create trigger reject_audit_for_test before insert on public.workspace_audit_events
 for each row execute function private.reject_audit_for_test();
set local role authenticated;
select set_config('request.jwt.claim.sub','11111111-1111-4111-8111-111111111111',true);
select set_config('test.fail_audit','on',true);
do $rollback$
begin
 begin
  update public.leads set status='converted' where id='40000000-0000-4000-8000-000000000001';
  raise exception 'FAIL: CRM write survived audit failure';
 exception when others then
  if sqlerrm='FAIL: CRM write survived audit failure' then raise; end if;
  if sqlerrm<>'injected_audit_failure' then raise; end if;
 end;
end $rollback$;
select set_config('test.fail_audit','off',true);
reset role;
do $rollback_assert$
begin
 if (select status from public.leads where id='40000000-0000-4000-8000-000000000001')<>'qualified' then
  raise exception 'FAIL: source status changed despite audit failure';
 end if;
end $rollback_assert$;

rollback;

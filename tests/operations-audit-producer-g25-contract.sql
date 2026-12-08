-- G25 Operations audit producer contract. Disposable PostgreSQL 17 only.
\set ON_ERROR_STOP on
begin;
create role authenticated nologin nobypassrls;
create schema auth; create schema private;
create function auth.uid() returns uuid language sql stable set search_path='' as $$ select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid $$;
grant usage on schema auth,private to authenticated; grant execute on function auth.uid() to authenticated;
create table public.workspaces(id uuid primary key);
create table private.workspace_memberships(workspace_id uuid,user_id uuid,role text,status text,primary key(workspace_id,user_id));
create function private.is_workspace_member(p uuid) returns boolean language sql stable security definer set search_path='' as $$ select exists(select 1 from private.workspace_memberships m where m.workspace_id=p and m.user_id=(select auth.uid()) and m.status='active') $$;
create function private.can_write_workspace(p uuid) returns boolean language sql stable security definer set search_path='' as $$ select exists(select 1 from private.workspace_memberships m where m.workspace_id=p and m.user_id=(select auth.uid()) and m.status='active' and m.role in ('owner','admin','manager','operator')) $$;
revoke all on function private.is_workspace_member(uuid),private.can_write_workspace(uuid) from public;
grant execute on function private.is_workspace_member(uuid),private.can_write_workspace(uuid) to authenticated;
insert into public.workspaces values ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'),('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb');
insert into private.workspace_memberships values
('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','11111111-1111-4111-8111-111111111111','owner','active'),
('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb','22222222-2222-4222-8222-222222222222','owner','active'),
('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','33333333-3333-4333-8333-333333333333','analyst','active');
create table public.accounts(id uuid primary key,workspace_id uuid not null,unique(workspace_id,id));
create table public.opportunities(id uuid primary key,workspace_id uuid not null,unique(workspace_id,id),foreign key(workspace_id) references public.workspaces(id));
insert into public.accounts values ('10000000-0000-4000-8000-000000000001','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'),('10000000-0000-4000-8000-000000000002','bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb');
insert into public.opportunities values ('20000000-0000-4000-8000-000000000001','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'),('20000000-0000-4000-8000-000000000002','bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb');
create table public.tasks(id uuid primary key,workspace_id uuid not null,direction_id uuid not null,title text not null,description text,status text not null,priority text,due_at timestamptz,account_id uuid,opportunity_id uuid,assigned_to uuid,created_by uuid,unique(workspace_id,id),foreign key(workspace_id,account_id) references public.accounts(workspace_id,id),foreign key(workspace_id,opportunity_id) references public.opportunities(workspace_id,id));
create table public.activities(id uuid primary key,workspace_id uuid not null,direction_id uuid not null,activity_type text not null,subject text,details text,occurred_at timestamptz,account_id uuid,contact_id uuid,opportunity_id uuid,created_by uuid,unique(workspace_id,id),foreign key(workspace_id,account_id) references public.accounts(workspace_id,id),foreign key(workspace_id,opportunity_id) references public.opportunities(workspace_id,id));
create table public.delivery_projects(id uuid primary key,workspace_id uuid not null,direction_id uuid not null,name text not null,status text not null,start_date date,end_date date,account_id uuid,opportunity_id uuid,notes text,owner_id uuid,unique(workspace_id,id),foreign key(workspace_id,account_id) references public.accounts(workspace_id,id),foreign key(workspace_id,opportunity_id) references public.opportunities(workspace_id,id));
create table public.workspace_audit_events(id bigint generated always as identity primary key,workspace_id uuid not null,actor_id uuid,domain text not null,event_type text not null,entity_table text not null,entity_id uuid not null,status_before text,status_after text,created_at timestamptz not null default now(),check(domain='operations'),check(event_type in ('task.created','task.updated','activity.created','activity.updated','delivery_project.created','delivery_project.updated')),check(entity_table in ('tasks','activities','delivery_projects')));
create function private.emit_operations_audit() returns trigger language plpgsql security definer set search_path=''
as $fn$
declare v_event text; v_before text; v_after text; v_prefix text;
begin
 if tg_table_name not in ('tasks','activities','delivery_projects') then raise exception 'unsupported_operations_source'; end if;
 v_prefix:=case tg_table_name when 'tasks' then 'task' when 'activities' then 'activity' else 'delivery_project' end;
 if tg_op='UPDATE' then
  if new.workspace_id is distinct from old.workspace_id then raise exception 'workspace_ownership_immutable'; end if;
  if new is not distinct from old then return new; end if;
 end if;
 v_event:=v_prefix||case when tg_op='INSERT' then '.created' else '.updated' end;
 if tg_table_name='tasks' then
  v_before:=case when tg_op='UPDATE' then old.status else null end; v_after:=new.status;
 elsif tg_table_name='delivery_projects' then
  v_before:=case when tg_op='UPDATE' then old.status else null end; v_after:=new.status;
 else
  v_before:=null; v_after:=null;
 end if;
 if tg_op='UPDATE' and v_before is not distinct from v_after then v_before:=null; v_after:=null; end if;
 insert into public.workspace_audit_events(workspace_id,actor_id,domain,event_type,entity_table,entity_id,status_before,status_after)
 values(new.workspace_id,(select auth.uid()),'operations',v_event,tg_table_name,new.id,v_before,v_after);
 return new;
end $fn$;
create trigger tasks_audit after insert or update on public.tasks for each row execute function private.emit_operations_audit();
create trigger activities_audit after insert or update on public.activities for each row execute function private.emit_operations_audit();
create trigger delivery_projects_audit after insert or update on public.delivery_projects for each row execute function private.emit_operations_audit();
alter table public.workspace_audit_events enable row level security; alter table public.workspace_audit_events force row level security;
grant select on public.workspace_audit_events to authenticated;
create policy audit_read on public.workspace_audit_events for select to authenticated using(private.is_workspace_member(workspace_id));
revoke insert,update,delete on public.workspace_audit_events from authenticated;
do $rls$ declare t text; begin foreach t in array array['tasks','activities','delivery_projects'] loop
 execute format('grant select,insert,update on public.%I to authenticated',t);
 execute format('alter table public.%I enable row level security',t); execute format('alter table public.%I force row level security',t);
 execute format('create policy %I on public.%I for select to authenticated using(private.is_workspace_member(workspace_id))',t||'_read',t);
 execute format('create policy %I on public.%I for insert to authenticated with check(private.can_write_workspace(workspace_id))',t||'_insert',t);
 execute format('create policy %I on public.%I for update to authenticated using(private.can_write_workspace(workspace_id)) with check(private.can_write_workspace(workspace_id))',t||'_update',t);
end loop; end $rls$;
set local role authenticated;
select set_config('request.jwt.claim.sub','11111111-1111-4111-8111-111111111111',true);
insert into public.tasks values ('30000000-0000-4000-8000-000000000001','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','aaaaaaaa-0000-4000-8000-000000000001','Private task title','secret description','open','high',now(),'10000000-0000-4000-8000-000000000001','20000000-0000-4000-8000-000000000001',null,'11111111-1111-4111-8111-111111111111');
update public.tasks set status='done',description='new secret' where id='30000000-0000-4000-8000-000000000001';
update public.tasks set status='done',description='new secret' where id='30000000-0000-4000-8000-000000000001';
insert into public.activities values ('40000000-0000-4000-8000-000000000001','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','aaaaaaaa-0000-4000-8000-000000000001','call','Private subject','PII and conversation text',now(),'10000000-0000-4000-8000-000000000001',null,'20000000-0000-4000-8000-000000000001','11111111-1111-4111-8111-111111111111');
update public.activities set details='updated secret' where id='40000000-0000-4000-8000-000000000001';
insert into public.delivery_projects values ('50000000-0000-4000-8000-000000000001','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','aaaaaaaa-0000-4000-8000-000000000001','Confidential project','planned',current_date,null,'10000000-0000-4000-8000-000000000001','20000000-0000-4000-8000-000000000001','private project notes','11111111-1111-4111-8111-111111111111');
update public.delivery_projects set status='active',notes='secret update' where id='50000000-0000-4000-8000-000000000001';
reset role;
do $assert$ begin
 if (select count(*) from public.workspace_audit_events where workspace_id='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa')<>6 then raise exception 'FAIL: expected 7 operations events'; end if;
 if not exists(select 1 from public.workspace_audit_events where event_type='task.updated' and status_before='open' and status_after='done') then raise exception 'FAIL: task status delta absent'; end if;
 if not exists(select 1 from public.workspace_audit_events where event_type='delivery_project.updated' and status_before='planned' and status_after='active') then raise exception 'FAIL: project status delta absent'; end if;
 if exists(select 1 from public.workspace_audit_events where status_before in ('done','active') or status_after in ('Private task title','Private subject','Confidential project')) then raise exception 'FAIL: sensitive text leaked'; end if;
end $assert$;
do $fk$ begin
 begin insert into public.tasks(id,workspace_id,direction_id,title,description,status,account_id) values ('30000000-0000-4000-8000-000000000002','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','aaaaaaaa-0000-4000-8000-000000000001','bad','x','open','10000000-0000-4000-8000-000000000002'); raise exception 'FAIL: cross-workspace account accepted';
 exception when foreign_key_violation then null; end;
 begin insert into public.delivery_projects(id,workspace_id,direction_id,name,status,opportunity_id) values ('50000000-0000-4000-8000-000000000002','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','aaaaaaaa-0000-4000-8000-000000000001','bad','planned','20000000-0000-4000-8000-000000000002'); raise exception 'FAIL: cross-workspace opportunity accepted';
 exception when foreign_key_violation then null; end;
end $fk$;
set local role authenticated; select set_config('request.jwt.claim.sub','11111111-1111-4111-8111-111111111111',true);
do $isolation$ begin if exists(select 1 from public.workspace_audit_events where workspace_id='bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb') then raise exception 'FAIL: cross-workspace audit visible'; end if; end $isolation$;
reset role;
update private.workspace_memberships set status='suspended' where workspace_id='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa' and user_id='11111111-1111-4111-8111-111111111111';
set local role authenticated; select set_config('request.jwt.claim.sub','11111111-1111-4111-8111-111111111111',true);
do $revoked$ begin if (select count(*) from public.workspace_audit_events)<>0 then raise exception 'FAIL: suspended member reads audit'; end if; end $revoked$;
reset role;
do $acl$ begin
 if has_table_privilege('authenticated','public.workspace_audit_events','INSERT') or has_table_privilege('authenticated','public.workspace_audit_events','UPDATE') or has_table_privilege('authenticated','public.workspace_audit_events','DELETE') then raise exception 'FAIL: browser can write audit'; end if;
 if not (select prosecdef from pg_proc where oid='private.emit_operations_audit()'::regprocedure) then raise exception 'FAIL: producer not SECURITY DEFINER'; end if;
 if (select proconfig from pg_proc where oid='private.emit_operations_audit()'::regprocedure) is distinct from array['search_path=""'] then raise exception 'FAIL: producer search_path unsafe'; end if;
end $acl$;

-- An audit insert failure must roll back the source operation in the same transaction.
alter table public.workspace_audit_events
 add constraint injected_operations_audit_failure check (event_type <> 'task.updated') not valid;
reset role;
update private.workspace_memberships set status='active'
where workspace_id='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'
  and user_id='11111111-1111-4111-8111-111111111111';
set local role authenticated;
select set_config('request.jwt.claim.sub','11111111-1111-4111-8111-111111111111',true);
do $rollback$
begin
 begin
  update public.tasks set status='blocked'
  where id='30000000-0000-4000-8000-000000000001';
  raise exception 'FAIL: operations write survived audit failure';
 exception when others then
  if sqlerrm='FAIL: operations write survived audit failure' then raise; end if;
  if sqlstate<>'23514' then raise; end if;
 end;
end $rollback$;
reset role;
do $rollback_assert$
begin
 if (select status from public.tasks where id='30000000-0000-4000-8000-000000000001')<>'done' then
  raise exception 'FAIL: task status changed despite audit failure';
 end if;
end $rollback_assert$;
rollback;

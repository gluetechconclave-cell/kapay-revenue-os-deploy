-- G26 finance audit producer contract. Disposable PostgreSQL 17 only.
-- The contract records lifecycle state, never money, payment or free-form data.
\set ON_ERROR_STOP on
begin;
create role authenticated nologin nobypassrls;
create schema auth; create schema private;
create function auth.uid() returns uuid language sql stable set search_path=''
as $$ select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid $$;
grant usage on schema auth,private to authenticated;
grant execute on function auth.uid() to authenticated;
create table public.workspaces(id uuid primary key);
create table private.workspace_memberships(workspace_id uuid not null,user_id uuid not null,role text not null,status text not null,primary key(workspace_id,user_id));
insert into public.workspaces values ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'),('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb');
insert into private.workspace_memberships values
 ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','11111111-1111-4111-8111-111111111111','owner','active'),
 ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','22222222-2222-4222-8222-222222222222','finance_viewer','active'),
 ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','33333333-3333-4333-8333-333333333333','analyst','active'),
 ('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb','44444444-4444-4444-8444-444444444444','owner','active');
create function private.can_read_audit(p_workspace uuid,p_domain text) returns boolean
language sql stable security definer set search_path=''
as $$ select exists(select 1 from private.workspace_memberships m where m.workspace_id=p_workspace and m.user_id=(select auth.uid()) and m.status='active' and ((p_domain='finance' and m.role in ('owner','admin','finance_viewer')) or (p_domain='operations' and m.role in ('owner','admin','manager','analyst')))) $$;
create function private.can_write_finance(p_workspace uuid) returns boolean
language sql stable security definer set search_path=''
as $$ select exists(select 1 from private.workspace_memberships m where m.workspace_id=p_workspace and m.user_id=(select auth.uid()) and m.status='active' and m.role in ('owner','admin')) $$;
revoke all on function private.can_read_audit(uuid,text),private.can_write_finance(uuid) from public;
grant execute on function private.can_read_audit(uuid,text),private.can_write_finance(uuid) to authenticated;
create table public.workspace_audit_events(
 id bigint generated always as identity primary key, workspace_id uuid not null references public.workspaces(id), actor_id uuid,
 domain text not null check(domain='finance'),
 event_type text not null check(event_type in ('commission.created','commission.status_changed','payout.created','payout.status_changed','expense.created','expense.status_changed')),
 entity_table text not null check(entity_table in ('affiliate_commissions','affiliate_payouts','affiliate_expenses')),
 entity_id uuid not null,status_before text,status_after text,created_at timestamptz not null default now(),
 check ((event_type like '%.created' and status_before is null) or event_type like '%.status_changed')
);
create table public.affiliate_commissions(id uuid primary key,workspace_id uuid not null references public.workspaces(id),direction_id uuid not null,conversion_id uuid,offer_id uuid,payout_id uuid,amount numeric(14,2) not null,currency char(3) not null,status text not null,expected_payout_at date,paid_at timestamptz,external_ref text,notes text,unique(workspace_id,id));
create table public.affiliate_payouts(id uuid primary key,workspace_id uuid not null references public.workspaces(id),direction_id uuid not null,network_id uuid,payout_reference text,amount numeric(14,2) not null,currency char(3) not null,payment_method text,status text not null,requested_at timestamptz,paid_at timestamptz,notes text,unique(workspace_id,id));
alter table public.affiliate_commissions add constraint commission_payout_workspace_fk foreign key(workspace_id,payout_id) references public.affiliate_payouts(workspace_id,id);
create table public.affiliate_expenses(id uuid primary key,workspace_id uuid not null references public.workspaces(id),direction_id uuid not null,campaign_id uuid,expense_type text not null,description text,amount numeric(14,2) not null,currency char(3) not null,occurred_on date not null,status text not null,created_by uuid,unique(workspace_id,id));
create table public.user_affiliate_payout_profiles(id uuid primary key,user_id uuid not null,payout_method text,instrument_id uuid,instrument_label text,tax_residency text,notes text);
insert into public.affiliate_commissions values
 ('50000000-0000-4000-8000-000000000001','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','aaaaaaaa-0000-4000-8000-000000000001',null,null,null,500,'USD','pending',current_date,null,'private-ext-ref','private commission note'),
 ('50000000-0000-4000-8000-000000000002','bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb','bbbbbbbb-0000-4000-8000-000000000001',null,null,null,900,'EUR','pending',current_date,null,'other-ref','other note');
insert into public.affiliate_payouts values
 ('60000000-0000-4000-8000-000000000001','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','aaaaaaaa-0000-4000-8000-000000000001',null,'private-pay-ref',250,'USD','bank transfer','pending',now(),null,'private payout note'),
 ('60000000-0000-4000-8000-000000000002','bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb','bbbbbbbb-0000-4000-8000-000000000001',null,'other-pay-ref',350,'EUR','wallet','pending',now(),null,'other note');
insert into public.affiliate_expenses values ('70000000-0000-4000-8000-000000000001','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','aaaaaaaa-0000-4000-8000-000000000001',null,'ads','private expense description',75,'USD',current_date,'planned',null);
insert into public.user_affiliate_payout_profiles values ('80000000-0000-4000-8000-000000000001','11111111-1111-4111-8111-111111111111','bank','90000000-0000-4000-8000-000000000001','owner-private instrument','owner tax residence','owner private notes');
create function private.emit_finance_audit() returns trigger language plpgsql security definer set search_path=''
as $fn$
declare v_prefix text; v_event text; v_before text; v_after text;
begin
 if tg_table_name not in ('affiliate_commissions','affiliate_payouts','affiliate_expenses') then raise exception 'unsupported_finance_source'; end if;
 v_prefix:=case tg_table_name when 'affiliate_commissions' then 'commission' when 'affiliate_payouts' then 'payout' else 'expense' end;
 if tg_op='UPDATE' then
  if new.workspace_id is distinct from old.workspace_id then raise exception 'workspace_ownership_immutable'; end if;
  if new is not distinct from old then return new; end if;
  if new.status is not distinct from old.status then return new; end if;
  v_before:=old.status; v_after:=new.status; v_event:=v_prefix||'.status_changed';
 else v_before:=null; v_after:=new.status; v_event:=v_prefix||'.created'; end if;
 insert into public.workspace_audit_events(workspace_id,actor_id,domain,event_type,entity_table,entity_id,status_before,status_after)
 values(new.workspace_id,(select auth.uid()),'finance',v_event,tg_table_name,new.id,v_before,v_after);
 return new;
end $fn$;
create trigger commission_finance_audit after insert or update on public.affiliate_commissions for each row execute function private.emit_finance_audit();
create trigger payout_finance_audit after insert or update on public.affiliate_payouts for each row execute function private.emit_finance_audit();
create trigger expense_finance_audit after insert or update on public.affiliate_expenses for each row execute function private.emit_finance_audit();
alter table public.workspace_audit_events enable row level security; alter table public.workspace_audit_events force row level security;
create policy finance_audit_read on public.workspace_audit_events for select to authenticated using(private.can_read_audit(workspace_id,domain));
grant select on public.workspace_audit_events to authenticated; revoke insert,update,delete on public.workspace_audit_events from authenticated;
grant select,insert,update on public.affiliate_commissions,public.affiliate_payouts,public.affiliate_expenses to authenticated;
alter table public.affiliate_commissions enable row level security; alter table public.affiliate_commissions force row level security;
alter table public.affiliate_payouts enable row level security; alter table public.affiliate_payouts force row level security;
alter table public.affiliate_expenses enable row level security; alter table public.affiliate_expenses force row level security;
create policy finance_source_read on public.affiliate_commissions for select to authenticated using(private.can_write_finance(workspace_id));
create policy payout_source_read on public.affiliate_payouts for select to authenticated using(private.can_write_finance(workspace_id));
create policy expense_source_read on public.affiliate_expenses for select to authenticated using(private.can_write_finance(workspace_id));
create policy finance_source_write on public.affiliate_commissions for all to authenticated using(private.can_write_finance(workspace_id)) with check(private.can_write_finance(workspace_id));
create policy payout_source_write on public.affiliate_payouts for all to authenticated using(private.can_write_finance(workspace_id)) with check(private.can_write_finance(workspace_id));
create policy expense_source_write on public.affiliate_expenses for all to authenticated using(private.can_write_finance(workspace_id)) with check(private.can_write_finance(workspace_id));
alter table public.user_affiliate_payout_profiles enable row level security; alter table public.user_affiliate_payout_profiles force row level security;
grant select on public.user_affiliate_payout_profiles to authenticated;
create policy payout_profile_owner_only on public.user_affiliate_payout_profiles for select to authenticated using(user_id=(select auth.uid()));
set local role authenticated; select set_config('request.jwt.claim.sub','11111111-1111-4111-8111-111111111111',true);
update public.affiliate_commissions set status='approved',amount=700,currency='EUR',external_ref='new-secret',notes='new secret' where id='50000000-0000-4000-8000-000000000001';
update public.affiliate_payouts set status='processing',amount=300,payment_method='new secret',notes='new private note' where id='60000000-0000-4000-8000-000000000001';
update public.affiliate_expenses set status='incurred',amount=80,description='updated private detail' where id='70000000-0000-4000-8000-000000000001';
-- Money/notes-only changes must not create additional audit events.
update public.affiliate_commissions set amount=701,notes='private amount-only edit' where id='50000000-0000-4000-8000-000000000001';
update public.affiliate_payouts set amount=301,notes='private payout-only edit' where id='60000000-0000-4000-8000-000000000001';
update public.affiliate_expenses set amount=81,description='private expense-only edit' where id='70000000-0000-4000-8000-000000000001';
reset role;
do $assert$
begin
 if (select count(*) from public.workspace_audit_events where workspace_id='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa')<>3 then raise exception 'FAIL: expected three finance lifecycle events'; end if;
 if (select count(*) from public.workspace_audit_events where workspace_id='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa')<>3 then raise exception 'FAIL: money-only edits emitted audit events'; end if;
 if exists(select 1 from public.workspace_audit_events where status_before in ('approved','processing','incurred') or status_after not in ('approved','processing','incurred')) then raise exception 'FAIL: finance status payload invalid'; end if;
 if exists(select 1 from public.workspace_audit_events where to_jsonb(workspace_audit_events)::text ~* '(amount|currency|payment|external_ref|notes|description|instrument|tax)') then raise exception 'FAIL: sensitive finance field leaked'; end if;
 if not (select prosecdef from pg_proc where oid='private.emit_finance_audit()'::regprocedure) then raise exception 'FAIL: producer is not SECURITY DEFINER'; end if;
 if (select proconfig from pg_proc where oid='private.emit_finance_audit()'::regprocedure) is distinct from array['search_path=""'] then raise exception 'FAIL: producer search_path unsafe'; end if;
end $assert$;
insert into public.workspace_audit_events(workspace_id,actor_id,domain,event_type,entity_table,entity_id)
values('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',null,'finance','commission.created','affiliate_commissions','50000000-0000-4000-8000-000000000001');
set local role authenticated; select set_config('request.jwt.claim.sub','22222222-2222-4222-8222-222222222222',true);
do $viewer$
begin
 if (select count(*) from public.workspace_audit_events)<>4 then raise exception 'FAIL: finance viewer cannot read finance events'; end if;
 if exists(select 1 from public.affiliate_payouts where workspace_id='bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb') then raise exception 'FAIL: cross-workspace payout visible'; end if;
 if exists(select 1 from public.affiliate_payouts where workspace_id='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa') then raise exception 'FAIL: finance viewer can read raw payout rows'; end if;
 if exists(select 1 from public.affiliate_commissions where workspace_id='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa') then raise exception 'FAIL: finance viewer can read raw commission rows'; end if;
 if exists(select 1 from public.user_affiliate_payout_profiles) then raise exception 'FAIL: finance viewer sees another member personal payout profile'; end if;
end $viewer$;
do $write_guard$
begin
 begin update public.affiliate_commissions set status='paid' where id='50000000-0000-4000-8000-000000000001';
 exception when insufficient_privilege then return; end;
 if (select status from public.affiliate_commissions where id='50000000-0000-4000-8000-000000000001')='paid' then raise exception 'FAIL: finance viewer wrote ledger status'; end if;
end $write_guard$;
reset role;
-- Composite tenant FK rejects a commission linked to another workspace's payout.
reset role;
do $composite_fk$
begin
 begin
  insert into public.affiliate_commissions(id,workspace_id,direction_id,payout_id,amount,currency,status)
  values('50000000-0000-4000-8000-000000000003','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','aaaaaaaa-0000-4000-8000-000000000001','60000000-0000-4000-8000-000000000002',1,'USD','pending');
  raise exception 'FAIL: cross-workspace payout reference accepted';
 exception when foreign_key_violation then null;
 end;
end $composite_fk$;
set local role authenticated; select set_config('request.jwt.claim.sub','44444444-4444-4444-8444-444444444444',true);
do $isolation$ begin if exists(select 1 from public.workspace_audit_events where workspace_id='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa') then raise exception 'FAIL: workspace B sees workspace A finance'; end if; end $isolation$;
reset role;
update private.workspace_memberships set status='suspended' where workspace_id='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa' and user_id='22222222-2222-4222-8222-222222222222';
set local role authenticated; select set_config('request.jwt.claim.sub','22222222-2222-4222-8222-222222222222',true);
do $revoked$ begin if (select count(*) from public.workspace_audit_events)<>0 then raise exception 'FAIL: suspended finance viewer still reads audit'; end if; end $revoked$;
reset role;
alter table public.workspace_audit_events add constraint injected_finance_audit_failure check(event_type <> 'commission.status_changed') not valid;
update private.workspace_memberships set status='active' where workspace_id='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa' and user_id='11111111-1111-4111-8111-111111111111';
set local role authenticated; select set_config('request.jwt.claim.sub','11111111-1111-4111-8111-111111111111',true);
do $rollback$
begin
 begin update public.affiliate_commissions set status='rejected' where id='50000000-0000-4000-8000-000000000001';
  raise exception 'FAIL: finance write survived audit failure';
 exception when others then
  if sqlerrm='FAIL: finance write survived audit failure' then raise; end if;
  if sqlstate<>'23514' then raise; end if;
 end;
end $rollback$;
reset role;
do $rollback_assert$ begin if (select status from public.affiliate_commissions where id='50000000-0000-4000-8000-000000000001')<>'approved' then raise exception 'FAIL: commission changed despite audit failure'; end if; end $rollback_assert$;
rollback;

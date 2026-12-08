-- G31 payout settlement callback contract; disposable PostgreSQL only.
begin;
create schema finance_g31;
create table finance_g31.payouts(
 id uuid primary key,workspace_id uuid not null,currency char(3) not null,
 status text not null check(status in ('processing','paid','failed')),
 provider_key text not null,provider_account_key text not null,provider_execution_ref text not null,
 settlement_reference text,settlement_amount numeric(20,4),settled_at timestamptz,failure_code text,
 unique(workspace_id,id),unique(provider_key,provider_account_key,provider_execution_ref),unique(workspace_id,settlement_reference)
);
create table finance_g31.allocations(
 id uuid primary key,workspace_id uuid not null,payout_id uuid not null,amount numeric(20,4) not null,currency char(3) not null,
 foreign key(workspace_id,payout_id) references finance_g31.payouts(workspace_id,id)
);
create table finance_g31.inbox(
 id uuid primary key,provider_key text not null,provider_event_id text not null,body_sha256 char(64) not null,
 provider_account_key text not null,provider_execution_ref text not null,outcome text not null check(outcome in ('paid','failed')),
 settlement_reference text,amount numeric(20,4),currency char(3),failure_code text,
 workspace_id uuid,payout_id uuid,state text not null check(state in ('received','processing','processed','quarantined')),
 unique(provider_key,provider_event_id),foreign key(workspace_id,payout_id) references finance_g31.payouts(workspace_id,id)
);
create table finance_g31.conflicts(id bigint generated always as identity primary key,provider_key text,event_id text,original_digest char(64),new_digest char(64),reason_code text);
create table finance_g31.audit_events(id bigint generated always as identity primary key,workspace_id uuid,payout_id uuid,event_type text,status_before text,status_after text);
create function finance_g31.prevent_conflict_mutation() returns trigger language plpgsql as $trigger$ begin raise exception 'conflict_log_append_only' using errcode='23514'; end $trigger$;
create trigger conflict_log_immutable before update or delete on finance_g31.conflicts for each row execute function finance_g31.prevent_conflict_mutation();
create function finance_g31.receive_event(p_id uuid,p_provider text,p_event text,p_digest char(64),p_account text,p_exec text,p_outcome text,p_settlement text,p_amount numeric,p_currency char(3),p_failure text)
returns text language plpgsql as $$
declare v_existing finance_g31.inbox%rowtype; v_payout finance_g31.payouts%rowtype;
begin
 select * into v_existing from finance_g31.inbox where provider_key=p_provider and provider_event_id=p_event for update;
 if found then
  if v_existing.body_sha256=p_digest and v_existing.provider_account_key=p_account and v_existing.provider_execution_ref=p_exec then return 'duplicate'; end if;
  insert into finance_g31.conflicts(provider_key,event_id,original_digest,new_digest,reason_code) values(p_provider,p_event,v_existing.body_sha256,p_digest,'event_digest_or_correlation_conflict');
  if v_existing.state not in ('processed','quarantined') then update finance_g31.inbox set state='quarantined' where id=v_existing.id; end if;
  return 'conflict';
 end if;
 select * into v_payout from finance_g31.payouts where provider_key=p_provider and provider_account_key=p_account and provider_execution_ref=p_exec for update;
 if not found then
  insert into finance_g31.inbox(id,provider_key,provider_event_id,body_sha256,provider_account_key,provider_execution_ref,outcome,settlement_reference,amount,currency,failure_code,state)
  values(p_id,p_provider,p_event,p_digest,p_account,p_exec,p_outcome,p_settlement,p_amount,p_currency,p_failure,'quarantined');
  return 'quarantined_unknown_reference';
 end if;
 insert into finance_g31.inbox(id,provider_key,provider_event_id,body_sha256,provider_account_key,provider_execution_ref,outcome,settlement_reference,amount,currency,failure_code,workspace_id,payout_id,state)
 values(p_id,p_provider,p_event,p_digest,p_account,p_exec,p_outcome,p_settlement,p_amount,p_currency,p_failure,v_payout.workspace_id,v_payout.id,'received');
 return 'received';
end $$;
create function finance_g31.apply_event(p_provider text,p_event text) returns text language plpgsql as $$
declare e finance_g31.inbox%rowtype; p finance_g31.payouts%rowtype; v_total numeric(20,4);
begin
 select * into e from finance_g31.inbox where provider_key=p_provider and provider_event_id=p_event for update;
 if not found then raise exception 'settlement_event_not_found' using errcode='23503'; end if;
 if e.state='processed' then return 'duplicate'; end if;
 if e.state<>'received' or e.payout_id is null or e.workspace_id is null then return 'quarantined'; end if;
 select * into p from finance_g31.payouts where workspace_id=e.workspace_id and id=e.payout_id for update;
 if not found or p.status<>'processing' then update finance_g31.inbox set state='quarantined' where id=e.id; return 'quarantined_payout_state'; end if;
 if e.outcome='paid' then
  select coalesce(sum(amount),0) into v_total from finance_g31.allocations where workspace_id=p.workspace_id and payout_id=p.id and currency=p.currency;
  if e.settlement_reference is null or e.amount is null or e.currency<>p.currency or e.amount<>v_total then
   update finance_g31.inbox set state='quarantined' where id=e.id; return 'quarantined_reconciliation_mismatch';
  end if;
  begin
   update finance_g31.payouts set status='paid',settlement_reference=e.settlement_reference,settlement_amount=e.amount,settled_at=now() where workspace_id=p.workspace_id and id=p.id;
  exception when unique_violation then
   update finance_g31.inbox set state='quarantined' where id=e.id; return 'quarantined_duplicate_settlement_reference';
  end;
 else
  if e.failure_code is null or length(trim(e.failure_code))=0 then update finance_g31.inbox set state='quarantined' where id=e.id; return 'quarantined_failure_code'; end if;
  update finance_g31.payouts set status='failed',failure_code=e.failure_code where workspace_id=p.workspace_id and id=p.id;
 end if;
 insert into finance_g31.audit_events(workspace_id,payout_id,event_type,status_before,status_after) values(p.workspace_id,p.id,'payout.'||e.outcome,p.status,e.outcome);
 update finance_g31.inbox set state='processed' where id=e.id;
 return 'processed';
end $$;
insert into finance_g31.payouts values
 ('aaaaaaaa-0000-4000-8000-000000000001','11111111-1111-4111-8111-111111111111','USD','processing','mockpay','acct-A','exec-001',null,null,null,null),
 ('bbbbbbbb-0000-4000-8000-000000000001','22222222-2222-4222-8222-222222222222','USD','processing','mockpay','acct-B','exec-001',null,null,null,null);
insert into finance_g31.allocations values
 ('cccccccc-0000-4000-8000-000000000001','11111111-1111-4111-8111-111111111111','aaaaaaaa-0000-4000-8000-000000000001',40,'USD'),
 ('dddddddd-0000-4000-8000-000000000001','11111111-1111-4111-8111-111111111111','aaaaaaaa-0000-4000-8000-000000000001',60,'USD');
do $$ begin
 if finance_g31.receive_event('10000000-0000-4000-8000-000000000001','mockpay','evt-1',repeat('a',64),'acct-A','exec-001','paid','settle-001',100,'USD',null)<>'received' then raise exception 'receive_failed'; end if;
 if finance_g31.receive_event('10000000-0000-4000-8000-000000000002','mockpay','evt-1',repeat('a',64),'acct-A','exec-001','paid','settle-001',100,'USD',null)<>'duplicate' then raise exception 'same_event_duplicate_failed'; end if;
 if finance_g31.receive_event('10000000-0000-4000-8000-000000000003','mockpay','evt-1',repeat('b',64),'acct-A','exec-001','paid','settle-001',100,'USD',null)<>'conflict' then raise exception 'changed_digest_conflict_failed'; end if;
 if (select workspace_id from finance_g31.inbox where provider_event_id='evt-1')<>'11111111-1111-4111-8111-111111111111' then raise exception 'workspace_not_derived_from_payout'; end if;
 if (select state from finance_g31.inbox where provider_event_id='evt-1')<>'quarantined' then raise exception 'pending_conflict_not_quarantined'; end if;
 if finance_g31.receive_event('10000000-0000-4000-8000-000000000004','mockpay','evt-unknown',repeat('c',64),'acct-X','no-such-ref','paid','settle-x',1,'USD',null)<>'quarantined_unknown_reference' then raise exception 'unknown_reference_not_quarantined'; end if;
 begin update finance_g31.conflicts set reason_code='tampered' where provider_key='mockpay' and event_id='evt-1'; raise exception 'conflict_log_mutation_not_rejected'; exception when check_violation then null; end;
end $$;
-- Separate clean event: wrong amount/currency is quarantined without changing payout.
insert into finance_g31.inbox values ('10000000-0000-4000-8000-000000000008','mockpay','evt-currency',repeat('9',64),'acct-A','exec-001','paid','settle-currency',100,'EUR',null,'11111111-1111-4111-8111-111111111111','aaaaaaaa-0000-4000-8000-000000000001','received');
do $assert$ begin
 if finance_g31.apply_event('mockpay','evt-currency')<>'quarantined_reconciliation_mismatch' then raise exception 'currency_mismatch_not_quarantined'; end if;
end $assert$;
insert into finance_g31.inbox values ('10000000-0000-4000-8000-000000000005','mockpay','evt-bad',repeat('d',64),'acct-A','exec-001','paid','settle-bad',99,'USD',null,'11111111-1111-4111-8111-111111111111','aaaaaaaa-0000-4000-8000-000000000001','received');
do $$ begin
 if finance_g31.apply_event('mockpay','evt-bad')<>'quarantined_reconciliation_mismatch' then raise exception 'mismatch_not_quarantined'; end if;
 if (select status from finance_g31.payouts where id='aaaaaaaa-0000-4000-8000-000000000001')<>'processing' then raise exception 'mismatch_changed_payout'; end if;
end $$;
-- Valid event is applied atomically.
insert into finance_g31.inbox values ('10000000-0000-4000-8000-000000000006','mockpay','evt-good',repeat('e',64),'acct-A','exec-001','paid','settle-good',100,'USD',null,'11111111-1111-4111-8111-111111111111','aaaaaaaa-0000-4000-8000-000000000001','received');
alter table finance_g31.audit_events add constraint fail_paid_audit check(event_type<>'payout.paid') not valid;
do $assert$ begin
 begin perform finance_g31.apply_event('mockpay','evt-good'); raise exception 'audit_failure_not_rolled_back'; exception when check_violation then null; end;
 if (select status from finance_g31.payouts where id='aaaaaaaa-0000-4000-8000-000000000001')<>'processing' then raise exception 'audit_failure_changed_payout'; end if;
 if (select state from finance_g31.inbox where provider_event_id='evt-good')<>'received' then raise exception 'audit_failure_changed_inbox'; end if;
end $assert$;
alter table finance_g31.audit_events drop constraint fail_paid_audit;
do $assert$ begin
 if finance_g31.apply_event('mockpay','evt-good')<>'processed' then raise exception 'valid_event_not_processed'; end if;
 if (select status from finance_g31.payouts where id='aaaaaaaa-0000-4000-8000-000000000001')<>'paid' then raise exception 'payout_not_marked_paid'; end if;
 if finance_g31.apply_event('mockpay','evt-good')<>'duplicate' then raise exception 'processed_event_not_idempotent'; end if;
end $assert$;
-- A different provider account key correlates to the second workspace only.
insert into finance_g31.inbox values ('10000000-0000-4000-8000-000000000007','mockpay','evt-account-b',repeat('f',64),'acct-B','exec-001','failed',null,null,null,'provider_declined','22222222-2222-4222-8222-222222222222','bbbbbbbb-0000-4000-8000-000000000001','received');
do $$ begin
 if finance_g31.apply_event('mockpay','evt-account-b')<>'processed' then raise exception 'failed_callback_not_processed'; end if;
 if (select status from finance_g31.payouts where id='bbbbbbbb-0000-4000-8000-000000000001')<>'failed' then raise exception 'failed_callback_not_applied'; end if;
end $$;
rollback;
-- G33 disposable PostgreSQL contract: append-only gross refund/chargeback adjustments.
begin;
create schema finance_g33;
create table finance_g33.conversions(
 id uuid primary key,workspace_id uuid not null,gross_amount numeric(20,4) not null check(gross_amount>0),
 currency char(3) not null,unique(workspace_id,id)
);
create table finance_g33.provider_refs(
 provider_key text not null,account_key text not null,external_conversion_ref text not null,
 workspace_id uuid not null,conversion_id uuid not null,
 primary key(provider_key,account_key,external_conversion_ref),
 foreign key(workspace_id,conversion_id) references finance_g33.conversions(workspace_id,id)
);
create table finance_g33.events(
 id uuid primary key,provider_key text not null,event_id text not null,digest char(64) not null,
 workspace_id uuid not null,conversion_id uuid not null,event_type text not null check(event_type in ('refund','chargeback','reversal')),
 amount numeric(20,4) not null check(amount>0),currency char(3) not null,
 reverses_event_id uuid,created_at timestamptz not null default now(),
 unique(provider_key,event_id),unique(workspace_id,id),
 foreign key(workspace_id,conversion_id) references finance_g33.conversions(workspace_id,id),
 foreign key(workspace_id,reverses_event_id) references finance_g33.events(workspace_id,id)
);
create table finance_g33.conflicts(
 id bigint generated always as identity primary key,provider_key text,event_id text,
 original_digest char(64),new_digest char(64),reason text not null
);
create table finance_g33.quarantine(
 id bigint generated always as identity primary key,provider_key text,event_id text,digest char(64),reason text not null
);
create table finance_g33.decisions(
 id bigint generated always as identity primary key,workspace_id uuid not null,event_id uuid not null,
 decision text not null check(decision in ('approved','rejected')),reviewer_id uuid not null,
 reason text not null,decided_at timestamptz not null default now(),unique(event_id),
 foreign key(workspace_id,event_id) references finance_g33.events(workspace_id,id)
);
create table finance_g33.ledger(
 id bigint generated always as identity primary key,workspace_id uuid not null,conversion_id uuid not null,
 event_id uuid not null,entry_type text not null check(entry_type in ('refund','chargeback','reversal')),
 amount numeric(20,4) not null check(amount>0),currency char(3) not null,created_at timestamptz not null default now(),
 unique(event_id),
 foreign key(workspace_id,conversion_id) references finance_g33.conversions(workspace_id,id),
 foreign key(workspace_id,event_id) references finance_g33.events(workspace_id,id)
);
create function finance_g33.reject_mutation() returns trigger language plpgsql as $trigger$
begin raise exception 'append_only_record' using errcode='23514'; end
$trigger$;
create trigger events_immutable before update or delete on finance_g33.events for each row execute function finance_g33.reject_mutation();
create trigger decisions_immutable before update or delete on finance_g33.decisions for each row execute function finance_g33.reject_mutation();
create trigger ledger_immutable before update or delete on finance_g33.ledger for each row execute function finance_g33.reject_mutation();
create trigger conflicts_immutable before update or delete on finance_g33.conflicts for each row execute function finance_g33.reject_mutation();

create function finance_g33.receive_adjustment(
 p_id uuid,p_provider text,p_account text,p_external_ref text,p_event text,p_digest char(64),
 p_type text,p_amount numeric,p_currency char(3),p_reverses_event text default null
) returns text language plpgsql as $$
declare v_ref finance_g33.provider_refs%rowtype; v_existing finance_g33.events%rowtype; v_reverse uuid;
begin
 select * into v_ref from finance_g33.provider_refs
 where provider_key=p_provider and account_key=p_account and external_conversion_ref=p_external_ref;
 if not found then
  insert into finance_g33.quarantine(provider_key,event_id,digest,reason)
  values(p_provider,p_event,p_digest,'unknown_conversion_reference');
  return 'quarantined_unknown_conversion';
 end if;
 if p_currency<>(select currency from finance_g33.conversions where workspace_id=v_ref.workspace_id and id=v_ref.conversion_id) then
  insert into finance_g33.quarantine(provider_key,event_id,digest,reason)
  values(p_provider,p_event,p_digest,'currency_mismatch');
  return 'quarantined_currency_mismatch';
 end if;
 if p_type not in ('refund','chargeback','reversal') or p_amount is null or p_amount<=0 then
  return 'invalid_adjustment';
 end if;
 if p_reverses_event is not null then
  select id into v_reverse from finance_g33.events
  where provider_key=p_provider and event_id=p_reverses_event
   and workspace_id=v_ref.workspace_id and conversion_id=v_ref.conversion_id;
  if not found then return 'unknown_reversal_target'; end if;
 end if;
 insert into finance_g33.events(id,provider_key,event_id,digest,workspace_id,conversion_id,event_type,amount,currency,reverses_event_id)
 values(p_id,p_provider,p_event,p_digest,v_ref.workspace_id,v_ref.conversion_id,p_type,p_amount,p_currency,v_reverse)
 on conflict(provider_key,event_id) do nothing;
 if found then return 'received'; end if;
 select * into v_existing from finance_g33.events where provider_key=p_provider and event_id=p_event for update;
 if v_existing.digest=p_digest and v_existing.workspace_id=v_ref.workspace_id
  and v_existing.conversion_id=v_ref.conversion_id then return 'duplicate'; end if;
 insert into finance_g33.conflicts(provider_key,event_id,original_digest,new_digest,reason)
 values(p_provider,p_event,v_existing.digest,p_digest,'digest_or_conversion_conflict');
 return 'conflict';
end $$;

create function finance_g33.decide_adjustment(p_event uuid,p_reviewer uuid,p_decision text,p_reason text)
returns text language plpgsql as $$
declare e finance_g33.events%rowtype; c finance_g33.conversions%rowtype;
 v_used numeric(20,4); v_reversed numeric(20,4); v_original numeric(20,4);
begin
 select * into e from finance_g33.events where id=p_event;
 if not found then return 'event_not_found'; end if;
 select * into c from finance_g33.conversions where workspace_id=e.workspace_id and id=e.conversion_id for update;
 if not found then return 'conversion_not_found'; end if;
 if p_reviewer is null or p_reason is null or length(trim(p_reason))=0 then return 'review_metadata_required'; end if;
 if p_decision not in ('approved','rejected') then return 'invalid_decision'; end if;
 if exists(select 1 from finance_g33.decisions where event_id=e.id) then return 'already_decided'; end if;
 if p_decision='approved' then
  if e.event_type in ('refund','chargeback') then
   select coalesce(sum(case when l.entry_type in ('refund','chargeback') then l.amount else -l.amount end),0)
    into v_used from finance_g33.ledger l where l.workspace_id=e.workspace_id and l.conversion_id=e.conversion_id;
   if v_used+e.amount>c.gross_amount then
    insert into finance_g33.decisions(workspace_id,event_id,decision,reviewer_id,reason)
    values(e.workspace_id,e.id,'rejected',p_reviewer,'gross_adjustment_limit_exceeded: '||p_reason);
    return 'gross_adjustment_limit_exceeded';
   end if;
  else
   select amount into v_original from finance_g33.ledger
    where workspace_id=e.workspace_id and event_id=e.reverses_event_id and entry_type in ('refund','chargeback');
   if not found then return 'reversal_target_not_approved'; end if;
   select coalesce(sum(amount),0) into v_reversed from finance_g33.ledger
    where workspace_id=e.workspace_id and entry_type='reversal'
     and event_id in (select id from finance_g33.events where reverses_event_id=e.reverses_event_id);
   if e.amount>v_original-v_reversed then
    insert into finance_g33.decisions(workspace_id,event_id,decision,reviewer_id,reason)
    values(e.workspace_id,e.id,'rejected',p_reviewer,'reversal_exceeds_remaining_original: '||p_reason);
    return 'reversal_exceeds_remaining_original';
   end if;
  end if;
 end if;
 insert into finance_g33.decisions(workspace_id,event_id,decision,reviewer_id,reason)
 values(e.workspace_id,e.id,p_decision,p_reviewer,p_reason);
 if p_decision='approved' then
  insert into finance_g33.ledger(workspace_id,conversion_id,event_id,entry_type,amount,currency)
  values(e.workspace_id,e.conversion_id,e.id,e.event_type,e.amount,e.currency);
 end if;
 return p_decision;
end $$;

insert into finance_g33.conversions values
 ('aaaaaaaa-0000-4000-8000-000000000001','11111111-1111-4111-8111-111111111111',100,'USD'),
 ('bbbbbbbb-0000-4000-8000-000000000001','22222222-2222-4222-8222-222222222222',50,'EUR');
insert into finance_g33.provider_refs values
 ('mock','acct-a','order-a','11111111-1111-4111-8111-111111111111','aaaaaaaa-0000-4000-8000-000000000001'),
 ('mock','acct-b','order-b','22222222-2222-4222-8222-222222222222','bbbbbbbb-0000-4000-8000-000000000001');
do $assert$ declare v_id uuid:='10000000-0000-4000-8000-000000000001'; v_reversal uuid:='10000000-0000-4000-8000-000000000004'; v_excess uuid:='10000000-0000-4000-8000-000000000003';
begin
 if finance_g33.receive_adjustment(v_id,'mock','acct-a','order-a','refund-1',repeat('a',64),'refund',40,'USD')<>'received' then raise exception 'refund_receipt_failed'; end if;
 alter table finance_g33.ledger add constraint fail_first_refund check(event_id<>'10000000-0000-4000-8000-000000000001') not valid;
 begin
  perform finance_g33.decide_adjustment(v_id,'99999999-9999-4999-8999-999999999999','approved','injected audit/ledger failure');
  raise exception 'ledger_failure_not_injected';
 exception when check_violation then null;
 end;
 if exists(select 1 from finance_g33.decisions where event_id=v_id) or exists(select 1 from finance_g33.ledger where event_id=v_id) then raise exception 'partial_decision_after_ledger_failure'; end if;
 alter table finance_g33.ledger drop constraint fail_first_refund;
 if finance_g33.receive_adjustment('10000000-0000-4000-8000-000000000002','mock','acct-a','order-a','refund-1',repeat('a',64),'refund',40,'USD')<>'duplicate' then raise exception 'duplicate_event_failed'; end if;
 if finance_g33.receive_adjustment('10000000-0000-4000-8000-000000000009','mock','acct-a','order-a','refund-1',repeat('b',64),'refund',40,'USD')<>'conflict' then raise exception 'changed_digest_not_conflicted'; end if;
 if finance_g33.decide_adjustment(v_id,'99999999-9999-4999-8999-999999999999','approved','reviewed provider refund')<>'approved' then raise exception 'refund_approval_failed'; end if;
 if finance_g33.receive_adjustment(v_excess,'mock','acct-a','order-a','chargeback-1',repeat('c',64),'chargeback',70,'USD')<>'received' then raise exception 'chargeback_receipt_failed'; end if;
 if finance_g33.decide_adjustment(v_excess,'99999999-9999-4999-8999-999999999999','approved','reviewed chargeback')<>'gross_adjustment_limit_exceeded' then raise exception 'gross_cap_not_enforced'; end if;
 if (select decision from finance_g33.decisions where event_id=v_excess)<>'rejected' then raise exception 'gross_cap_rejection_not_audited'; end if;
 if finance_g33.receive_adjustment(v_reversal,'mock','acct-a','order-a','reversal-1',repeat('d',64),'reversal',15,'USD','refund-1')<>'received' then raise exception 'reversal_receipt_failed'; end if;
 if finance_g33.decide_adjustment(v_reversal,'99999999-9999-4999-8999-999999999999','approved','reviewed refund reversal')<>'approved' then raise exception 'valid_reversal_failed'; end if;
 if finance_g33.receive_adjustment('10000000-0000-4000-8000-000000000005','mock','acct-a','order-a','reversal-2',repeat('e',64),'reversal',30,'USD','refund-1')<>'received' then raise exception 'second_reversal_receipt_failed'; end if;
 if finance_g33.decide_adjustment('10000000-0000-4000-8000-000000000005','99999999-9999-4999-8999-999999999999','approved','excess reversal')<>'reversal_exceeds_remaining_original' then raise exception 'reversal_cap_not_enforced'; end if;
 if finance_g33.receive_adjustment('10000000-0000-4000-8000-000000000006','mock','acct-a','order-a','wrong-currency',repeat('f',64),'refund',5,'EUR')<>'quarantined_currency_mismatch' then raise exception 'currency_mismatch_not_quarantined'; end if;
 if finance_g33.receive_adjustment('10000000-0000-4000-8000-000000000007','mock','acct-z','unknown','unknown-order',repeat('1',64),'refund',5,'USD')<>'quarantined_unknown_conversion' then raise exception 'unknown_conversion_not_quarantined'; end if;
 if (select count(*) from finance_g33.ledger where conversion_id='aaaaaaaa-0000-4000-8000-000000000001')<>2 then raise exception 'ledger_entries_unexpected'; end if;
 if (select sum(case when entry_type in ('refund','chargeback') then amount else -amount end) from finance_g33.ledger where conversion_id='aaaaaaaa-0000-4000-8000-000000000001')<>25 then raise exception 'net_gross_adjustment_wrong'; end if;
 begin update finance_g33.ledger set amount=999 where event_id=v_id; raise exception 'ledger_mutation_allowed'; exception when check_violation then null; end;
 if (select gross_amount from finance_g33.conversions where id='aaaaaaaa-0000-4000-8000-000000000001')<>100 then raise exception 'original_conversion_mutated'; end if;
end $assert$;
rollback;

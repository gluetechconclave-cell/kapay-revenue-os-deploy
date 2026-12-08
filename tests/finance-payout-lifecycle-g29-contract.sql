-- G29 payout lifecycle and settlement controls; disposable PostgreSQL only.
begin;
create schema finance_g29;
create table finance_g29.payouts(
 id uuid primary key, workspace_id uuid not null, currency char(3) not null check(currency ~ '^[A-Z]{3}$'),
 status text not null check(status in ('draft','approved','processing','paid','failed','cancelled')),
 created_by uuid not null, approved_by uuid, executed_by uuid,
 settlement_reference text, settlement_amount numeric(20,4), settled_at timestamptz,
 failure_code text, cancelled_reason_code text, unique(workspace_id,id),
 unique(workspace_id,settlement_reference), check(settlement_amount is null or settlement_amount>=0)
);
create table finance_g29.allocations(
 id uuid primary key, workspace_id uuid not null, payout_id uuid not null, amount numeric(20,4) not null check(amount>0),
 currency char(3) not null, foreign key(workspace_id,payout_id) references finance_g29.payouts(workspace_id,id)
);
create table finance_g29.audit_events(
 id bigint generated always as identity primary key, workspace_id uuid not null, payout_id uuid not null,
 event_type text not null, status_before text not null, status_after text not null, actor_id uuid not null
);
create function finance_g29.guard_transition() returns trigger language plpgsql as $$
declare v_allocated numeric(20,4);
begin
 if new.id<>old.id or new.workspace_id<>old.workspace_id or new.created_by<>old.created_by or new.currency<>old.currency then
  raise exception 'payout_identity_immutable' using errcode='23514';
 end if;
 if old.approved_by is not null and new.approved_by is distinct from old.approved_by then raise exception 'approval_actor_immutable' using errcode='23514'; end if;
 if old.executed_by is not null and new.executed_by is distinct from old.executed_by then raise exception 'execution_actor_immutable' using errcode='23514'; end if;
 if new.status=old.status then
  if new.approved_by is distinct from old.approved_by or new.executed_by is distinct from old.executed_by
     or new.settlement_reference is distinct from old.settlement_reference
     or new.settlement_amount is distinct from old.settlement_amount
     or new.settled_at is distinct from old.settled_at
     or new.failure_code is distinct from old.failure_code
     or new.cancelled_reason_code is distinct from old.cancelled_reason_code then
   raise exception 'payout_fields_immutable_without_transition' using errcode='23514';
  end if;
  return new;
 end if;
 if not ((old.status='draft' and new.status in ('approved','cancelled')) or
         (old.status='approved' and new.status in ('processing','cancelled')) or
         (old.status='processing' and new.status in ('paid','failed'))) then
  raise exception 'invalid_payout_transition' using errcode='23514';
 end if;
 if new.status='approved' and (new.approved_by is null or new.approved_by=new.created_by) then
  raise exception 'maker_checker_approval_required' using errcode='23514';
 end if;
 if new.status='processing' and (new.executed_by is null or new.executed_by=new.created_by or new.executed_by=new.approved_by) then
  raise exception 'independent_executor_required' using errcode='23514';
 end if;
 if new.status='paid' then
  if new.settlement_reference is null or length(trim(new.settlement_reference))=0 or new.settled_at is null or new.settlement_amount is null then
   raise exception 'settlement_evidence_required' using errcode='23514';
  end if;
  select coalesce(sum(amount),0) into v_allocated from finance_g29.allocations where workspace_id=new.workspace_id and payout_id=new.id and currency=new.currency;
  if exists(select 1 from finance_g29.allocations where workspace_id=new.workspace_id and payout_id=new.id and currency<>new.currency) or new.settlement_amount<>v_allocated then
   raise exception 'settlement_reconciliation_mismatch' using errcode='23514';
  end if;
 end if;
 if new.status='failed' and (new.failure_code is null or length(trim(new.failure_code))=0) then raise exception 'failure_code_required' using errcode='23514'; end if;
 if new.status='cancelled' and (new.cancelled_reason_code is null or length(trim(new.cancelled_reason_code))=0) then raise exception 'cancellation_reason_required' using errcode='23514'; end if;
 return new;
end $$;
create trigger payout_transition_guard before update on finance_g29.payouts for each row execute function finance_g29.guard_transition();
create function finance_g29.audit_transition() returns trigger language plpgsql as $$
begin
 if new.status<>old.status then insert into finance_g29.audit_events(workspace_id,payout_id,event_type,status_before,status_after,actor_id)
 values(new.workspace_id,new.id,'payout.'||new.status,old.status,new.status,coalesce(new.executed_by,new.approved_by,new.created_by)); end if;
 return new;
end $$;
create trigger payout_audit after update on finance_g29.payouts for each row execute function finance_g29.audit_transition();
insert into finance_g29.payouts(id,workspace_id,currency,status,created_by) values
 ('aaaaaaaa-0000-4000-8000-000000000001','11111111-1111-4111-8111-111111111111','USD','draft','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'),
 ('bbbbbbbb-0000-4000-8000-000000000001','11111111-1111-4111-8111-111111111111','USD','draft','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa');
insert into finance_g29.allocations values
 ('cccccccc-0000-4000-8000-000000000001','11111111-1111-4111-8111-111111111111','aaaaaaaa-0000-4000-8000-000000000001',40,'USD'),
 ('dddddddd-0000-4000-8000-000000000001','11111111-1111-4111-8111-111111111111','aaaaaaaa-0000-4000-8000-000000000001',60,'USD');
do $$ begin
 begin update finance_g29.payouts set status='paid',settlement_reference='settle-skip',settlement_amount=100,settled_at=now() where id='aaaaaaaa-0000-4000-8000-000000000001'; raise exception 'skip_state_not_rejected'; exception when check_violation then null; end;
 begin update finance_g29.payouts set status='approved',approved_by='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa' where id='aaaaaaaa-0000-4000-8000-000000000001'; raise exception 'self_approval_not_rejected'; exception when check_violation then null; end;
end $$;
update finance_g29.payouts set status='approved',approved_by='bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb' where id='aaaaaaaa-0000-4000-8000-000000000001';
do $$ begin
 begin update finance_g29.payouts set status='processing',executed_by='bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb' where id='aaaaaaaa-0000-4000-8000-000000000001'; raise exception 'same_approver_executor_not_rejected'; exception when check_violation then null; end;
end $$;
update finance_g29.payouts set status='processing',executed_by='cccccccc-cccc-4ccc-8ccc-cccccccccccc' where id='aaaaaaaa-0000-4000-8000-000000000001';
do $$ begin
 begin update finance_g29.payouts set settlement_reference='premature' where id='aaaaaaaa-0000-4000-8000-000000000001'; raise exception 'same_state_financial_edit_not_rejected'; exception when check_violation then null; end;
 begin update finance_g29.payouts set status='paid',settlement_reference='settle-bad',settlement_amount=99,settled_at=now() where id='aaaaaaaa-0000-4000-8000-000000000001'; raise exception 'settlement_mismatch_not_rejected'; exception when check_violation then null; end;
 begin update finance_g29.payouts set status='paid',settlement_reference='settle-missing',settlement_amount=100 where id='aaaaaaaa-0000-4000-8000-000000000001'; raise exception 'missing_settled_at_not_rejected'; exception when check_violation then null; end;
end $$;
alter table finance_g29.audit_events add constraint fail_paid_audit check(event_type<>'payout.paid') not valid;
do $$ begin
 begin update finance_g29.payouts set status='paid',settlement_reference='settle-100',settlement_amount=100,settled_at=now() where id='aaaaaaaa-0000-4000-8000-000000000001'; raise exception 'audit_failure_not_rolled_back'; exception when check_violation then null; end;
 if (select status from finance_g29.payouts where id='aaaaaaaa-0000-4000-8000-000000000001')<>'processing' then raise exception 'audit_failure_did_not_rollback_payout'; end if;
end $$;
alter table finance_g29.audit_events drop constraint fail_paid_audit;
update finance_g29.payouts set status='paid',settlement_reference='settle-100',settlement_amount=100,settled_at=now() where id='aaaaaaaa-0000-4000-8000-000000000001';
do $assert$ begin
 if (select status from finance_g29.payouts where id='aaaaaaaa-0000-4000-8000-000000000001')<>'paid' then raise exception 'valid_settlement_not_paid'; end if;
 if (select count(*) from finance_g29.audit_events where payout_id='aaaaaaaa-0000-4000-8000-000000000001' and event_type='payout.paid')<>1 then raise exception 'paid_audit_event_missing'; end if;
end $assert$;
update finance_g29.payouts set status='approved',approved_by='bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb' where id='bbbbbbbb-0000-4000-8000-000000000001';
update finance_g29.payouts set status='processing',executed_by='cccccccc-cccc-4ccc-8ccc-cccccccccccc' where id='bbbbbbbb-0000-4000-8000-000000000001';
do $assert$ begin
 begin update finance_g29.payouts set status='paid',settlement_reference='settle-100',settlement_amount=0,settled_at=now() where id='bbbbbbbb-0000-4000-8000-000000000001'; raise exception 'duplicate_settlement_reference_not_rejected'; exception when unique_violation then null; end;
end $assert$;
rollback;
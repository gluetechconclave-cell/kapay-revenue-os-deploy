-- G35 three-way payout reconciliation contract; disposable PostgreSQL only.
begin;
create schema finance_g35;
create table finance_g35.payouts(
 id uuid primary key,workspace_id uuid not null,provider_key text not null,account_key text not null,
 execution_ref text not null,settlement_ref text not null,amount numeric(20,4) not null,currency char(3) not null,
 status text not null check(status in ('processing','paid','failed')),
 unique(workspace_id,id),unique(provider_key,account_key,execution_ref)
);
create table finance_g35.callbacks(
 id uuid primary key,provider_key text not null,account_key text not null,execution_ref text not null,
 settlement_ref text not null,amount numeric(20,4) not null,currency char(3) not null,
 outcome text not null check(outcome in ('paid','failed')),
 unique(provider_key,account_key,execution_ref)
);
create table finance_g35.statement_lines(
 id uuid primary key,provider_key text not null,account_key text not null,line_id text not null,
 digest char(64) not null,execution_ref text not null,settlement_ref text not null,
 amount numeric(20,4) not null,currency char(3) not null,created_at timestamptz not null default now(),
 unique(provider_key,account_key,line_id)
);
create table finance_g35.statement_conflicts(
 id bigint generated always as identity primary key,provider_key text,account_key text,line_id text,
 original_digest char(64),new_digest char(64),reason text not null
);
create table finance_g35.reconciliation_runs(
 id uuid primary key,created_at timestamptz not null default now(),created_by uuid not null
);
create table finance_g35.reconciliation_items(
 id bigint generated always as identity primary key,run_id uuid not null,line_id uuid not null,
 workspace_id uuid,payout_id uuid,status text not null check(status in ('matched','discrepancy')),
 discrepancy_code text,created_at timestamptz not null default now(),
 foreign key(run_id) references finance_g35.reconciliation_runs(id),
 foreign key(line_id) references finance_g35.statement_lines(id),
 foreign key(workspace_id,payout_id) references finance_g35.payouts(workspace_id,id),
 check((status='matched' and discrepancy_code is null and workspace_id is not null and payout_id is not null)
    or (status='discrepancy' and discrepancy_code is not null))
);
create function finance_g35.reject_mutation() returns trigger language plpgsql as $trigger$
begin raise exception 'reconciliation_source_append_only' using errcode='23514'; end
$trigger$;
create trigger statement_immutable before update or delete on finance_g35.statement_lines for each row execute function finance_g35.reject_mutation();
create trigger callback_immutable before update or delete on finance_g35.callbacks for each row execute function finance_g35.reject_mutation();
create trigger payout_immutable_for_recon before update or delete on finance_g35.reconciliation_items for each row execute function finance_g35.reject_mutation();
create trigger conflict_immutable before update or delete on finance_g35.statement_conflicts for each row execute function finance_g35.reject_mutation();

create function finance_g35.import_statement_line(
 p_id uuid,p_provider text,p_account text,p_line text,p_digest char(64),
 p_execution text,p_settlement text,p_amount numeric,p_currency char(3)
) returns text language plpgsql as $$
declare v_line finance_g35.statement_lines%rowtype;
begin
 insert into finance_g35.statement_lines(id,provider_key,account_key,line_id,digest,execution_ref,settlement_ref,amount,currency)
 values(p_id,p_provider,p_account,p_line,p_digest,p_execution,p_settlement,p_amount,p_currency)
 on conflict(provider_key,account_key,line_id) do nothing;
 if found then return 'imported'; end if;
 select * into v_line from finance_g35.statement_lines
 where provider_key=p_provider and account_key=p_account and line_id=p_line for update;
 if v_line.digest=p_digest and v_line.execution_ref=p_execution
  and v_line.settlement_ref=p_settlement and v_line.amount=p_amount and v_line.currency=p_currency then
  return 'duplicate';
 end if;
 insert into finance_g35.statement_conflicts(provider_key,account_key,line_id,original_digest,new_digest,reason)
 values(p_provider,p_account,p_line,v_line.digest,p_digest,'statement_line_identity_conflict');
 return 'conflict';
end $$;

create function finance_g35.reconcile_line(p_run uuid,p_line uuid)
returns text language plpgsql as $$
declare l finance_g35.statement_lines%rowtype; p finance_g35.payouts%rowtype; c finance_g35.callbacks%rowtype;
 v_code text; v_status text;
begin
 select * into l from finance_g35.statement_lines where id=p_line;
 if not found then return 'line_not_found'; end if;
 select * into p from finance_g35.payouts
 where provider_key=l.provider_key and account_key=l.account_key and execution_ref=l.execution_ref;
 if not found then v_code:='unknown_payout';
 else
  select * into c from finance_g35.callbacks
  where provider_key=l.provider_key and account_key=l.account_key and execution_ref=l.execution_ref;
  if not found then v_code:='missing_callback';
  elsif p.status<>'paid' or c.outcome<>'paid' then v_code:='payout_not_paid';
  elsif p.settlement_ref<>l.settlement_ref or c.settlement_ref<>l.settlement_ref then v_code:='settlement_reference_mismatch';
  elsif p.currency<>l.currency or c.currency<>l.currency then v_code:='currency_mismatch';
  elsif p.amount<>l.amount or c.amount<>l.amount then v_code:='amount_mismatch';
  else v_code:=null;
  end if;
 end if;
 if v_code is null then
  insert into finance_g35.reconciliation_items(run_id,line_id,workspace_id,payout_id,status)
  values(p_run,l.id,p.workspace_id,p.id,'matched');
  return 'matched';
 end if;
 insert into finance_g35.reconciliation_items(run_id,line_id,workspace_id,payout_id,status,discrepancy_code)
 values(p_run,l.id,case when p.id is null then null else p.workspace_id end,
  case when p.id is null then null else p.id end,'discrepancy',v_code);
 return v_code;
end $$;

insert into finance_g35.payouts values
 ('aaaaaaaa-0000-4000-8000-000000000001','11111111-1111-4111-8111-111111111111','mock','acct-a','exec-1','settle-1',100,'USD','paid'),
 ('bbbbbbbb-0000-4000-8000-000000000001','22222222-2222-4222-8222-222222222222','mock','acct-b','exec-2','settle-2',50,'EUR','paid'),
 ('cccccccc-0000-4000-8000-000000000001','11111111-1111-4111-8111-111111111111','mock','acct-a','exec-3','settle-3',25,'USD','processing');
insert into finance_g35.callbacks values
 ('10000000-0000-4000-8000-000000000001','mock','acct-a','exec-1','settle-1',100,'USD','paid'),
 ('10000000-0000-4000-8000-000000000002','mock','acct-b','exec-2','settle-2',50,'EUR','paid'),
 ('10000000-0000-4000-8000-000000000003','mock','acct-a','exec-3','settle-3',25,'USD','paid');
insert into finance_g35.reconciliation_runs(id,created_by) values
 ('20000000-0000-4000-8000-000000000001','99999999-9999-4999-8999-999999999999'),
 ('20000000-0000-4000-8000-000000000002','99999999-9999-4999-8999-999999999999');
do $assert$ declare v_id uuid;
begin
 if finance_g35.import_statement_line('30000000-0000-4000-8000-000000000001','mock','acct-a','line-1',repeat('a',64),'exec-1','settle-1',100,'USD')<>'imported' then raise exception 'statement_import_failed'; end if;
 if finance_g35.import_statement_line('30000000-0000-4000-8000-000000000002','mock','acct-a','line-1',repeat('a',64),'exec-1','settle-1',100,'USD')<>'duplicate' then raise exception 'statement_duplicate_failed'; end if;
 if finance_g35.import_statement_line('30000000-0000-4000-8000-000000000003','mock','acct-a','line-1',repeat('b',64),'exec-1','settle-1',100,'USD')<>'conflict' then raise exception 'statement_conflict_failed'; end if;
 if finance_g35.reconcile_line('20000000-0000-4000-8000-000000000001','30000000-0000-4000-8000-000000000001')<>'matched' then raise exception 'three_way_match_failed'; end if;
 if (select workspace_id from finance_g35.reconciliation_items where line_id='30000000-0000-4000-8000-000000000001')<>'11111111-1111-4111-8111-111111111111' then raise exception 'workspace_not_derived_from_payout'; end if;
 if finance_g35.import_statement_line('30000000-0000-4000-8000-000000000004','mock','acct-b','line-2',repeat('c',64),'exec-2','settle-2',49,'EUR')<>'imported' then raise exception 'mismatch_line_import_failed'; end if;
 if finance_g35.reconcile_line('20000000-0000-4000-8000-000000000001','30000000-0000-4000-8000-000000000004')<>'amount_mismatch' then raise exception 'amount_mismatch_not_flagged'; end if;
 if finance_g35.import_statement_line('30000000-0000-4000-8000-000000000005','mock','acct-a','line-3',repeat('d',64),'exec-3','settle-3',25,'USD')<>'imported' then raise exception 'pending_payout_line_import_failed'; end if;
 if finance_g35.reconcile_line('20000000-0000-4000-8000-000000000001','30000000-0000-4000-8000-000000000005')<>'payout_not_paid' then raise exception 'nonpaid_payout_not_flagged'; end if;
 if finance_g35.import_statement_line('30000000-0000-4000-8000-000000000006','mock','acct-z','line-unknown',repeat('e',64),'unknown-exec','settle-x',5,'USD')<>'imported' then raise exception 'unknown_line_import_failed'; end if;
 if finance_g35.reconcile_line('20000000-0000-4000-8000-000000000001','30000000-0000-4000-8000-000000000006')<>'unknown_payout' then raise exception 'unknown_payout_not_flagged'; end if;
 begin update finance_g35.statement_lines set amount=0 where line_id='line-1'; raise exception 'statement_mutation_allowed'; exception when check_violation then null; end;
 if (select status from finance_g35.payouts where id='aaaaaaaa-0000-4000-8000-000000000001')<>'paid' then raise exception 'reconciliation_mutated_payout'; end if;
 -- Re-running a reconciliation creates a separate run item; source lines and payout remain unchanged.
 if finance_g35.reconcile_line('20000000-0000-4000-8000-000000000002','30000000-0000-4000-8000-000000000001')<>'matched' then raise exception 'second_reconciliation_run_failed'; end if;
 if (select count(*) from finance_g35.reconciliation_items where line_id='30000000-0000-4000-8000-000000000001')<>2 then raise exception 'reconciliation_run_history_missing'; end if;
end $assert$;
rollback;

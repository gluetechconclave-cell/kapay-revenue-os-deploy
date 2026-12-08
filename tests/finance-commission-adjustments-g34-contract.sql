-- G34 deterministic commission impact and append-only delta ledger contract.
begin;
create schema finance_g34;
create table finance_g34.snapshots(
 id uuid primary key,workspace_id uuid not null,conversion_id uuid not null,
 terms_version_id uuid not null,original_commission numeric(20,4) not null check(original_commission>=0),
 original_sale numeric(20,4) not null check(original_sale>0),currency char(3) not null,
 precision smallint not null check(precision between 0 and 4),
 adjustment_policy text not null check(adjustment_policy in ('pro_rata','full_on_any_adjustment','full_on_full_reversal','manual_review')),
 unique(workspace_id,conversion_id),unique(workspace_id,id)
);
create table finance_g34.gross_adjustments(
 id bigint generated always as identity primary key,workspace_id uuid not null,conversion_id uuid not null,
 signed_gross_amount numeric(20,4) not null,currency char(3) not null,
 foreign key(workspace_id,conversion_id) references finance_g34.snapshots(workspace_id,conversion_id)
);
create table finance_g34.commission_ledger(
 id bigint generated always as identity primary key,workspace_id uuid not null,conversion_id uuid not null,
 snapshot_id uuid not null,calculation_key text not null,entry_type text not null check(entry_type in ('recovery','recovery_reversal')),
 signed_amount numeric(20,4) not null check(signed_amount<>0),currency char(3) not null,
 reviewer_id uuid not null,reason text not null,created_at timestamptz not null default now(),
 unique(workspace_id,calculation_key),
 foreign key(workspace_id,conversion_id) references finance_g34.snapshots(workspace_id,conversion_id),
 foreign key(workspace_id,snapshot_id) references finance_g34.snapshots(workspace_id,id)
);
create function finance_g34.reject_mutation() returns trigger language plpgsql as $trigger$
begin raise exception 'commission_ledger_append_only' using errcode='23514'; end
$trigger$;
create trigger commission_ledger_immutable before update or delete on finance_g34.commission_ledger for each row execute function finance_g34.reject_mutation();
create function finance_g34.target_recovery(
 p_commission numeric,p_sale numeric,p_adjusted numeric,p_policy text,p_precision smallint
) returns numeric language plpgsql immutable as $$
declare v_target numeric(20,4);
begin
 if p_commission is null or p_commission<0 or p_sale is null or p_sale<=0
  or p_adjusted is null or p_adjusted<0 or p_adjusted>p_sale
  or p_precision not between 0 and 4 then raise exception 'commission_adjustment_input_invalid'; end if;
 if p_policy='pro_rata' then
  v_target:=round(p_commission*least(1,p_adjusted/p_sale),p_precision);
 elsif p_policy='full_on_any_adjustment' then
  v_target:=case when p_adjusted>0 then p_commission else 0 end;
 elsif p_policy='full_on_full_reversal' then
  v_target:=case when p_adjusted>=p_sale then p_commission else 0 end;
 elsif p_policy='manual_review' then
  return null;
 else raise exception 'commission_adjustment_policy_unsupported';
 end if;
 return least(p_commission,greatest(0,v_target));
end $$;
create function finance_g34.post_target_delta(
 p_workspace uuid,p_conversion uuid,p_calc_key text,p_reviewer uuid,p_reason text
) returns text language plpgsql as $$
declare s finance_g34.snapshots%rowtype; v_gross numeric(20,4); v_current numeric(20,4);
 v_target numeric(20,4); v_delta numeric(20,4);
begin
 select * into s from finance_g34.snapshots where workspace_id=p_workspace and conversion_id=p_conversion for update;
 if not found then return 'snapshot_not_found'; end if;
 if p_reviewer is null or p_reason is null or length(trim(p_reason))=0 then return 'review_metadata_required'; end if;
 if p_calc_key is null or length(trim(p_calc_key))=0 then return 'calculation_key_required'; end if;
 if exists(select 1 from finance_g34.commission_ledger where workspace_id=p_workspace and calculation_key=p_calc_key) then return 'duplicate'; end if;
 select coalesce(sum(signed_gross_amount),0) into v_gross from finance_g34.gross_adjustments
 where workspace_id=p_workspace and conversion_id=p_conversion;
 if v_gross<0 or v_gross>s.original_sale then return 'gross_adjustment_out_of_bounds'; end if;
 if exists(select 1 from finance_g34.gross_adjustments where workspace_id=p_workspace and conversion_id=p_conversion and currency<>s.currency) then return 'currency_mismatch'; end if;
 v_target:=finance_g34.target_recovery(s.original_commission,s.original_sale,v_gross,s.adjustment_policy,s.precision);
 if v_target is null then return 'manual_review_required'; end if;
 select coalesce(sum(signed_amount),0) into v_current from finance_g34.commission_ledger
 where workspace_id=p_workspace and conversion_id=p_conversion;
 v_delta:=round(v_target-v_current,s.precision);
 if v_delta=0 then return 'no_change'; end if;
 if v_current+v_delta<0 or v_current+v_delta>s.original_commission then return 'recovery_bounds_violation'; end if;
 insert into finance_g34.commission_ledger(workspace_id,conversion_id,snapshot_id,calculation_key,entry_type,signed_amount,currency,reviewer_id,reason)
 values(p_workspace,p_conversion,s.id,p_calc_key,case when v_delta>0 then 'recovery' else 'recovery_reversal' end,v_delta,s.currency,p_reviewer,p_reason);
 return case when v_delta>0 then 'recovery_posted' else 'recovery_reversal_posted' end;
end $$;
insert into finance_g34.snapshots values
 ('aaaaaaaa-0000-4000-8000-000000000001','11111111-1111-4111-8111-111111111111','aaaaaaaa-1000-4000-8000-000000000001','bbbbbbbb-0000-4000-8000-000000000001',10,100,'USD',2,'pro_rata'),
 ('aaaaaaaa-0000-4000-8000-000000000002','11111111-1111-4111-8111-111111111111','aaaaaaaa-1000-4000-8000-000000000002','bbbbbbbb-0000-4000-8000-000000000002',5,100,'USD',2,'full_on_any_adjustment'),
 ('aaaaaaaa-0000-4000-8000-000000000003','11111111-1111-4111-8111-111111111111','aaaaaaaa-1000-4000-8000-000000000003','bbbbbbbb-0000-4000-8000-000000000003',8,100,'USD',2,'full_on_full_reversal'),
 ('aaaaaaaa-0000-4000-8000-000000000004','11111111-1111-4111-8111-111111111111','aaaaaaaa-1000-4000-8000-000000000004','bbbbbbbb-0000-4000-8000-000000000004',4,100,'USD',2,'manual_review');
insert into finance_g34.gross_adjustments(workspace_id,conversion_id,signed_gross_amount,currency) values
 ('11111111-1111-4111-8111-111111111111','aaaaaaaa-1000-4000-8000-000000000001',40,'USD'),
 ('11111111-1111-4111-8111-111111111111','aaaaaaaa-1000-4000-8000-000000000002',10,'USD'),
 ('11111111-1111-4111-8111-111111111111','aaaaaaaa-1000-4000-8000-000000000003',50,'USD'),
 ('11111111-1111-4111-8111-111111111111','aaaaaaaa-1000-4000-8000-000000000004',20,'USD');
do $assert$ begin
 if finance_g34.post_target_delta('11111111-1111-4111-8111-111111111111','aaaaaaaa-1000-4000-8000-000000000001','calc-1','cccccccc-0000-4000-8000-000000000001','approved pro-rata recovery')<>'recovery_posted' then raise exception 'pro_rata_post_failed'; end if;
 if (select signed_amount from finance_g34.commission_ledger where calculation_key='calc-1')<>4 then raise exception 'pro_rata_amount_wrong'; end if;
 if finance_g34.post_target_delta('11111111-1111-4111-8111-111111111111','aaaaaaaa-1000-4000-8000-000000000001','calc-1','cccccccc-0000-4000-8000-000000000001','duplicate')<>'duplicate' then raise exception 'idempotency_failed'; end if;
 if finance_g34.post_target_delta('11111111-1111-4111-8111-111111111111','aaaaaaaa-1000-4000-8000-000000000001','calc-noop','cccccccc-0000-4000-8000-000000000001','no change')<>'no_change' then raise exception 'no_change_failed'; end if;
 insert into finance_g34.gross_adjustments(workspace_id,conversion_id,signed_gross_amount,currency)
 values('11111111-1111-4111-8111-111111111111','aaaaaaaa-1000-4000-8000-000000000001',-15,'USD');
 if finance_g34.post_target_delta('11111111-1111-4111-8111-111111111111','aaaaaaaa-1000-4000-8000-000000000001','calc-2','cccccccc-0000-4000-8000-000000000001','reversal credit')<>'recovery_reversal_posted' then raise exception 'pro_rata_reversal_failed'; end if;
 if (select sum(signed_amount) from finance_g34.commission_ledger where conversion_id='aaaaaaaa-1000-4000-8000-000000000001')<>2.5 then raise exception 'net_recovery_after_reversal_wrong'; end if;
 if finance_g34.post_target_delta('11111111-1111-4111-8111-111111111111','aaaaaaaa-1000-4000-8000-000000000002','calc-full','cccccccc-0000-4000-8000-000000000001','full recovery')<>'recovery_posted' then raise exception 'full_on_any_failed'; end if;
 if (select sum(signed_amount) from finance_g34.commission_ledger where conversion_id='aaaaaaaa-1000-4000-8000-000000000002')<>5 then raise exception 'full_on_any_amount_wrong'; end if;
 if finance_g34.post_target_delta('11111111-1111-4111-8111-111111111111','aaaaaaaa-1000-4000-8000-000000000003','calc-threshold','cccccccc-0000-4000-8000-000000000001','threshold not met')<>'no_change' then raise exception 'full_on_full_triggered_early'; end if;
 insert into finance_g34.gross_adjustments(workspace_id,conversion_id,signed_gross_amount,currency)
 values('11111111-1111-4111-8111-111111111111','aaaaaaaa-1000-4000-8000-000000000003',50,'USD');
 if finance_g34.post_target_delta('11111111-1111-4111-8111-000000000000','aaaaaaaa-1000-4000-8000-000000000003','calc-wrong-workspace','cccccccc-0000-4000-8000-000000000001','wrong workspace')<>'snapshot_not_found' then raise exception 'workspace_scope_failed'; end if;
 if finance_g34.post_target_delta('11111111-1111-4111-8111-111111111111','aaaaaaaa-1000-4000-8000-000000000003','calc-threshold-2','cccccccc-0000-4000-8000-000000000001','threshold reached')<>'recovery_posted' then raise exception 'full_on_full_not_triggered'; end if;
 if finance_g34.post_target_delta('11111111-1111-4111-8111-111111111111','aaaaaaaa-1000-4000-8000-000000000004','calc-manual','cccccccc-0000-4000-8000-000000000001','manual review required')<>'manual_review_required' then raise exception 'manual_policy_auto_posted'; end if;
 if exists(select 1 from finance_g34.commission_ledger where conversion_id='aaaaaaaa-1000-4000-8000-000000000004') then raise exception 'manual_policy_created_ledger_entry'; end if;
 begin update finance_g34.commission_ledger set signed_amount=999 where calculation_key='calc-1'; raise exception 'ledger_mutation_allowed'; exception when check_violation then null; end;
 if (select sum(signed_amount) from finance_g34.commission_ledger where conversion_id='aaaaaaaa-1000-4000-8000-000000000001')<0
  or (select sum(signed_amount) from finance_g34.commission_ledger where conversion_id='aaaaaaaa-1000-4000-8000-000000000001')>10 then raise exception 'recovery_bound_breached'; end if;
end $assert$;
rollback;
),
 precision smallint not null check(precision between 0 and 4),
 adjustment_policy text not null check(adjustment_policy in ('pro_rata','full_on_any_adjustment','full_on_full_reversal','manual_review')),
 unique(workspace_id,conversion_id),unique(workspace_id,id)
);
create table finance_g34.gross_adjustments(
 id bigint generated always as identity primary key,workspace_id uuid not null,conversion_id uuid not null,
 signed_gross_amount numeric(20,4) not null,currency char(3) not null,
 foreign key(workspace_id,conversion_id) references finance_g34.snapshots(workspace_id,conversion_id)
);
create table finance_g34.commission_ledger(
 id bigint generated always as identity primary key,workspace_id uuid not null,conversion_id uuid not null,
 snapshot_id uuid not null,calculation_key text not null,entry_type text not null check(entry_type in ('recovery','recovery_reversal')),
 signed_amount numeric(20,4) not null check(signed_amount<>0),currency char(3) not null,
 reviewer_id uuid not null,reason text not null,created_at timestamptz not null default now(),
 unique(workspace_id,calculation_key),
 foreign key(workspace_id,conversion_id) references finance_g34.snapshots(workspace_id,conversion_id),
 foreign key(workspace_id,snapshot_id) references finance_g34.snapshots(workspace_id,id)
);
create function finance_g34.reject_mutation() returns trigger language plpgsql as $trigger$
begin raise exception 'commission_ledger_append_only' using errcode='23514'; end
$trigger$;
create trigger commission_ledger_immutable before update or delete on finance_g34.commission_ledger for each row execute function finance_g34.reject_mutation();
create function finance_g34.target_recovery(
 p_commission numeric,p_sale numeric,p_adjusted numeric,p_policy text,p_precision smallint
) returns numeric language plpgsql immutable as $$
declare v_target numeric(20,4);
begin
 if p_commission is null or p_commission<0 or p_sale is null or p_sale<=0
  or p_adjusted is null or p_adjusted<0 or p_adjusted>p_sale
  or p_precision not between 0 and 4 then raise exception 'commission_adjustment_input_invalid'; end if;
 if p_policy='pro_rata' then
  v_target:=round(p_commission*least(1,p_adjusted/p_sale),p_precision);
 elsif p_policy='full_on_any_adjustment' then
  v_target:=case when p_adjusted>0 then p_commission else 0 end;
 elsif p_policy='full_on_full_reversal' then
  v_target:=case when p_adjusted>=p_sale then p_commission else 0 end;
 elsif p_policy='manual_review' then
  return null;
 else raise exception 'commission_adjustment_policy_unsupported';
 end if;
 return least(p_commission,greatest(0,v_target));
end $$;
create function finance_g34.post_target_delta(
 p_workspace uuid,p_conversion uuid,p_calc_key text,p_reviewer uuid,p_reason text
) returns text language plpgsql as $$
declare s finance_g34.snapshots%rowtype; v_gross numeric(20,4); v_current numeric(20,4);
 v_target numeric(20,4); v_delta numeric(20,4);
begin
 select * into s from finance_g34.snapshots where workspace_id=p_workspace and conversion_id=p_conversion for update;
 if not found then return 'snapshot_not_found'; end if;
 if p_reviewer is null or p_reason is null or length(trim(p_reason))=0 then return 'review_metadata_required'; end if;
 if exists(select 1 from finance_g34.commission_ledger where workspace_id=p_workspace and calculation_key=p_calc_key) then return 'duplicate'; end if;
 select coalesce(sum(signed_gross_amount),0) into v_gross from finance_g34.gross_adjustments
 where workspace_id=p_workspace and conversion_id=p_conversion;
 if v_gross<0 or v_gross>s.original_sale then return 'gross_adjustment_out_of_bounds'; end if;
 if exists(select 1 from finance_g34.gross_adjustments where workspace_id=p_workspace and conversion_id=p_conversion and currency<>s.currency) then return 'currency_mismatch'; end if;
 v_target:=finance_g34.target_recovery(s.original_commission,s.original_sale,v_gross,s.adjustment_policy,s.precision);
 if v_target is null then return 'manual_review_required'; end if;
 select coalesce(sum(signed_amount),0) into v_current from finance_g34.commission_ledger
 where workspace_id=p_workspace and conversion_id=p_conversion;
 v_delta:=round(v_target-v_current,s.precision);
 if v_delta=0 then return 'no_change'; end if;
 if v_current+v_delta<0 or v_current+v_delta>s.original_commission then return 'recovery_bounds_violation'; end if;
 insert into finance_g34.commission_ledger(workspace_id,conversion_id,snapshot_id,calculation_key,entry_type,signed_amount,currency,reviewer_id,reason)
 values(p_workspace,p_conversion,s.id,p_calc_key,case when v_delta>0 then 'recovery' else 'recovery_reversal' end,v_delta,s.currency,p_reviewer,p_reason);
 return case when v_delta>0 then 'recovery_posted' else 'recovery_reversal_posted' end;
end $$;
insert into finance_g34.snapshots values
 ('aaaaaaaa-0000-4000-8000-000000000001','11111111-1111-4111-8111-111111111111','aaaaaaaa-1000-4000-8000-000000000001','bbbbbbbb-0000-4000-8000-000000000001',10,100,'USD',2,'pro_rata'),
 ('aaaaaaaa-0000-4000-8000-000000000002','11111111-1111-4111-8111-111111111111','aaaaaaaa-1000-4000-8000-000000000002','bbbbbbbb-0000-4000-8000-000000000002',5,100,'USD',2,'full_on_any_adjustment'),
 ('aaaaaaaa-0000-4000-8000-000000000003','11111111-1111-4111-8111-111111111111','aaaaaaaa-1000-4000-8000-000000000003','bbbbbbbb-0000-4000-8000-000000000003',8,100,'USD',2,'full_on_full_reversal'),
 ('aaaaaaaa-0000-4000-8000-000000000004','11111111-1111-4111-8111-111111111111','aaaaaaaa-1000-4000-8000-000000000004','bbbbbbbb-0000-4000-8000-000000000004',4,100,'USD',2,'manual_review');
insert into finance_g34.gross_adjustments(workspace_id,conversion_id,signed_gross_amount,currency) values
 ('11111111-1111-4111-8111-111111111111','aaaaaaaa-1000-4000-8000-000000000001',40,'USD'),
 ('11111111-1111-4111-8111-111111111111','aaaaaaaa-1000-4000-8000-000000000002',10,'USD'),
 ('11111111-1111-4111-8111-111111111111','aaaaaaaa-1000-4000-8000-000000000003',50,'USD'),
 ('11111111-1111-4111-8111-111111111111','aaaaaaaa-1000-4000-8000-000000000004',20,'USD');
do $assert$ begin
 if finance_g34.post_target_delta('11111111-1111-4111-8111-111111111111','aaaaaaaa-1000-4000-8000-000000000001','calc-1','cccccccc-0000-4000-8000-000000000001','approved pro-rata recovery')<>'recovery_posted' then raise exception 'pro_rata_post_failed'; end if;
 if (select signed_amount from finance_g34.commission_ledger where calculation_key='calc-1')<>4 then raise exception 'pro_rata_amount_wrong'; end if;
 if finance_g34.post_target_delta('11111111-1111-4111-8111-111111111111','aaaaaaaa-1000-4000-8000-000000000001','calc-1','cccccccc-0000-4000-8000-000000000001','duplicate')<>'duplicate' then raise exception 'idempotency_failed'; end if;
 if finance_g34.post_target_delta('11111111-1111-4111-8111-111111111111','aaaaaaaa-1000-4000-8000-000000000001','calc-noop','cccccccc-0000-4000-8000-000000000001','no change')<>'no_change' then raise exception 'no_change_failed'; end if;
 insert into finance_g34.gross_adjustments(workspace_id,conversion_id,signed_gross_amount,currency)
 values('11111111-1111-4111-8111-111111111111','aaaaaaaa-1000-4000-8000-000000000001',-15,'USD');
 if finance_g34.post_target_delta('11111111-1111-4111-8111-111111111111','aaaaaaaa-1000-4000-8000-000000000001','calc-2','cccccccc-0000-4000-8000-000000000001','reversal credit')<>'recovery_reversal_posted' then raise exception 'pro_rata_reversal_failed'; end if;
 if (select sum(signed_amount) from finance_g34.commission_ledger where conversion_id='aaaaaaaa-1000-4000-8000-000000000001')<>2.5 then raise exception 'net_recovery_after_reversal_wrong'; end if;
 if finance_g34.post_target_delta('11111111-1111-4111-8111-111111111111','aaaaaaaa-1000-4000-8000-000000000002','calc-full','cccccccc-0000-4000-8000-000000000001','full recovery')<>'recovery_posted' then raise exception 'full_on_any_failed'; end if;
 if (select sum(signed_amount) from finance_g34.commission_ledger where conversion_id='aaaaaaaa-1000-4000-8000-000000000002')<>5 then raise exception 'full_on_any_amount_wrong'; end if;
 if finance_g34.post_target_delta('11111111-1111-4111-8111-111111111111','aaaaaaaa-1000-4000-8000-000000000003','calc-threshold','cccccccc-0000-4000-8000-000000000001','threshold not met')<>'no_change' then raise exception 'full_on_full_triggered_early'; end if;
 insert into finance_g34.gross_adjustments(workspace_id,conversion_id,signed_gross_amount,currency)
 values('11111111-1111-4111-8111-111111111111','aaaaaaaa-1000-4000-8000-000000000003',50,'USD');
 if finance_g34.post_target_delta('11111111-1111-4111-8111-000000000000','aaaaaaaa-1000-4000-8000-000000000003','calc-wrong-workspace','cccccccc-0000-4000-8000-000000000001','wrong workspace')<>'snapshot_not_found' then raise exception 'workspace_scope_failed'; end if;
 if finance_g34.post_target_delta('11111111-1111-4111-8111-111111111111','aaaaaaaa-1000-4000-8000-000000000003','calc-threshold-2','cccccccc-0000-4000-8000-000000000001','threshold reached')<>'recovery_posted' then raise exception 'full_on_full_not_triggered'; end if;
 if finance_g34.post_target_delta('11111111-1111-4111-8111-111111111111','aaaaaaaa-1000-4000-8000-000000000004','calc-manual','cccccccc-0000-4000-8000-000000000001','manual review required')<>'manual_review_required' then raise exception 'manual_policy_auto_posted'; end if;
 if exists(select 1 from finance_g34.commission_ledger where conversion_id='aaaaaaaa-1000-4000-8000-000000000004') then raise exception 'manual_policy_created_ledger_entry'; end if;
 begin update finance_g34.commission_ledger set signed_amount=999 where calculation_key='calc-1'; raise exception 'ledger_mutation_allowed'; exception when check_violation then null; end;
 if (select sum(signed_amount) from finance_g34.commission_ledger where conversion_id='aaaaaaaa-1000-4000-8000-000000000001')<0
  or (select sum(signed_amount) from finance_g34.commission_ledger where conversion_id='aaaaaaaa-1000-4000-8000-000000000001')>10 then raise exception 'recovery_bound_breached'; end if;
end $assert$;
rollback;
),
 precision smallint not null check(precision between 0 and 4),
 adjustment_policy text not null check(adjustment_policy in ('pro_rata','full_on_any_adjustment','full_on_full_reversal','manual_review')),
 unique(workspace_id,conversion_id),unique(workspace_id,id)
);
create table finance_g34.gross_adjustments(
 id bigint generated always as identity primary key,workspace_id uuid not null,conversion_id uuid not null,
 signed_gross_amount numeric(20,4) not null,currency char(3) not null,
 foreign key(workspace_id,conversion_id) references finance_g34.snapshots(workspace_id,conversion_id)
);
create table finance_g34.commission_ledger(
 id bigint generated always as identity primary key,workspace_id uuid not null,conversion_id uuid not null,
 snapshot_id uuid not null,calculation_key text not null,entry_type text not null check(entry_type in ('recovery','recovery_reversal')),
 signed_amount numeric(20,4) not null check(signed_amount<>0),currency char(3) not null,
 reviewer_id uuid not null,reason text not null,created_at timestamptz not null default now(),
 unique(workspace_id,calculation_key),
 foreign key(workspace_id,conversion_id) references finance_g34.snapshots(workspace_id,conversion_id),
 foreign key(workspace_id,snapshot_id) references finance_g34.snapshots(workspace_id,id)
);
create function finance_g34.reject_mutation() returns trigger language plpgsql as $trigger$
begin raise exception 'commission_ledger_append_only' using errcode='23514'; end
$trigger$;
create trigger commission_ledger_immutable before update or delete on finance_g34.commission_ledger for each row execute function finance_g34.reject_mutation();
create function finance_g34.target_recovery(
 p_commission numeric,p_sale numeric,p_adjusted numeric,p_policy text,p_precision smallint
) returns numeric language plpgsql immutable as $$
declare v_target numeric(20,4);
begin
 if p_commission is null or p_commission<0 or p_sale is null or p_sale<=0
  or p_adjusted is null or p_adjusted<0 or p_adjusted>p_sale
  or p_precision not between 0 and 4 then raise exception 'commission_adjustment_input_invalid'; end if;
 if p_policy='pro_rata' then
  v_target:=round(p_commission*least(1,p_adjusted/p_sale),p_precision);
 elsif p_policy='full_on_any_adjustment' then
  v_target:=case when p_adjusted>0 then p_commission else 0 end;
 elsif p_policy='full_on_full_reversal' then
  v_target:=case when p_adjusted>=p_sale then p_commission else 0 end;
 elsif p_policy='manual_review' then
  return null;
 else raise exception 'commission_adjustment_policy_unsupported';
 end if;
 return least(p_commission,greatest(0,v_target));
end $$;
create function finance_g34.post_target_delta(
 p_workspace uuid,p_conversion uuid,p_calc_key text,p_reviewer uuid,p_reason text
) returns text language plpgsql as $$
declare s finance_g34.snapshots%rowtype; v_gross numeric(20,4); v_current numeric(20,4);
 v_target numeric(20,4); v_delta numeric(20,4);
begin
 select * into s from finance_g34.snapshots where workspace_id=p_workspace and conversion_id=p_conversion for update;
 if not found then return 'snapshot_not_found'; end if;
 if p_reviewer is null or p_reason is null or length(trim(p_reason))=0 then return 'review_metadata_required'; end if;
 if p_calc_key is null or length(trim(p_calc_key))=0 then return 'calculation_key_required'; end if;
 if exists(select 1 from finance_g34.commission_ledger where workspace_id=p_workspace and calculation_key=p_calc_key) then return 'duplicate'; end if;
 select coalesce(sum(signed_gross_amount),0) into v_gross from finance_g34.gross_adjustments
 where workspace_id=p_workspace and conversion_id=p_conversion;
 if v_gross<0 or v_gross>s.original_sale then return 'gross_adjustment_out_of_bounds'; end if;
 if exists(select 1 from finance_g34.gross_adjustments where workspace_id=p_workspace and conversion_id=p_conversion and currency<>s.currency) then return 'currency_mismatch'; end if;
 v_target:=finance_g34.target_recovery(s.original_commission,s.original_sale,v_gross,s.adjustment_policy,s.precision);
 if v_target is null then return 'manual_review_required'; end if;
 select coalesce(sum(signed_amount),0) into v_current from finance_g34.commission_ledger
 where workspace_id=p_workspace and conversion_id=p_conversion;
 v_delta:=round(v_target-v_current,s.precision);
 if v_delta=0 then return 'no_change'; end if;
 if v_current+v_delta<0 or v_current+v_delta>s.original_commission then return 'recovery_bounds_violation'; end if;
 insert into finance_g34.commission_ledger(workspace_id,conversion_id,snapshot_id,calculation_key,entry_type,signed_amount,currency,reviewer_id,reason)
 values(p_workspace,p_conversion,s.id,p_calc_key,case when v_delta>0 then 'recovery' else 'recovery_reversal' end,v_delta,s.currency,p_reviewer,p_reason);
 return case when v_delta>0 then 'recovery_posted' else 'recovery_reversal_posted' end;
end $$;
insert into finance_g34.snapshots values
 ('aaaaaaaa-0000-4000-8000-000000000001','11111111-1111-4111-8111-111111111111','aaaaaaaa-1000-4000-8000-000000000001','bbbbbbbb-0000-4000-8000-000000000001',10,100,'USD',2,'pro_rata'),
 ('aaaaaaaa-0000-4000-8000-000000000002','11111111-1111-4111-8111-111111111111','aaaaaaaa-1000-4000-8000-000000000002','bbbbbbbb-0000-4000-8000-000000000002',5,100,'USD',2,'full_on_any_adjustment'),
 ('aaaaaaaa-0000-4000-8000-000000000003','11111111-1111-4111-8111-111111111111','aaaaaaaa-1000-4000-8000-000000000003','bbbbbbbb-0000-4000-8000-000000000003',8,100,'USD',2,'full_on_full_reversal'),
 ('aaaaaaaa-0000-4000-8000-000000000004','11111111-1111-4111-8111-111111111111','aaaaaaaa-1000-4000-8000-000000000004','bbbbbbbb-0000-4000-8000-000000000004',4,100,'USD',2,'manual_review');
insert into finance_g34.gross_adjustments(workspace_id,conversion_id,signed_gross_amount,currency) values
 ('11111111-1111-4111-8111-111111111111','aaaaaaaa-1000-4000-8000-000000000001',40,'USD'),
 ('11111111-1111-4111-8111-111111111111','aaaaaaaa-1000-4000-8000-000000000002',10,'USD'),
 ('11111111-1111-4111-8111-111111111111','aaaaaaaa-1000-4000-8000-000000000003',50,'USD'),
 ('11111111-1111-4111-8111-111111111111','aaaaaaaa-1000-4000-8000-000000000004',20,'USD');
do $assert$ begin
 if finance_g34.post_target_delta('11111111-1111-4111-8111-111111111111','aaaaaaaa-1000-4000-8000-000000000001','calc-1','cccccccc-0000-4000-8000-000000000001','approved pro-rata recovery')<>'recovery_posted' then raise exception 'pro_rata_post_failed'; end if;
 if (select signed_amount from finance_g34.commission_ledger where calculation_key='calc-1')<>4 then raise exception 'pro_rata_amount_wrong'; end if;
 if finance_g34.post_target_delta('11111111-1111-4111-8111-111111111111','aaaaaaaa-1000-4000-8000-000000000001','calc-1','cccccccc-0000-4000-8000-000000000001','duplicate')<>'duplicate' then raise exception 'idempotency_failed'; end if;
 if finance_g34.post_target_delta('11111111-1111-4111-8111-111111111111','aaaaaaaa-1000-4000-8000-000000000001','calc-noop','cccccccc-0000-4000-8000-000000000001','no change')<>'no_change' then raise exception 'no_change_failed'; end if;
 insert into finance_g34.gross_adjustments(workspace_id,conversion_id,signed_gross_amount,currency)
 values('11111111-1111-4111-8111-111111111111','aaaaaaaa-1000-4000-8000-000000000001',-15,'USD');
 if finance_g34.post_target_delta('11111111-1111-4111-8111-111111111111','aaaaaaaa-1000-4000-8000-000000000001','calc-2','cccccccc-0000-4000-8000-000000000001','reversal credit')<>'recovery_reversal_posted' then raise exception 'pro_rata_reversal_failed'; end if;
 if (select sum(signed_amount) from finance_g34.commission_ledger where conversion_id='aaaaaaaa-1000-4000-8000-000000000001')<>2.5 then raise exception 'net_recovery_after_reversal_wrong'; end if;
 if finance_g34.post_target_delta('11111111-1111-4111-8111-111111111111','aaaaaaaa-1000-4000-8000-000000000002','calc-full','cccccccc-0000-4000-8000-000000000001','full recovery')<>'recovery_posted' then raise exception 'full_on_any_failed'; end if;
 if (select sum(signed_amount) from finance_g34.commission_ledger where conversion_id='aaaaaaaa-1000-4000-8000-000000000002')<>5 then raise exception 'full_on_any_amount_wrong'; end if;
 if finance_g34.post_target_delta('11111111-1111-4111-8111-111111111111','aaaaaaaa-1000-4000-8000-000000000003','calc-threshold','cccccccc-0000-4000-8000-000000000001','threshold not met')<>'no_change' then raise exception 'full_on_full_triggered_early'; end if;
 insert into finance_g34.gross_adjustments(workspace_id,conversion_id,signed_gross_amount,currency)
 values('11111111-1111-4111-8111-111111111111','aaaaaaaa-1000-4000-8000-000000000003',50,'USD');
 if finance_g34.post_target_delta('11111111-1111-4111-8111-000000000000','aaaaaaaa-1000-4000-8000-000000000003','calc-wrong-workspace','cccccccc-0000-4000-8000-000000000001','wrong workspace')<>'snapshot_not_found' then raise exception 'workspace_scope_failed'; end if;
 if finance_g34.post_target_delta('11111111-1111-4111-8111-111111111111','aaaaaaaa-1000-4000-8000-000000000003','calc-threshold-2','cccccccc-0000-4000-8000-000000000001','threshold reached')<>'recovery_posted' then raise exception 'full_on_full_not_triggered'; end if;
 if finance_g34.post_target_delta('11111111-1111-4111-8111-111111111111','aaaaaaaa-1000-4000-8000-000000000004','calc-manual','cccccccc-0000-4000-8000-000000000001','manual review required')<>'manual_review_required' then raise exception 'manual_policy_auto_posted'; end if;
 if exists(select 1 from finance_g34.commission_ledger where conversion_id='aaaaaaaa-1000-4000-8000-000000000004') then raise exception 'manual_policy_created_ledger_entry'; end if;
 begin update finance_g34.commission_ledger set signed_amount=999 where calculation_key='calc-1'; raise exception 'ledger_mutation_allowed'; exception when check_violation then null; end;
 if (select sum(signed_amount) from finance_g34.commission_ledger where conversion_id='aaaaaaaa-1000-4000-8000-000000000001')<0
  or (select sum(signed_amount) from finance_g34.commission_ledger where conversion_id='aaaaaaaa-1000-4000-8000-000000000001')>10 then raise exception 'recovery_bound_breached'; end if;
end $assert$;
rollback;
),
 precision smallint not null check(precision between 0 and 4),
 adjustment_policy text not null check(adjustment_policy in ('pro_rata','full_on_any_adjustment','full_on_full_reversal','manual_review')),
 unique(workspace_id,conversion_id),unique(workspace_id,id)
);
create table finance_g34.gross_adjustments(
 id bigint generated always as identity primary key,workspace_id uuid not null,conversion_id uuid not null,
 signed_gross_amount numeric(20,4) not null,currency char(3) not null,
 foreign key(workspace_id,conversion_id) references finance_g34.snapshots(workspace_id,conversion_id)
);
create table finance_g34.commission_ledger(
 id bigint generated always as identity primary key,workspace_id uuid not null,conversion_id uuid not null,
 snapshot_id uuid not null,calculation_key text not null,entry_type text not null check(entry_type in ('recovery','recovery_reversal')),
 signed_amount numeric(20,4) not null check(signed_amount<>0),currency char(3) not null,
 reviewer_id uuid not null,reason text not null,created_at timestamptz not null default now(),
 unique(workspace_id,calculation_key),
 foreign key(workspace_id,conversion_id) references finance_g34.snapshots(workspace_id,conversion_id),
 foreign key(workspace_id,snapshot_id) references finance_g34.snapshots(workspace_id,id)
);
create function finance_g34.reject_mutation() returns trigger language plpgsql as $trigger$
begin raise exception 'commission_ledger_append_only' using errcode='23514'; end
$trigger$;
create trigger commission_ledger_immutable before update or delete on finance_g34.commission_ledger for each row execute function finance_g34.reject_mutation();
create function finance_g34.target_recovery(
 p_commission numeric,p_sale numeric,p_adjusted numeric,p_policy text,p_precision smallint
) returns numeric language plpgsql immutable as $$
declare v_target numeric(20,4);
begin
 if p_commission is null or p_commission<0 or p_sale is null or p_sale<=0
  or p_adjusted is null or p_adjusted<0 or p_adjusted>p_sale
  or p_precision not between 0 and 4 then raise exception 'commission_adjustment_input_invalid'; end if;
 if p_policy='pro_rata' then
  v_target:=round(p_commission*least(1,p_adjusted/p_sale),p_precision);
 elsif p_policy='full_on_any_adjustment' then
  v_target:=case when p_adjusted>0 then p_commission else 0 end;
 elsif p_policy='full_on_full_reversal' then
  v_target:=case when p_adjusted>=p_sale then p_commission else 0 end;
 elsif p_policy='manual_review' then
  return null;
 else raise exception 'commission_adjustment_policy_unsupported';
 end if;
 return least(p_commission,greatest(0,v_target));
end $$;
create function finance_g34.post_target_delta(
 p_workspace uuid,p_conversion uuid,p_calc_key text,p_reviewer uuid,p_reason text
) returns text language plpgsql as $$
declare s finance_g34.snapshots%rowtype; v_gross numeric(20,4); v_current numeric(20,4);
 v_target numeric(20,4); v_delta numeric(20,4);
begin
 select * into s from finance_g34.snapshots where workspace_id=p_workspace and conversion_id=p_conversion for update;
 if not found then return 'snapshot_not_found'; end if;
 if p_reviewer is null or p_reason is null or length(trim(p_reason))=0 then return 'review_metadata_required'; end if;
 if exists(select 1 from finance_g34.commission_ledger where workspace_id=p_workspace and calculation_key=p_calc_key) then return 'duplicate'; end if;
 select coalesce(sum(signed_gross_amount),0) into v_gross from finance_g34.gross_adjustments
 where workspace_id=p_workspace and conversion_id=p_conversion;
 if v_gross<0 or v_gross>s.original_sale then return 'gross_adjustment_out_of_bounds'; end if;
 if exists(select 1 from finance_g34.gross_adjustments where workspace_id=p_workspace and conversion_id=p_conversion and currency<>s.currency) then return 'currency_mismatch'; end if;
 v_target:=finance_g34.target_recovery(s.original_commission,s.original_sale,v_gross,s.adjustment_policy,s.precision);
 if v_target is null then return 'manual_review_required'; end if;
 select coalesce(sum(signed_amount),0) into v_current from finance_g34.commission_ledger
 where workspace_id=p_workspace and conversion_id=p_conversion;
 v_delta:=round(v_target-v_current,s.precision);
 if v_delta=0 then return 'no_change'; end if;
 if v_current+v_delta<0 or v_current+v_delta>s.original_commission then return 'recovery_bounds_violation'; end if;
 insert into finance_g34.commission_ledger(workspace_id,conversion_id,snapshot_id,calculation_key,entry_type,signed_amount,currency,reviewer_id,reason)
 values(p_workspace,p_conversion,s.id,p_calc_key,case when v_delta>0 then 'recovery' else 'recovery_reversal' end,v_delta,s.currency,p_reviewer,p_reason);
 return case when v_delta>0 then 'recovery_posted' else 'recovery_reversal_posted' end;
end $$;
insert into finance_g34.snapshots values
 ('aaaaaaaa-0000-4000-8000-000000000001','11111111-1111-4111-8111-111111111111','aaaaaaaa-1000-4000-8000-000000000001','bbbbbbbb-0000-4000-8000-000000000001',10,100,'USD',2,'pro_rata'),
 ('aaaaaaaa-0000-4000-8000-000000000002','11111111-1111-4111-8111-111111111111','aaaaaaaa-1000-4000-8000-000000000002','bbbbbbbb-0000-4000-8000-000000000002',5,100,'USD',2,'full_on_any_adjustment'),
 ('aaaaaaaa-0000-4000-8000-000000000003','11111111-1111-4111-8111-111111111111','aaaaaaaa-1000-4000-8000-000000000003','bbbbbbbb-0000-4000-8000-000000000003',8,100,'USD',2,'full_on_full_reversal'),
 ('aaaaaaaa-0000-4000-8000-000000000004','11111111-1111-4111-8111-111111111111','aaaaaaaa-1000-4000-8000-000000000004','bbbbbbbb-0000-4000-8000-000000000004',4,100,'USD',2,'manual_review');
insert into finance_g34.gross_adjustments(workspace_id,conversion_id,signed_gross_amount,currency) values
 ('11111111-1111-4111-8111-111111111111','aaaaaaaa-1000-4000-8000-000000000001',40,'USD'),
 ('11111111-1111-4111-8111-111111111111','aaaaaaaa-1000-4000-8000-000000000002',10,'USD'),
 ('11111111-1111-4111-8111-111111111111','aaaaaaaa-1000-4000-8000-000000000003',50,'USD'),
 ('11111111-1111-4111-8111-111111111111','aaaaaaaa-1000-4000-8000-000000000004',20,'USD');
do $assert$ begin
 if finance_g34.post_target_delta('11111111-1111-4111-8111-111111111111','aaaaaaaa-1000-4000-8000-000000000001','calc-1','cccccccc-0000-4000-8000-000000000001','approved pro-rata recovery')<>'recovery_posted' then raise exception 'pro_rata_post_failed'; end if;
 if (select signed_amount from finance_g34.commission_ledger where calculation_key='calc-1')<>4 then raise exception 'pro_rata_amount_wrong'; end if;
 if finance_g34.post_target_delta('11111111-1111-4111-8111-111111111111','aaaaaaaa-1000-4000-8000-000000000001','calc-1','cccccccc-0000-4000-8000-000000000001','duplicate')<>'duplicate' then raise exception 'idempotency_failed'; end if;
 if finance_g34.post_target_delta('11111111-1111-4111-8111-111111111111','aaaaaaaa-1000-4000-8000-000000000001','calc-noop','cccccccc-0000-4000-8000-000000000001','no change')<>'no_change' then raise exception 'no_change_failed'; end if;
 insert into finance_g34.gross_adjustments(workspace_id,conversion_id,signed_gross_amount,currency)
 values('11111111-1111-4111-8111-111111111111','aaaaaaaa-1000-4000-8000-000000000001',-15,'USD');
 if finance_g34.post_target_delta('11111111-1111-4111-8111-111111111111','aaaaaaaa-1000-4000-8000-000000000001','calc-2','cccccccc-0000-4000-8000-000000000001','reversal credit')<>'recovery_reversal_posted' then raise exception 'pro_rata_reversal_failed'; end if;
 if (select sum(signed_amount) from finance_g34.commission_ledger where conversion_id='aaaaaaaa-1000-4000-8000-000000000001')<>2.5 then raise exception 'net_recovery_after_reversal_wrong'; end if;
 if finance_g34.post_target_delta('11111111-1111-4111-8111-111111111111','aaaaaaaa-1000-4000-8000-000000000002','calc-full','cccccccc-0000-4000-8000-000000000001','full recovery')<>'recovery_posted' then raise exception 'full_on_any_failed'; end if;
 if (select sum(signed_amount) from finance_g34.commission_ledger where conversion_id='aaaaaaaa-1000-4000-8000-000000000002')<>5 then raise exception 'full_on_any_amount_wrong'; end if;
 if finance_g34.post_target_delta('11111111-1111-4111-8111-111111111111','aaaaaaaa-1000-4000-8000-000000000003','calc-threshold','cccccccc-0000-4000-8000-000000000001','threshold not met')<>'no_change' then raise exception 'full_on_full_triggered_early'; end if;
 insert into finance_g34.gross_adjustments(workspace_id,conversion_id,signed_gross_amount,currency)
 values('11111111-1111-4111-8111-111111111111','aaaaaaaa-1000-4000-8000-000000000003',50,'USD');
 if finance_g34.post_target_delta('11111111-1111-4111-8111-000000000000','aaaaaaaa-1000-4000-8000-000000000003','calc-wrong-workspace','cccccccc-0000-4000-8000-000000000001','wrong workspace')<>'snapshot_not_found' then raise exception 'workspace_scope_failed'; end if;
 if finance_g34.post_target_delta('11111111-1111-4111-8111-111111111111','aaaaaaaa-1000-4000-8000-000000000003','calc-threshold-2','cccccccc-0000-4000-8000-000000000001','threshold reached')<>'recovery_posted' then raise exception 'full_on_full_not_triggered'; end if;
 if finance_g34.post_target_delta('11111111-1111-4111-8111-111111111111','aaaaaaaa-1000-4000-8000-000000000004','calc-manual','cccccccc-0000-4000-8000-000000000001','manual review required')<>'manual_review_required' then raise exception 'manual_policy_auto_posted'; end if;
 if exists(select 1 from finance_g34.commission_ledger where conversion_id='aaaaaaaa-1000-4000-8000-000000000004') then raise exception 'manual_policy_created_ledger_entry'; end if;
 begin update finance_g34.commission_ledger set signed_amount=999 where calculation_key='calc-1'; raise exception 'ledger_mutation_allowed'; exception when check_violation then null; end;
 if (select sum(signed_amount) from finance_g34.commission_ledger where conversion_id='aaaaaaaa-1000-4000-8000-000000000001')<0
  or (select sum(signed_amount) from finance_g34.commission_ledger where conversion_id='aaaaaaaa-1000-4000-8000-000000000001')>10 then raise exception 'recovery_bound_breached'; end if;
end $assert$;
rollback;

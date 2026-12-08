-- G27 finance ownership mapping contract. Disposable PostgreSQL 17 only.
\set ON_ERROR_STOP on
begin;
create table workspaces(id uuid primary key);
create table legacy_directions(id uuid primary key);
create table finance_source_rows(
 source_table text not null check(source_table in ('affiliate_conversions','affiliate_commissions','affiliate_payouts','affiliate_expenses')),
 source_id uuid not null,
 direction_id uuid not null references legacy_directions(id),
 primary key(source_table,source_id)
);
create table finance_ownership_decisions(
 source_table text not null,
 source_id uuid not null,
 decision text not null check(decision in ('pending','approved','rejected')),
 target_workspace_id uuid references workspaces(id),
 reviewer_id uuid,
 reviewed_at timestamptz,
 reason text,
 evidence_ref text,
 primary key(source_table,source_id),
 foreign key(source_table,source_id) references finance_source_rows(source_table,source_id),
 check (
  (decision='pending' and target_workspace_id is null and reviewer_id is null and reviewed_at is null)
  or
  (decision='rejected' and target_workspace_id is null and reviewer_id is not null and reviewed_at is not null and length(trim(coalesce(reason,'')))>0)
  or
  (decision='approved' and target_workspace_id is not null and reviewer_id is not null and reviewed_at is not null and length(trim(coalesce(reason,'')))>0 and length(trim(coalesce(evidence_ref,'')))>0)
 )
);
create function enforce_approved_finance_mapping() returns trigger language plpgsql set search_path=''
as $fn$
declare v_target uuid;
begin
 select d.target_workspace_id into v_target
 from public.finance_ownership_decisions d
 where d.source_table=new.decision_source_table
   and d.source_id=new.decision_source_id
   and d.source_table=new.source_table
   and d.source_id=new.source_id
   and d.decision='approved';
 if not found or v_target is distinct from new.workspace_id then
  raise exception 'finance_mapping_not_approved_or_target_mismatch' using errcode='23514';
 end if;
 return new;
end $fn$;
create table finance_workspace_assignments(
 source_table text not null,
 source_id uuid not null,
 workspace_id uuid not null references workspaces(id),
 decision_source_table text not null,
 decision_source_id uuid not null,
 assigned_at timestamptz not null default now(),
 primary key(source_table,source_id),
 foreign key(source_table,source_id) references finance_source_rows(source_table,source_id),
 foreign key(decision_source_table,decision_source_id) references finance_ownership_decisions(source_table,source_id)
);
create trigger finance_assignment_requires_approval before insert or update on finance_workspace_assignments for each row execute function enforce_approved_finance_mapping();
insert into workspaces values
 ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'),('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb');
insert into legacy_directions values
 ('dddddddd-dddd-4ddd-8ddd-dddddddddddd'),('eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee');
insert into finance_source_rows values
 ('affiliate_commissions','10000000-0000-4000-8000-000000000001','dddddddd-dddd-4ddd-8ddd-dddddddddddd'),
 ('affiliate_payouts','20000000-0000-4000-8000-000000000001','dddddddd-dddd-4ddd-8ddd-dddddddddddd'),
 ('affiliate_expenses','30000000-0000-4000-8000-000000000001','eeeeeeee-eeee-4eee-8eee-eeeeeeeeeeee'),
 ('affiliate_conversions','40000000-0000-4000-8000-000000000001','dddddddd-dddd-4ddd-8ddd-dddddddddddd');
-- A shared direction is not proof of common tenant ownership.
insert into finance_ownership_decisions(source_table,source_id,decision)
select source_table,source_id,'pending' from finance_source_rows;
do $pending_guard$
begin
 begin
  insert into finance_workspace_assignments(source_table,source_id,workspace_id,decision_source_table,decision_source_id)
  values('affiliate_commissions','10000000-0000-4000-8000-000000000001','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','affiliate_commissions','10000000-0000-4000-8000-000000000001');
  raise exception 'FAIL: pending mapping was assigned';
 exception when check_violation then null;
 end;
 if exists(select 1 from finance_workspace_assignments) then raise exception 'FAIL: pending source assigned'; end if;
end $pending_guard$;
-- Rejection is terminal for assignment; approval needs reviewer, reason and evidence.
update finance_ownership_decisions set decision='rejected',reviewer_id='11111111-1111-4111-8111-111111111111',reviewed_at=now(),reason='No verifiable ownership evidence'
where source_table='affiliate_expenses';
do $rejected_guard$
begin
 begin
  insert into finance_workspace_assignments(source_table,source_id,workspace_id,decision_source_table,decision_source_id)
  values('affiliate_expenses','30000000-0000-4000-8000-000000000001','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','affiliate_expenses','30000000-0000-4000-8000-000000000001');
  raise exception 'FAIL: rejected mapping was assigned';
 exception when others then
  if sqlerrm='FAIL: rejected mapping was assigned' then raise; end if;
 end;
end $rejected_guard$;
update finance_ownership_decisions set decision='approved',target_workspace_id='aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',
 reviewer_id='11111111-1111-4111-8111-111111111111',reviewed_at=now(),
 reason='Ownership confirmed by explicit source evidence',evidence_ref='review-ticket:G27-001'
where source_table='affiliate_commissions';
insert into finance_workspace_assignments(source_table,source_id,workspace_id,decision_source_table,decision_source_id)
values('affiliate_commissions','10000000-0000-4000-8000-000000000001','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','affiliate_commissions','10000000-0000-4000-8000-000000000001');
do $approval_guard$
begin
 if (select count(*) from finance_workspace_assignments)<>1 then raise exception 'FAIL: only explicitly approved source may be assigned'; end if;
 if exists(select 1 from finance_workspace_assignments a join finance_source_rows s using(source_table,source_id) where s.direction_id='dddddddd-dddd-4ddd-8ddd-dddddddddddd' and a.workspace_id<>'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa') then raise exception 'FAIL: direction was treated as tenant ownership'; end if;
 if exists(select 1 from finance_source_rows s left join finance_ownership_decisions d using(source_table,source_id) where d.source_id is null) then raise exception 'FAIL: source row missing explicit decision record'; end if;
end $approval_guard$;
-- A linked commission and payout must resolve to the same workspace.
create table finance_link_contract(
 commission_id uuid primary key,
 commission_workspace_id uuid not null,
 payout_id uuid,
 payout_workspace_id uuid,
 check(payout_id is null or commission_workspace_id=payout_workspace_id)
);
insert into finance_link_contract values('10000000-0000-4000-8000-000000000001','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','20000000-0000-4000-8000-000000000001','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa');
do $cross_workspace_link$
begin
 begin
  insert into finance_link_contract values('10000000-0000-4000-8000-000000000002','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','20000000-0000-4000-8000-000000000002','bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb');
  raise exception 'FAIL: cross-workspace commission/payout link accepted';
 exception when check_violation then null;
 end;
end $cross_workspace_link$;
-- Personal payout instruments are outside workspace assignment.
create table personal_payout_profiles(user_id uuid primary key, instrument_ref text);
insert into personal_payout_profiles values('11111111-1111-4111-8111-111111111111','opaque-private-reference');
do $personal_boundary$
begin
 if exists(select 1 from finance_workspace_assignments where source_table='personal_payout_profiles') then raise exception 'FAIL: personal payout profile entered workspace map'; end if;
end $personal_boundary$;
rollback;

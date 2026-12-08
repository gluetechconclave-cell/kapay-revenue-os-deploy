-- G42 trusted maker-checker, tenant RLS and immutable terms snapshot contract.
-- Disposable PostgreSQL only. No hosted Supabase objects or financial data.
begin;
create schema finance_g42;
create schema if not exists auth;
create schema if not exists private;
do $$ begin
 if not exists(select 1 from pg_roles where rolname='authenticated') then create role authenticated nologin; end if;
end $$;
create or replace function auth.uid() returns uuid language sql stable set search_path=''
as $$ select nullif(current_setting('request.jwt.claim.sub',true),'')::uuid $$;
grant usage on schema auth to authenticated;
grant execute on function auth.uid() to authenticated;
grant usage on schema finance_g42,private to authenticated;
create table private.g42_memberships(workspace_id uuid not null,user_id uuid not null,role text not null,status text not null default 'active' check(status in('active','suspended')),primary key(workspace_id,user_id));
create function private.g42_has_role(p_workspace uuid,p_roles text[]) returns boolean language sql stable security definer set search_path=''
as $$ select exists(select 1 from private.g42_memberships m where m.workspace_id=p_workspace and m.user_id=auth.uid() and m.status='active' and m.role=any(p_roles)) $$;
revoke all on function private.g42_has_role(uuid,text[]) from public;
grant execute on function private.g42_has_role(uuid,text[]) to authenticated;
create table finance_g42.terms_versions(
 id uuid primary key,workspace_id uuid not null,program_id uuid not null,offer_id uuid,version_no integer not null check(version_no>0),
 status text not null check(status in('draft','approved')),effective_from timestamptz not null,
 commission_type text not null check(commission_type in('fixed','percentage')),commission_value numeric(20,8) not null check(commission_value>=0),
 currency char(3) not null,basis text not null check(basis in('sale_amount','qualified_event')),
 adjustment_policy text not null check(adjustment_policy in('pro_rata','full_on_any_adjustment','full_on_full_reversal','manual_review')),
 created_by uuid not null,approved_by uuid,approved_at timestamptz,evidence_digest text,
 unique(workspace_id,id),unique(workspace_id,program_id,offer_id,version_no),
 check((status='draft' and approved_by is null and approved_at is null) or (status='approved' and approved_by is not null and approved_at is not null and approved_by<>created_by and evidence_digest ~ '^[0-9a-f]{64}$' and effective_from>=approved_at))
);
create unique index g42_program_effective_uq on finance_g42.terms_versions(workspace_id,program_id,effective_from) where offer_id is null;
create unique index g42_offer_effective_uq on finance_g42.terms_versions(workspace_id,program_id,offer_id,effective_from) where offer_id is not null;
create function finance_g42.guard_terms() returns trigger language plpgsql set search_path=''
as $ begin
 if old.status='approved' then raise exception 'approved_terms_immutable' using errcode='23514'; end if;
 if row(new.id,new.workspace_id,new.program_id,new.offer_id,new.version_no,new.effective_from,new.commission_type,new.commission_value,new.currency,new.basis,new.adjustment_policy,new.created_by)
    is distinct from
    row(old.id,old.workspace_id,old.program_id,old.offer_id,old.version_no,old.effective_from,old.commission_type,old.commission_value,old.currency,old.basis,old.adjustment_policy,old.created_by) then
   raise exception 'terms_identity_and_formula_immutable_after_creation' using errcode='23514';
 end if;
 if new.status='approved' and (new.approved_by is distinct from auth.uid() or new.approved_by=new.created_by or new.approved_at is null or new.effective_from<new.approved_at or new.evidence_digest !~ '^[0-9a-f]{64}
create trigger g42_terms_guard before update on finance_g42.terms_versions for each row execute function finance_g42.guard_terms();
create function finance_g42.approve_terms(p_terms_id uuid,p_evidence_digest text) returns text language plpgsql security invoker set search_path=''
as $$ declare n integer; begin
 update finance_g42.terms_versions set status='approved',approved_by=auth.uid(),approved_at=clock_timestamp(),evidence_digest=p_evidence_digest where id=p_terms_id and status='draft';
 get diagnostics n=row_count;
 if n=1 then return 'approved'; end if;
 if exists(select 1 from finance_g42.terms_versions where id=p_terms_id and status='approved') then return 'already_approved'; end if;
 return 'not_found_or_forbidden'; end $$;
revoke all on function finance_g42.approve_terms(uuid,text) from public;
grant execute on function finance_g42.approve_terms(uuid,text) to authenticated;
create table finance_g42.revocations(
 id uuid primary key,workspace_id uuid not null,terms_version_id uuid not null,effective_at timestamptz not null,revoked_by uuid not null,
 reason_code text not null check(length(trim(reason_code))>0),unique(workspace_id,terms_version_id),
 foreign key(workspace_id,terms_version_id) references finance_g42.terms_versions(workspace_id,id)
);
create function finance_g42.guard_revocation() returns trigger language plpgsql set search_path=''
as $$ declare v finance_g42.terms_versions%rowtype; begin
 if tg_op<>'INSERT' then raise exception 'revocations_append_only' using errcode='23514'; end if;
 select * into v from finance_g42.terms_versions where workspace_id=new.workspace_id and id=new.terms_version_id;
 if not found or v.status<>'approved' or new.effective_at<v.effective_from or new.revoked_by is distinct from auth.uid() then
 raise exception 'trusted_valid_revocation_required' using errcode='23514'; end if;
 return new; end $$;
create trigger g42_revocation_guard before insert or update or delete on finance_g42.revocations for each row execute function finance_g42.guard_revocation();
create function finance_g42.revoke_terms(p_terms_id uuid,p_reason text) returns text language plpgsql security invoker set search_path=''
as $$ declare v finance_g42.terms_versions%rowtype; begin
 select * into v from finance_g42.terms_versions where id=p_terms_id and status='approved';
 if not found then return 'not_found_or_forbidden'; end if;
 insert into finance_g42.revocations(id,workspace_id,terms_version_id,effective_at,revoked_by,reason_code)
 values(gen_random_uuid(),v.workspace_id,v.id,greatest(clock_timestamp(),v.effective_from),auth.uid(),p_reason);
 return 'revoked'; end $$;
revoke all on function finance_g42.revoke_terms(uuid,text) from public;
grant execute on function finance_g42.revoke_terms(uuid,text) to authenticated;
create table finance_g42.calculation_snapshots(
 id uuid primary key,workspace_id uuid not null,conversion_id uuid not null,terms_version_id uuid not null,
 terms_digest text not null check(terms_digest ~ '^[0-9a-f]{64}$'),commission_amount numeric(20,4) not null check(commission_amount>=0),
 currency char(3) not null,adjustment_policy text not null,created_at timestamptz not null default clock_timestamp(),
 unique(workspace_id,conversion_id),foreign key(workspace_id,terms_version_id) references finance_g42.terms_versions(workspace_id,id)
);
create function finance_g42.reject_snapshot_mutation() returns trigger language plpgsql set search_path=''
as $$ begin raise exception 'calculation_snapshot_immutable' using errcode='23514'; end $$;
create trigger g42_snapshot_immutable before update or delete on finance_g42.calculation_snapshots for each row execute function finance_g42.reject_snapshot_mutation();
alter table finance_g42.terms_versions enable row level security; alter table finance_g42.terms_versions force row level security;
alter table finance_g42.revocations enable row level security; alter table finance_g42.revocations force row level security;
alter table finance_g42.calculation_snapshots enable row level security; alter table finance_g42.calculation_snapshots force row level security;
create policy g42_terms_select on finance_g42.terms_versions for select to authenticated using(private.g42_has_role(workspace_id,array['owner','admin','manager','operator','analyst','finance_viewer','admin']));
create policy g42_terms_approve on finance_g42.terms_versions for update to authenticated using(private.g42_has_role(workspace_id,array['owner','admin','admin'])) with check(private.g42_has_role(workspace_id,array['owner','admin','admin']));
create policy g42_revocation_select on finance_g42.revocations for select to authenticated using(private.g42_has_role(workspace_id,array['owner','admin','manager','analyst','finance_viewer','admin']));
create policy g42_revocation_insert on finance_g42.revocations for insert to authenticated with check(private.g42_has_role(workspace_id,array['owner','admin','admin']));
create policy g42_snapshot_select on finance_g42.calculation_snapshots for select to authenticated using(private.g42_has_role(workspace_id,array['owner','admin','manager','analyst','finance_viewer','admin']));
revoke all on private.g42_memberships from public,authenticated;
revoke all on finance_g42.terms_versions,finance_g42.revocations,finance_g42.calculation_snapshots from public;
grant select,update on finance_g42.terms_versions to authenticated;
grant select,insert on finance_g42.revocations to authenticated;
grant select on finance_g42.calculation_snapshots to authenticated;
insert into private.g42_memberships values
('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','11111111-1111-4111-8111-111111111111','owner','active'),
('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','22222222-2222-4222-8222-222222222222','admin','active'),
('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','33333333-3333-4333-8333-333333333333','operator','active'),
('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb','22222222-2222-4222-8222-222222222222','analyst','active');
insert into finance_g42.terms_versions(id,workspace_id,program_id,version_no,status,effective_from,commission_type,commission_value,currency,basis,adjustment_policy,created_by)
values
('40000000-0000-4000-8000-000000000001','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','50000000-0000-4000-8000-000000000001',1,'draft',clock_timestamp()+interval '1 day','percentage',10,'USD','sale_amount','pro_rata','11111111-1111-4111-8111-111111111111'),
('40000000-0000-4000-8000-000000000002','bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb','60000000-0000-4000-8000-000000000001',1,'draft',clock_timestamp()+interval '1 day','fixed',5,'EUR','qualified_event','manual_review','22222222-2222-4222-8222-222222222222');
insert into finance_g42.calculation_snapshots(id,workspace_id,conversion_id,terms_version_id,terms_digest,commission_amount,currency,adjustment_policy)
values('70000000-0000-4000-8000-000000000001','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','71000000-0000-4000-8000-000000000001','40000000-0000-4000-8000-000000000001',repeat('a',64),10,'USD','pro_rata');
set role authenticated;
select set_config('request.jwt.claim.sub','11111111-1111-4111-8111-111111111111',true);
do $$ begin
 if (select count(*) from finance_g42.terms_versions)<>1 then raise exception 'workspace_select_isolation_failed'; end if;
 begin perform finance_g42.approve_terms('40000000-0000-4000-8000-000000000001',repeat('b',64)); raise exception 'self_approval_was_allowed'; exception when check_violation then if sqlerrm not like 'trusted_independent%' then raise; end if; end;
end $$;
select set_config('request.jwt.claim.sub','33333333-3333-4333-8333-333333333333',true);
do $$ begin if finance_g42.approve_terms('40000000-0000-4000-8000-000000000001',repeat('b',64))<>'not_found_or_forbidden' then raise exception 'operator_approval_not_denied'; end if; end $$;
select set_config('request.jwt.claim.sub','22222222-2222-4222-8222-222222222222',true);
do $$ begin
 if finance_g42.approve_terms('40000000-0000-4000-8000-000000000001',repeat('b',64))<>'approved' then raise exception 'independent_approval_failed'; end if;
 if finance_g42.approve_terms('40000000-0000-4000-8000-000000000001',repeat('b',64))<>'already_approved' then raise exception 'approval_idempotency_failed'; end if;
 if finance_g42.revoke_terms('40000000-0000-4000-8000-000000000001','terms_withdrawn')<>'revoked' then raise exception 'trusted_revocation_failed'; end if;
end $$;
reset role;
do $$ begin
 begin update finance_g42.calculation_snapshots set commission_amount=999 where id='70000000-0000-4000-8000-000000000001'; raise exception 'snapshot_update_allowed'; exception when check_violation then if sqlerrm<>'calculation_snapshot_immutable' then raise; end if; end;
 begin delete from finance_g42.calculation_snapshots where id='70000000-0000-4000-8000-000000000001'; raise exception 'snapshot_delete_allowed'; exception when check_violation then if sqlerrm<>'calculation_snapshot_immutable' then raise; end if; end;
 begin update finance_g42.revocations set reason_code='mutated' where terms_version_id='40000000-0000-4000-8000-000000000001'; raise exception 'revocation_update_allowed'; exception when check_violation then if sqlerrm<>'revocations_append_only' then raise; end if; end;
end $$;
rollback;
) then
 raise exception 'trusted_independent_nonretroactive_approval_required' using errcode='23514'; end if;
 return new; end $;
create trigger g42_terms_guard before update on finance_g42.terms_versions for each row execute function finance_g42.guard_terms();
create function finance_g42.approve_terms(p_terms_id uuid,p_evidence_digest text) returns text language plpgsql security invoker set search_path=''
as $$ declare n integer; begin
 update finance_g42.terms_versions set status='approved',approved_by=auth.uid(),approved_at=clock_timestamp(),evidence_digest=p_evidence_digest where id=p_terms_id and status='draft';
 get diagnostics n=row_count;
 if n=1 then return 'approved'; end if;
 if exists(select 1 from finance_g42.terms_versions where id=p_terms_id and status='approved') then return 'already_approved'; end if;
 return 'not_found_or_forbidden'; end $$;
revoke all on function finance_g42.approve_terms(uuid,text) from public;
grant execute on function finance_g42.approve_terms(uuid,text) to authenticated;
create table finance_g42.revocations(
 id uuid primary key,workspace_id uuid not null,terms_version_id uuid not null,effective_at timestamptz not null,revoked_by uuid not null,
 reason_code text not null check(length(trim(reason_code))>0),unique(workspace_id,terms_version_id),
 foreign key(workspace_id,terms_version_id) references finance_g42.terms_versions(workspace_id,id)
);
create function finance_g42.guard_revocation() returns trigger language plpgsql set search_path=''
as $$ declare v finance_g42.terms_versions%rowtype; begin
 if tg_op<>'INSERT' then raise exception 'revocations_append_only' using errcode='23514'; end if;
 select * into v from finance_g42.terms_versions where workspace_id=new.workspace_id and id=new.terms_version_id;
 if not found or v.status<>'approved' or new.effective_at<v.effective_from or new.revoked_by is distinct from auth.uid() then
 raise exception 'trusted_valid_revocation_required' using errcode='23514'; end if;
 return new; end $$;
create trigger g42_revocation_guard before insert or update or delete on finance_g42.revocations for each row execute function finance_g42.guard_revocation();
create function finance_g42.revoke_terms(p_terms_id uuid,p_reason text) returns text language plpgsql security invoker set search_path=''
as $$ declare v finance_g42.terms_versions%rowtype; begin
 select * into v from finance_g42.terms_versions where id=p_terms_id and status='approved';
 if not found then return 'not_found_or_forbidden'; end if;
 insert into finance_g42.revocations(id,workspace_id,terms_version_id,effective_at,revoked_by,reason_code)
 values(gen_random_uuid(),v.workspace_id,v.id,greatest(clock_timestamp(),v.effective_from),auth.uid(),p_reason);
 return 'revoked'; end $$;
revoke all on function finance_g42.revoke_terms(uuid,text) from public;
grant execute on function finance_g42.revoke_terms(uuid,text) to authenticated;
create table finance_g42.calculation_snapshots(
 id uuid primary key,workspace_id uuid not null,conversion_id uuid not null,terms_version_id uuid not null,
 terms_digest text not null check(terms_digest ~ '^[0-9a-f]{64}$'),commission_amount numeric(20,4) not null check(commission_amount>=0),
 currency char(3) not null,adjustment_policy text not null,created_at timestamptz not null default clock_timestamp(),
 unique(workspace_id,conversion_id),foreign key(workspace_id,terms_version_id) references finance_g42.terms_versions(workspace_id,id)
);
create function finance_g42.reject_snapshot_mutation() returns trigger language plpgsql set search_path=''
as $$ begin raise exception 'calculation_snapshot_immutable' using errcode='23514'; end $$;
create trigger g42_snapshot_immutable before update or delete on finance_g42.calculation_snapshots for each row execute function finance_g42.reject_snapshot_mutation();
alter table finance_g42.terms_versions enable row level security; alter table finance_g42.terms_versions force row level security;
alter table finance_g42.revocations enable row level security; alter table finance_g42.revocations force row level security;
alter table finance_g42.calculation_snapshots enable row level security; alter table finance_g42.calculation_snapshots force row level security;
create policy g42_terms_select on finance_g42.terms_versions for select to authenticated using(private.g42_has_role(workspace_id,array['owner','admin','manager','operator','analyst','finance_viewer','admin']));
create policy g42_terms_approve on finance_g42.terms_versions for update to authenticated using(private.g42_has_role(workspace_id,array['owner','admin','admin'])) with check(private.g42_has_role(workspace_id,array['owner','admin','admin']));
create policy g42_revocation_select on finance_g42.revocations for select to authenticated using(private.g42_has_role(workspace_id,array['owner','admin','manager','analyst','finance_viewer','admin']));
create policy g42_revocation_insert on finance_g42.revocations for insert to authenticated with check(private.g42_has_role(workspace_id,array['owner','admin','admin']));
create policy g42_snapshot_select on finance_g42.calculation_snapshots for select to authenticated using(private.g42_has_role(workspace_id,array['owner','admin','manager','analyst','finance_viewer','admin']));
revoke all on private.g42_memberships from public,authenticated;
revoke all on finance_g42.terms_versions,finance_g42.revocations,finance_g42.calculation_snapshots from public;
grant select,update on finance_g42.terms_versions to authenticated;
grant select,insert on finance_g42.revocations to authenticated;
grant select on finance_g42.calculation_snapshots to authenticated;
insert into private.g42_memberships values
('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','11111111-1111-4111-8111-111111111111','owner','active'),
('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','22222222-2222-4222-8222-222222222222','admin','active'),
('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','33333333-3333-4333-8333-333333333333','operator','active'),
('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb','22222222-2222-4222-8222-222222222222','analyst','active');
insert into finance_g42.terms_versions(id,workspace_id,program_id,version_no,status,effective_from,commission_type,commission_value,currency,basis,adjustment_policy,created_by)
values
('40000000-0000-4000-8000-000000000001','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','50000000-0000-4000-8000-000000000001',1,'draft',clock_timestamp()+interval '1 day','percentage',10,'USD','sale_amount','pro_rata','11111111-1111-4111-8111-111111111111'),
('40000000-0000-4000-8000-000000000002','bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb','60000000-0000-4000-8000-000000000001',1,'draft',clock_timestamp()+interval '1 day','fixed',5,'EUR','qualified_event','manual_review','22222222-2222-4222-8222-222222222222');
insert into finance_g42.calculation_snapshots(id,workspace_id,conversion_id,terms_version_id,terms_digest,commission_amount,currency,adjustment_policy)
values('70000000-0000-4000-8000-000000000001','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','71000000-0000-4000-8000-000000000001','40000000-0000-4000-8000-000000000001',repeat('a',64),10,'USD','pro_rata');
set role authenticated;
select set_config('request.jwt.claim.sub','11111111-1111-4111-8111-111111111111',true);
do $$ begin
 if (select count(*) from finance_g42.terms_versions)<>1 then raise exception 'workspace_select_isolation_failed'; end if;
 begin perform finance_g42.approve_terms('40000000-0000-4000-8000-000000000001',repeat('b',64)); raise exception 'self_approval_was_allowed'; exception when check_violation then if sqlerrm not like 'trusted_independent%' then raise; end if; end;
end $$;
select set_config('request.jwt.claim.sub','33333333-3333-4333-8333-333333333333',true);
do $$ begin if finance_g42.approve_terms('40000000-0000-4000-8000-000000000001',repeat('b',64))<>'not_found_or_forbidden' then raise exception 'operator_approval_not_denied'; end if; end $$;
select set_config('request.jwt.claim.sub','22222222-2222-4222-8222-222222222222',true);
do $$ begin
 if finance_g42.approve_terms('40000000-0000-4000-8000-000000000001',repeat('b',64))<>'approved' then raise exception 'independent_approval_failed'; end if;
 if finance_g42.approve_terms('40000000-0000-4000-8000-000000000001',repeat('b',64))<>'already_approved' then raise exception 'approval_idempotency_failed'; end if;
 if finance_g42.revoke_terms('40000000-0000-4000-8000-000000000001','terms_withdrawn')<>'revoked' then raise exception 'trusted_revocation_failed'; end if;
end $$;
reset role;
do $$ begin
 begin update finance_g42.calculation_snapshots set commission_amount=999 where id='70000000-0000-4000-8000-000000000001'; raise exception 'snapshot_update_allowed'; exception when check_violation then if sqlerrm<>'calculation_snapshot_immutable' then raise; end if; end;
 begin delete from finance_g42.calculation_snapshots where id='70000000-0000-4000-8000-000000000001'; raise exception 'snapshot_delete_allowed'; exception when check_violation then if sqlerrm<>'calculation_snapshot_immutable' then raise; end if; end;
 begin update finance_g42.revocations set reason_code='mutated' where terms_version_id='40000000-0000-4000-8000-000000000001'; raise exception 'revocation_update_allowed'; exception when check_violation then if sqlerrm<>'revocations_append_only' then raise; end if; end;
end $$;
rollback;

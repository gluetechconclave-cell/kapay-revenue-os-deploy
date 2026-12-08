-- G41 canonical commission terms enrichment contract.
-- Disposable PostgreSQL only. Synthetic rows; no live schema or financial data.
begin;
create schema finance_g41;
create table finance_g41.workspaces(id uuid primary key);
create table finance_g41.programs(id uuid primary key,workspace_id uuid not null,unique(workspace_id,id),
 foreign key(workspace_id) references finance_g41.workspaces(id));
create table finance_g41.offers(id uuid primary key,workspace_id uuid not null,program_id uuid not null,unique(workspace_id,id),
 foreign key(workspace_id,program_id) references finance_g41.programs(workspace_id,id));
create table finance_g41.terms_versions(
 id uuid primary key, workspace_id uuid not null, program_id uuid not null, offer_id uuid,
 version_no integer not null check(version_no>0), status text not null check(status in('draft','approved')),
 effective_from timestamptz not null, commission_type text not null check(commission_type in('fixed','percentage')),
 commission_value numeric(20,8) not null check(commission_value>=0), currency char(3) not null check(currency ~ '^[A-Z]{3}$'),
 basis text not null check(basis in('sale_amount','qualified_event')), rounding_mode text not null default 'half_up' check(rounding_mode='half_up'),
 precision smallint not null check(precision between 0 and 4), minimum_basis_amount numeric(20,8), maximum_commission_amount numeric(20,8),
 adjustment_policy text not null check(adjustment_policy in('pro_rata','full_on_any_adjustment','full_on_full_reversal','manual_review')),
 terms_source_url text, evidence_digest text, created_by uuid not null, approved_by uuid, approved_at timestamptz,
 unique(workspace_id,id),
 foreign key(workspace_id,program_id) references finance_g41.programs(workspace_id,id),
 foreign key(workspace_id,offer_id) references finance_g41.offers(workspace_id,id),
 check((commission_type='fixed' and basis='qualified_event') or (commission_type='percentage' and basis='sale_amount')),
 check(minimum_basis_amount is null or minimum_basis_amount>=0),
 check(maximum_commission_amount is null or maximum_commission_amount>=0),
 check(status='draft' or (approved_by is not null and approved_at is not null and evidence_digest ~ '^[0-9a-f]{64}$' and approved_by<>created_by))
);
create unique index g41_program_version_uq on finance_g41.terms_versions(workspace_id,program_id,version_no) where offer_id is null;
create unique index g41_offer_version_uq on finance_g41.terms_versions(workspace_id,program_id,offer_id,version_no) where offer_id is not null;
create unique index g41_program_effective_uq on finance_g41.terms_versions(workspace_id,program_id,effective_from) where offer_id is null;
create unique index g41_offer_effective_uq on finance_g41.terms_versions(workspace_id,program_id,offer_id,effective_from) where offer_id is not null;
create table finance_g41.revocations(
 id uuid primary key,workspace_id uuid not null,terms_version_id uuid not null,effective_at timestamptz not null,
 revoked_by uuid not null,reason_code text not null check(length(trim(reason_code))>0),
 unique(workspace_id,terms_version_id),
 foreign key(workspace_id,terms_version_id) references finance_g41.terms_versions(workspace_id,id)
);
create function finance_g41.guard_approved_terms() returns trigger language plpgsql as $$
begin
 if tg_op='DELETE' and old.status='approved' then raise exception 'approved_terms_immutable' using errcode='23514'; end if;
 if tg_op='UPDATE' and old.status='approved' then raise exception 'approved_terms_immutable' using errcode='23514'; end if;
 if tg_op='DELETE' then return old; end if;
 if new.status='approved' and (new.approved_by is null or new.approved_at is null or new.approved_by=new.created_by or new.effective_from<new.approved_at) then
   raise exception 'independent_non_retroactive_approval_required' using errcode='23514';
 end if;
 return new;
end $$;
create trigger g41_terms_immutable before insert or update or delete on finance_g41.terms_versions for each row execute function finance_g41.guard_approved_terms();
create function finance_g41.guard_revocation() returns trigger language plpgsql as $$
declare v_effective timestamptz; v_status text;
begin
 if tg_op<>'INSERT' then raise exception 'revocation_append_only' using errcode='23514'; end if;
 select effective_from,status into v_effective,v_status from finance_g41.terms_versions where workspace_id=new.workspace_id and id=new.terms_version_id;
 if not found or v_status<>'approved' or new.effective_at<v_effective then raise exception 'invalid_revocation' using errcode='23514'; end if;
 return new;
end $$;
create trigger g41_revocation_guard before insert or update or delete on finance_g41.revocations for each row execute function finance_g41.guard_revocation();
create function finance_g41.resolve(p_workspace uuid,p_program uuid,p_offer uuid,p_at timestamptz)
returns uuid language sql stable as $$
 with latest as (
  select t.id,t.workspace_id from finance_g41.terms_versions t
  where t.workspace_id=p_workspace and t.program_id=p_program and t.offer_id is not distinct from p_offer
    and t.status='approved' and t.effective_from<=p_at
  order by t.effective_from desc limit 1
 )
 select l.id from latest l where not exists(
  select 1 from finance_g41.revocations r where r.workspace_id=l.workspace_id and r.terms_version_id=l.id and r.effective_at<=p_at
 )
$$;
create function finance_g41.calculate(p_terms uuid,p_basis numeric,p_currency char(3))
returns numeric language plpgsql stable as $$
declare t finance_g41.terms_versions%rowtype; v numeric(20,8);
begin
 select * into t from finance_g41.terms_versions where id=p_terms and status='approved';
 if not found then raise exception 'approved_terms_required'; end if;
 if p_currency is distinct from t.currency then raise exception 'commission_currency_mismatch'; end if;
 if t.commission_type='fixed' then
   if p_basis is not null then raise exception 'fixed_event_basis_must_be_null'; end if;
   v:=t.commission_value;
 else
   if p_basis is null or p_basis<0 then raise exception 'sale_basis_required'; end if;
   if t.minimum_basis_amount is not null and p_basis<t.minimum_basis_amount then return 0; end if;
   v:=p_basis*t.commission_value/100;
 end if;
 if t.maximum_commission_amount is not null then v:=least(v,t.maximum_commission_amount); end if;
 return round(v,t.precision);
end $$;

insert into finance_g41.workspaces values
 ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'),('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb');
insert into finance_g41.programs values
 ('10000000-0000-4000-8000-000000000001','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'),
 ('20000000-0000-4000-8000-000000000001','bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb');
insert into finance_g41.offers values
 ('30000000-0000-4000-8000-000000000001','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','10000000-0000-4000-8000-000000000001');
insert into finance_g41.terms_versions(
 id,workspace_id,program_id,offer_id,version_no,status,effective_from,commission_type,commission_value,currency,basis,precision,
 minimum_basis_amount,maximum_commission_amount,adjustment_policy,created_by,approved_by,approved_at,evidence_digest
) values
 ('40000000-0000-4000-8000-000000000001','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','10000000-0000-4000-8000-000000000001',null,1,'approved','2027-01-01 00:00:00+00','percentage',12.5,'USD','sale_amount',2,100,50,'pro_rata','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb',now(),repeat('a',64)),
 ('40000000-0000-4000-8000-000000000002','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','10000000-0000-4000-8000-000000000001',null,2,'approved','2027-04-01 00:00:00+00','percentage',15,'USD','sale_amount',2,null,null,'manual_review','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb',now(),repeat('b',64)),
 ('40000000-0000-4000-8000-000000000003','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','10000000-0000-4000-8000-000000000001','30000000-0000-4000-8000-000000000001',1,'approved','2027-02-01 00:00:00+00','fixed',7.125,'USD','qualified_event',2,null,null,'full_on_any_adjustment','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb',now(),repeat('c',64)),
 ('40000000-0000-4000-8000-000000000004','bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb','20000000-0000-4000-8000-000000000001',null,1,'approved','2027-01-01 00:00:00+00','percentage',20,'EUR','sale_amount',2,null,null,'manual_review','bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa',now(),repeat('d',64));
do $$ begin
 if finance_g41.calculate('40000000-0000-4000-8000-000000000001',99,'USD')<>0 then raise exception 'minimum_threshold_failed'; end if;
 if finance_g41.calculate('40000000-0000-4000-8000-000000000001',100,'USD')<>12.5 then raise exception 'percentage_calc_failed'; end if;
 if finance_g41.calculate('40000000-0000-4000-8000-000000000001',1000,'USD')<>50 then raise exception 'maximum_cap_failed'; end if;
 if finance_g41.calculate('40000000-0000-4000-8000-000000000003',null,'USD')<>7.13 then raise exception 'half_up_rounding_failed'; end if;
 begin perform finance_g41.calculate('40000000-0000-4000-8000-000000000003',null,'EUR'); raise exception 'fixed_currency_mismatch_not_rejected'; exception when raise_exception then if sqlerrm<>'commission_currency_mismatch' then raise; end if; end;
 if finance_g41.resolve('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','10000000-0000-4000-8000-000000000001',null,'2027-03-31 00:00:00+00') is distinct from '40000000-0000-4000-8000-000000000001'::uuid then raise exception 'program_scope_before_future_version_failed'; end if;
 begin
  insert into finance_g41.terms_versions(id,workspace_id,program_id,version_no,status,effective_from,commission_type,commission_value,currency,basis,precision,adjustment_policy,created_by,approved_by,approved_at,evidence_digest)
  values('40000000-0000-4000-8000-000000000006','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','10000000-0000-4000-8000-000000000001',9,'approved','2026-01-01Z','fixed',1,'USD','qualified_event',2,'manual_review','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb',now(),repeat('f',64));
  raise exception 'retroactive_approval_not_rejected';
 exception when check_violation then null; end;
 if finance_g41.resolve('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','10000000-0000-4000-8000-000000000001',null,'2027-04-01 00:00:00+00') is distinct from '40000000-0000-4000-8000-000000000002'::uuid then raise exception 'future_effective_boundary_failed'; end if;
 if finance_g41.resolve('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','10000000-0000-4000-8000-000000000001','30000000-0000-4000-8000-000000000001','2027-03-01 00:00:00+00') is distinct from '40000000-0000-4000-8000-000000000003'::uuid then raise exception 'exact_offer_scope_failed'; end if;
 if finance_g41.resolve('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','10000000-0000-4000-8000-000000000001','30000000-0000-4000-8000-000000000001','2027-01-15 00:00:00+00') is not null then raise exception 'implicit_program_fallback_not_blocked'; end if;
 begin perform finance_g41.calculate('40000000-0000-4000-8000-000000000001',100,'EUR'); raise exception 'currency_mismatch_not_rejected'; exception when raise_exception then if sqlerrm<>'commission_currency_mismatch' then raise; end if; end;
 begin insert into finance_g41.terms_versions(id,workspace_id,program_id,version_no,status,effective_from,commission_type,commission_value,currency,basis,precision,adjustment_policy,created_by,approved_by,approved_at,evidence_digest)
 values('40000000-0000-4000-8000-000000000005','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','20000000-0000-4000-8000-000000000001',2,'approved','2027-05-01 00:00:00+00','fixed',1,'USD','qualified_event',2,'manual_review','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb',now(),repeat('e',64));
 raise exception 'cross_workspace_program_fk_not_rejected'; exception when foreign_key_violation then null; end;
end $$;
insert into finance_g41.revocations values
 ('50000000-0000-4000-8000-000000000001','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','40000000-0000-4000-8000-000000000002','2027-05-01 00:00:00+00','bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb','terms_expired');
do $$ begin
 if finance_g41.resolve('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','10000000-0000-4000-8000-000000000001',null,'2027-05-01 00:00:00+00') is not null then raise exception 'revoked_latest_must_not_fallback'; end if;
 begin update finance_g41.revocations set reason_code='mutated' where id='50000000-0000-4000-8000-000000000001'; raise exception 'revocation_mutation_allowed'; exception when check_violation then null; end;
end $$;
rollback;

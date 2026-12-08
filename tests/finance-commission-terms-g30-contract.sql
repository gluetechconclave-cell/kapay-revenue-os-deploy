-- G30 immutable effective-dated commission terms contract. Disposable PostgreSQL only.
begin;
create schema finance_g30;
create table finance_g30.workspaces(id uuid primary key);
create table finance_g30.programs(id uuid primary key,workspace_id uuid not null,unique(workspace_id,id));
create table finance_g30.offers(id uuid primary key,workspace_id uuid not null,unique(workspace_id,id));
create table finance_g30.terms_versions(
 id uuid primary key,workspace_id uuid not null,program_id uuid not null,offer_id uuid,version_no integer not null check(version_no>0),
 status text not null check(status in ('draft','approved')),effective_from timestamptz not null,
 commission_type text not null check(commission_type in ('fixed','percentage')),commission_value numeric(20,8) not null check(commission_value>=0),
 currency char(3) not null check(currency ~ '^[A-Z]{3}$'),basis text not null check(basis in ('sale_amount','qualified_event')),
 precision smallint not null check(precision between 0 and 4),created_by uuid not null,approved_by uuid,approved_at timestamptz,
 unique(workspace_id,id),foreign key(workspace_id,program_id) references finance_g30.programs(workspace_id,id),
 foreign key(workspace_id,offer_id) references finance_g30.offers(workspace_id,id),
 check((status='approved' and approved_by is not null and approved_at is not null) or status='draft')
);
create unique index terms_program_version_uq on finance_g30.terms_versions(workspace_id,program_id,version_no) where offer_id is null;
create unique index terms_offer_version_uq on finance_g30.terms_versions(workspace_id,program_id,offer_id,version_no) where offer_id is not null;
create unique index terms_program_effective_uq on finance_g30.terms_versions(workspace_id,program_id,effective_from) where offer_id is null;
create unique index terms_offer_effective_uq on finance_g30.terms_versions(workspace_id,program_id,offer_id,effective_from) where offer_id is not null;
create function finance_g30.guard_terms() returns trigger language plpgsql as $$
begin
 if tg_op='DELETE' then if old.status='approved' then raise exception 'approved_terms_immutable' using errcode='23514'; end if; return old; end if;
 if old.status='approved' then raise exception 'approved_terms_immutable' using errcode='23514'; end if;
 if new.status='approved' then
  if old.status<>'draft' or new.approved_by is null or new.approved_at is null or new.approved_by=new.created_by then
   raise exception 'independent_terms_approval_required' using errcode='23514';
  end if;
 end if;
 return new;
end $$;
create trigger terms_guard before update or delete on finance_g30.terms_versions for each row execute function finance_g30.guard_terms();
create table finance_g30.terms_revocations(
 id uuid primary key,workspace_id uuid not null,terms_version_id uuid not null,effective_at timestamptz not null,revoked_by uuid not null,reason_code text not null,
 unique(workspace_id,terms_version_id),foreign key(workspace_id,terms_version_id) references finance_g30.terms_versions(workspace_id,id)
);
create function finance_g30.guard_revocation() returns trigger language plpgsql as $$
declare v_effective timestamptz; v_status text;
begin
 if tg_op<>'INSERT' then raise exception 'terms_revocation_append_only' using errcode='23514'; end if;
 select effective_from,status into v_effective,v_status from finance_g30.terms_versions where workspace_id=new.workspace_id and id=new.terms_version_id;
 if not found or v_status<>'approved' or new.effective_at<v_effective or length(trim(new.reason_code))=0 then raise exception 'invalid_terms_revocation' using errcode='23514'; end if;
 return new;
end $$;
create trigger revocation_guard before insert or update or delete on finance_g30.terms_revocations for each row execute function finance_g30.guard_revocation();
create function finance_g30.resolve_terms(p_workspace uuid,p_program uuid,p_offer uuid,p_occurred timestamptz)
returns uuid language sql stable as $$
 with latest as (
  select t.id,t.workspace_id from finance_g30.terms_versions t
  where t.workspace_id=p_workspace and t.program_id=p_program and t.offer_id is not distinct from p_offer
   and t.status='approved' and t.effective_from<=p_occurred
  order by t.effective_from desc limit 1
 )
 select latest.id from latest
 where not exists(select 1 from finance_g30.terms_revocations r where r.workspace_id=latest.workspace_id and r.terms_version_id=latest.id and r.effective_at<=p_occurred)
$$;
insert into finance_g30.workspaces values ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'),('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb');
insert into finance_g30.programs values ('10000000-0000-4000-8000-000000000001','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'),('20000000-0000-4000-8000-000000000001','bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb');
insert into finance_g30.offers values ('30000000-0000-4000-8000-000000000001','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa');
insert into finance_g30.terms_versions(id,workspace_id,program_id,version_no,status,effective_from,commission_type,commission_value,currency,basis,precision,created_by)
 values ('40000000-0000-4000-8000-000000000001','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','10000000-0000-4000-8000-000000000001',1,'draft','2026-01-01T00:00:00Z','percentage',10,'USD','sale_amount',2,'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa');
update finance_g30.terms_versions set commission_value=12 where id='40000000-0000-4000-8000-000000000001';
update finance_g30.terms_versions set status='approved',approved_by='bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb',approved_at=now() where id='40000000-0000-4000-8000-000000000001';
insert into finance_g30.terms_versions(id,workspace_id,program_id,version_no,status,effective_from,commission_type,commission_value,currency,basis,precision,created_by)
 values ('40000000-0000-4000-8000-000000000002','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','10000000-0000-4000-8000-000000000001',2,'draft','2026-02-01T00:00:00Z','percentage',15,'USD','sale_amount',2,'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa');
update finance_g30.terms_versions set status='approved',approved_by='bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb',approved_at=now() where id='40000000-0000-4000-8000-000000000002';
insert into finance_g30.terms_versions(id,workspace_id,program_id,offer_id,version_no,status,effective_from,commission_type,commission_value,currency,basis,precision,created_by)
 values ('40000000-0000-4000-8000-000000000004','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','10000000-0000-4000-8000-000000000001','30000000-0000-4000-8000-000000000001',1,'draft','2026-01-15T00:00:00Z','fixed',2,'USD','qualified_event',2,'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa');
update finance_g30.terms_versions set status='approved',approved_by='bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb',approved_at=now() where id='40000000-0000-4000-8000-000000000004';
do $$ begin
 if finance_g30.resolve_terms('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','10000000-0000-4000-8000-000000000001',null,'2026-01-31T23:59:59Z') IS DISTINCT FROM '40000000-0000-4000-8000-000000000001'::uuid then raise exception 'prior_version_resolution_failed'; end if;
 if finance_g30.resolve_terms('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','10000000-0000-4000-8000-000000000001',null,'2026-02-01T00:00:00Z') IS DISTINCT FROM '40000000-0000-4000-8000-000000000002'::uuid then raise exception 'new_version_boundary_failed'; end if;
 if finance_g30.resolve_terms('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','10000000-0000-4000-8000-000000000001','30000000-0000-4000-8000-000000000001','2026-01-20T00:00:00Z') IS DISTINCT FROM '40000000-0000-4000-8000-000000000004'::uuid then raise exception 'offer_scope_resolution_failed'; end if;
 begin update finance_g30.terms_versions set commission_value=99 where id='40000000-0000-4000-8000-000000000002'; raise exception 'approved_terms_mutation_not_rejected'; exception when check_violation then null; end;
 begin delete from finance_g30.terms_versions where id='40000000-0000-4000-8000-000000000002'; raise exception 'approved_terms_delete_not_rejected'; exception when check_violation then null; end;
 begin insert into finance_g30.terms_versions(id,workspace_id,program_id,version_no,status,effective_from,commission_type,commission_value,currency,basis,precision,created_by)
 values ('40000000-0000-4000-8000-000000000005','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','20000000-0000-4000-8000-000000000001',1,'draft','2026-01-01T00:00:00Z','fixed',1,'USD','qualified_event',2,'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa');
 raise exception 'cross_workspace_program_reference_not_rejected'; exception when foreign_key_violation then null; end;
 begin insert into finance_g30.terms_versions(id,workspace_id,program_id,version_no,status,effective_from,commission_type,commission_value,currency,basis,precision,created_by,approved_by,approved_at)
 values ('40000000-0000-4000-8000-000000000003','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','10000000-0000-4000-8000-000000000001',3,'approved','2026-02-01T00:00:00Z','fixed',1,'USD','qualified_event',2,'aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb',now());
 raise exception 'duplicate_effective_start_not_rejected'; exception when unique_violation then null; end;
end $$;
insert into finance_g30.terms_revocations values ('50000000-0000-4000-8000-000000000001','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','40000000-0000-4000-8000-000000000002','2026-03-01T00:00:00Z','bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb','terms_ended');
do $$ begin
 if finance_g30.resolve_terms('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','10000000-0000-4000-8000-000000000001',null,'2026-02-28T23:59:59Z') IS DISTINCT FROM '40000000-0000-4000-8000-000000000002'::uuid then raise exception 'historical_resolution_after_revocation_failed'; end if;
 if finance_g30.resolve_terms('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','10000000-0000-4000-8000-000000000001',null,'2026-03-01T00:00:00Z') is not null then raise exception 'revocation_boundary_failed'; end if;
 begin update finance_g30.terms_revocations set reason_code='changed' where id='50000000-0000-4000-8000-000000000001'; raise exception 'revocation_mutation_not_rejected'; exception when check_violation then null; end;
 begin insert into finance_g30.terms_revocations values ('50000000-0000-4000-8000-000000000002','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','40000000-0000-4000-8000-000000000001','2025-12-31T23:59:59Z','bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb','too_early'); raise exception 'pre_effective_revocation_not_rejected'; exception when check_violation then null; end;
end $$;
rollback;
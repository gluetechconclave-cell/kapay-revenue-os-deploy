-- G28 finance relationship contract.
-- Disposable PostgreSQL only. All objects are rolled back.
begin;
create schema finance_g28;
create table finance_g28.workspaces(id uuid primary key);
create table finance_g28.conversions(id uuid primary key, workspace_id uuid not null references finance_g28.workspaces(id), currency char(3) not null check(currency ~ '^[A-Z]{3}$'), unique(workspace_id,id));
create table finance_g28.commissions(id uuid primary key, workspace_id uuid not null, conversion_id uuid not null, currency char(3) not null check(currency ~ '^[A-Z]{3}$'), original_amount numeric(20,4) not null check(original_amount>=0), unique(workspace_id,id), unique(workspace_id,conversion_id), foreign key(workspace_id,conversion_id) references finance_g28.conversions(workspace_id,id));
create table finance_g28.payouts(id uuid primary key, workspace_id uuid not null references finance_g28.workspaces(id), currency char(3) not null check(currency ~ '^[A-Z]{3}$'), status text not null check(status in ('draft','approved','processing','paid','failed','cancelled')), unique(workspace_id,id));
create table finance_g28.commission_adjustments(id uuid primary key, workspace_id uuid not null, commission_id uuid not null, adjustment_type text not null check(adjustment_type in ('reversal','refund','correction')), amount_delta numeric(20,4) not null check(amount_delta<>0), currency char(3) not null check(currency ~ '^[A-Z]{3}$'), reason_code text not null, created_at timestamptz not null default now(), unique(workspace_id,id), foreign key(workspace_id,commission_id) references finance_g28.commissions(workspace_id,id));
create table finance_g28.payout_allocations(id uuid primary key, workspace_id uuid not null, payout_id uuid not null, commission_id uuid not null, amount numeric(20,4) not null check(amount>0), currency char(3) not null check(currency ~ '^[A-Z]{3}$'), created_at timestamptz not null default now(), foreign key(workspace_id,payout_id) references finance_g28.payouts(workspace_id,id), foreign key(workspace_id,commission_id) references finance_g28.commissions(workspace_id,id));
create function finance_g28.guard_allocation() returns trigger language plpgsql as $$
declare p_currency char(3); c_currency char(3); payable numeric(20,4); allocated numeric(20,4);
begin
 select currency into p_currency from finance_g28.payouts where workspace_id=new.workspace_id and id=new.payout_id for update;
 if not found then raise exception 'payout_workspace_mismatch' using errcode='23503'; end if;
 select currency, original_amount + coalesce((select sum(a.amount_delta) from finance_g28.commission_adjustments a where a.workspace_id=c.workspace_id and a.commission_id=c.id),0)
 into c_currency,payable from finance_g28.commissions c where workspace_id=new.workspace_id and id=new.commission_id for update;
 if not found then raise exception 'commission_workspace_mismatch' using errcode='23503'; end if;
 if p_currency<>new.currency or c_currency<>new.currency then raise exception 'payout_currency_mismatch' using errcode='23514'; end if;
 if payable<0 then raise exception 'commission_payable_negative' using errcode='23514'; end if;
 select coalesce(sum(amount),0) into allocated from finance_g28.payout_allocations where workspace_id=new.workspace_id and commission_id=new.commission_id;
 if allocated+new.amount>payable then raise exception 'commission_overallocated' using errcode='23514'; end if;
 return new;
end $$;
create trigger payout_allocation_guard before insert on finance_g28.payout_allocations for each row execute function finance_g28.guard_allocation();
create function finance_g28.prevent_financial_mutation() returns trigger language plpgsql as $$ begin raise exception 'financial_history_is_append_only' using errcode='23514'; end $$;
create trigger commission_adjustments_immutable before update or delete on finance_g28.commission_adjustments for each row execute function finance_g28.prevent_financial_mutation();
create trigger payout_allocations_immutable before update or delete on finance_g28.payout_allocations for each row execute function finance_g28.prevent_financial_mutation();
insert into finance_g28.workspaces values ('aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa'),('bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb');
insert into finance_g28.conversions values ('10000000-0000-4000-8000-000000000001','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','USD'),('20000000-0000-4000-8000-000000000001','bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb','USD');
insert into finance_g28.conversions values ('30000000-0000-4000-8000-000000000001','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','USD');
insert into finance_g28.commissions values ('30000000-0000-4000-8000-000000000001','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','10000000-0000-4000-8000-000000000001','USD',100),('40000000-0000-4000-8000-000000000001','bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb','20000000-0000-4000-8000-000000000001','USD',50),('50000000-0000-4000-8000-000000000001','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','30000000-0000-4000-8000-000000000001','USD',25);
insert into finance_g28.payouts values ('50000000-0000-4000-8000-000000000001','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','USD','draft'),('60000000-0000-4000-8000-000000000001','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','USD','draft'),('70000000-0000-4000-8000-000000000001','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','EUR','draft');
insert into finance_g28.payout_allocations values ('80000000-0000-4000-8000-000000000001','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','50000000-0000-4000-8000-000000000001','30000000-0000-4000-8000-000000000001',40,'USD',now()),('80000000-0000-4000-8000-000000000002','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','60000000-0000-4000-8000-000000000001','30000000-0000-4000-8000-000000000001',60,'USD',now()),
('80000000-0000-4000-8000-000000000008','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','50000000-0000-4000-8000-000000000001','50000000-0000-4000-8000-000000000001',25,'USD',now());
do $$ begin
 if (select sum(amount) from finance_g28.payout_allocations where commission_id='30000000-0000-4000-8000-000000000001')<>100 then raise exception 'partial_payout_allocation_failed'; end if;
 if (select sum(amount) from finance_g28.payout_allocations where payout_id='50000000-0000-4000-8000-000000000001')<>65 then raise exception 'payout_aggregation_failed'; end if;
 begin insert into finance_g28.payout_allocations values ('80000000-0000-4000-8000-000000000003','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','50000000-0000-4000-8000-000000000001','30000000-0000-4000-8000-000000000001',1,'USD',now()); raise exception 'overpayment_not_rejected'; exception when check_violation then null; end;
 begin insert into finance_g28.payout_allocations values ('80000000-0000-4000-8000-000000000004','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','70000000-0000-4000-8000-000000000001','30000000-0000-4000-8000-000000000001',1,'USD',now()); raise exception 'currency_mismatch_not_rejected'; exception when check_violation then null; end;
 begin insert into finance_g28.payout_allocations values ('80000000-0000-4000-8000-000000000005','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','50000000-0000-4000-8000-000000000001','40000000-0000-4000-8000-000000000001',1,'USD',now()); raise exception 'cross_workspace_commission_not_rejected'; exception when foreign_key_violation then null; end;
 begin insert into finance_g28.payout_allocations values ('80000000-0000-4000-8000-000000000006','bbbbbbbb-bbbb-4bbb-8bbb-bbbbbbbbbbbb','50000000-0000-4000-8000-000000000001','40000000-0000-4000-8000-000000000001',1,'USD',now()); raise exception 'cross_workspace_payout_not_rejected'; exception when foreign_key_violation then null; end;
end $$;
insert into finance_g28.commission_adjustments(id,workspace_id,commission_id,adjustment_type,amount_delta,currency,reason_code) values ('90000000-0000-4000-8000-000000000001','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','30000000-0000-4000-8000-000000000001','refund',-10,'USD','provider_refund');
do $$ begin
 begin insert into finance_g28.payout_allocations values ('80000000-0000-4000-8000-000000000007','aaaaaaaa-aaaa-4aaa-8aaa-aaaaaaaaaaaa','50000000-0000-4000-8000-000000000001','30000000-0000-4000-8000-000000000001',1,'USD',now()); raise exception 'adjusted_overpayment_not_rejected'; exception when check_violation then null; end;
 begin update finance_g28.commission_adjustments set amount_delta=-20 where id='90000000-0000-4000-8000-000000000001'; raise exception 'adjustment_mutation_not_rejected'; exception when check_violation then null; end;
end $$;
rollback;
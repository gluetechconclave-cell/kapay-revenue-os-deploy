-- KAPAY Rewardful ledger integrity guards — review draft only.
-- Apply only after REWARDFUL-LEDGER-TARGET-DRAFT.sql in disposable PostgreSQL.
-- Not a Supabase migration. Never apply to Production.

create table if not exists private.affiliate_sale_adjustments (
  id uuid primary key default gen_random_uuid(),
  sale_id uuid not null references private.affiliate_provider_sales(id) on delete restrict,
  provider_id text not null,
  provider_adjustment_id text not null,
  adjustment_type text not null check (adjustment_type in ('refund','reversal','correction')),
  amount_minor bigint not null check (amount_minor > 0),
  currency text not null check (currency ~ '^[A-Z]{3}$'),
  minor_unit_scale smallint not null check (minor_unit_scale between 0 and 6),
  source_event_id text not null,
  effective_at timestamptz,
  created_at timestamptz not null default now(),
  constraint affiliate_sale_adjustments_provider_uidx
    unique(provider_id,provider_adjustment_id)
);

create index if not exists affiliate_sale_adjustments_sale_idx
  on private.affiliate_sale_adjustments(sale_id);

alter table private.affiliate_sale_adjustments enable row level security;
alter table private.affiliate_sale_adjustments force row level security;
revoke all on table private.affiliate_sale_adjustments from public,anon,authenticated;
grant select,insert,update on table private.affiliate_sale_adjustments to service_role;

create or replace function private.enforce_rewardful_referral_click_lineage()
returns trigger
language plpgsql
set search_path = pg_catalog, public, private
as $$
declare v_workspace uuid; v_direction uuid;
begin
  select c.workspace_id,c.direction_id into v_workspace,v_direction
  from public.affiliate_clicks c
  where c.id=new.click_id
  for key share;

  if not found then raise exception 'rewardful_click_not_found'; end if;
  if new.workspace_id is distinct from v_workspace
     or new.direction_id is distinct from v_direction then
    raise exception 'rewardful_referral_click_lineage_mismatch';
  end if;
  return new;
end
$$;

create or replace function private.enforce_rewardful_sale_click_lineage()
returns trigger
language plpgsql
set search_path = pg_catalog, public, private
as $$
declare v_workspace uuid; v_direction uuid; v_ref_click uuid;
begin
  if new.click_id is null then
    if new.referral_attribution_id is not null then
      raise exception 'rewardful_sale_referral_requires_click';
    end if;
    return new;
  end if;

  select c.workspace_id,c.direction_id into v_workspace,v_direction
  from public.affiliate_clicks c
  where c.id=new.click_id
  for key share;

  if not found then raise exception 'rewardful_click_not_found'; end if;
  if new.workspace_id is distinct from v_workspace
     or new.direction_id is distinct from v_direction then
    raise exception 'rewardful_sale_click_lineage_mismatch';
  end if;

  if new.referral_attribution_id is not null then
    select a.click_id into v_ref_click
    from private.affiliate_provider_referral_attributions a
    where a.id=new.referral_attribution_id
      and a.workspace_id=new.workspace_id
      and a.direction_id=new.direction_id
      and a.verification_state='verified'
    for key share;
    if not found or v_ref_click is distinct from new.click_id then
      raise exception 'rewardful_sale_referral_lineage_mismatch';
    end if;
  end if;
  return new;
end
$$;

create or replace function private.reject_rewardful_adjustment_mutation()
returns trigger
language plpgsql
as $$
begin
  raise exception 'rewardful_adjustments_are_append_only';
end
$$;

create or replace function private.guard_rewardful_sale_adjustment()
returns trigger
language plpgsql
set search_path = pg_catalog, public, private
as $$
declare v_amount bigint; v_currency text; v_scale smallint; v_total numeric;
begin
  -- Serialize every adjustment for this sale on the parent sale row.
  select s.amount_minor,s.currency,s.minor_unit_scale
    into v_amount,v_currency,v_scale
  from private.affiliate_provider_sales s
  where s.id=new.sale_id
  for update;

  if not found then raise exception 'rewardful_sale_not_found'; end if;
  if new.currency is distinct from v_currency
     or new.minor_unit_scale is distinct from v_scale then
    raise exception 'rewardful_sale_adjustment_currency_mismatch';
  end if;
  if new.provider_id is distinct from (
    select s.provider_id from private.affiliate_provider_sales s where s.id=new.sale_id
  ) then
    raise exception 'rewardful_sale_adjustment_provider_mismatch';
  end if;

  select coalesce(sum(a.amount_minor),0)::numeric + new.amount_minor::numeric
    into v_total
  from private.affiliate_sale_adjustments a
  where a.sale_id=new.sale_id
    and a.adjustment_type in ('refund','reversal');

  if new.adjustment_type in ('refund','reversal') and v_total > v_amount::numeric then
    raise exception 'rewardful_cumulative_sale_refund_exceeds_sale';
  end if;
  return new;
end
$$;

create or replace function private.refresh_rewardful_sale_refund_snapshot()
returns trigger
language plpgsql
set search_path = pg_catalog, public, private
as $$
begin
  update private.affiliate_provider_sales s
  set refund_amount_minor = coalesce((
        select sum(a.amount_minor)
        from private.affiliate_sale_adjustments a
        where a.sale_id=new.sale_id
          and a.adjustment_type in ('refund','reversal')
      ),0)::bigint,
      updated_at=now()
  where s.id=new.sale_id;
  return new;
end
$$;

create or replace function private.guard_rewardful_commission_adjustment()
returns trigger
language plpgsql
set search_path = pg_catalog, public, private
as $$
declare v_amount bigint; v_currency text; v_scale smallint; v_provider text; v_total numeric;
begin
  -- Lock commission row so concurrent adjustments serialize for this commission.
  select c.amount_minor,c.currency,c.minor_unit_scale,c.provider_id
    into v_amount,v_currency,v_scale,v_provider
  from private.affiliate_provider_commissions c
  where c.id=new.commission_id
  for update;

  if not found then raise exception 'rewardful_commission_not_found'; end if;
  if new.currency is distinct from v_currency
     or new.minor_unit_scale is distinct from v_scale then
    raise exception 'rewardful_commission_adjustment_currency_mismatch';
  end if;
  if new.provider_id is distinct from v_provider then
    raise exception 'rewardful_commission_adjustment_provider_mismatch';
  end if;

  select coalesce(sum(a.amount_minor),0)::numeric + new.amount_minor::numeric
    into v_total
  from private.affiliate_commission_adjustments a
  where a.commission_id=new.commission_id;

  if v_total > v_amount::numeric then
    raise exception 'rewardful_cumulative_commission_adjustment_exceeds_commission';
  end if;
  return new;
end
$$;

drop trigger if exists trg_rewardful_referral_click_lineage
  on private.affiliate_provider_referral_attributions;
create trigger trg_rewardful_referral_click_lineage
before insert or update of click_id,workspace_id,direction_id
on private.affiliate_provider_referral_attributions
for each row execute function private.enforce_rewardful_referral_click_lineage();

drop trigger if exists trg_rewardful_sale_click_lineage
  on private.affiliate_provider_sales;
create trigger trg_rewardful_sale_click_lineage
before insert or update of click_id,workspace_id,direction_id,referral_attribution_id
on private.affiliate_provider_sales
for each row execute function private.enforce_rewardful_sale_click_lineage();

drop trigger if exists trg_rewardful_sale_adjustment_guard
  on private.affiliate_sale_adjustments;
create trigger trg_rewardful_sale_adjustment_guard
before insert on private.affiliate_sale_adjustments
for each row execute function private.guard_rewardful_sale_adjustment();

drop trigger if exists trg_rewardful_sale_adjustment_snapshot
  on private.affiliate_sale_adjustments;
create trigger trg_rewardful_sale_adjustment_snapshot
after insert on private.affiliate_sale_adjustments
for each row execute function private.refresh_rewardful_sale_refund_snapshot();

drop trigger if exists trg_rewardful_commission_adjustment_guard
  on private.affiliate_commission_adjustments;
create trigger trg_rewardful_commission_adjustment_guard
before insert on private.affiliate_commission_adjustments
for each row execute function private.guard_rewardful_commission_adjustment();

drop trigger if exists trg_rewardful_sale_adjustment_immutable
  on private.affiliate_sale_adjustments;
create trigger trg_rewardful_sale_adjustment_immutable
before update or delete on private.affiliate_sale_adjustments
for each row execute function private.reject_rewardful_adjustment_mutation();

drop trigger if exists trg_rewardful_commission_adjustment_immutable
  on private.affiliate_commission_adjustments;
create trigger trg_rewardful_commission_adjustment_immutable
before update or delete on private.affiliate_commission_adjustments
for each row execute function private.reject_rewardful_adjustment_mutation();

-- Restrict direct execution of integrity functions to server-side role.
revoke all on function private.enforce_rewardful_referral_click_lineage() from public,anon,authenticated;
revoke all on function private.enforce_rewardful_sale_click_lineage() from public,anon,authenticated;
revoke all on function private.reject_rewardful_adjustment_mutation() from public,anon,authenticated;
revoke all on function private.guard_rewardful_sale_adjustment() from public,anon,authenticated;
revoke all on function private.refresh_rewardful_sale_refund_snapshot() from public,anon,authenticated;
revoke all on function private.guard_rewardful_commission_adjustment() from public,anon,authenticated;


-- Financial bases are immutable after first ingestion. Later corrections must be
-- represented as append-only adjustment rows, not by rewriting original facts.
create or replace function private.guard_rewardful_sale_financial_basis()
returns trigger
language plpgsql
set search_path = pg_catalog, public, private
as $$
declare v_ledger_refund numeric;
begin
  if new.provider_id is distinct from old.provider_id
     or new.provider_sale_id is distinct from old.provider_sale_id
     or new.amount_minor is distinct from old.amount_minor
     or new.currency is distinct from old.currency
     or new.minor_unit_scale is distinct from old.minor_unit_scale then
    raise exception 'rewardful_sale_financial_basis_immutable';
  end if;

  select coalesce(sum(a.amount_minor),0)::numeric into v_ledger_refund
  from private.affiliate_sale_adjustments a
  where a.sale_id=old.id
    and a.adjustment_type in ('refund','reversal');

  if new.refund_amount_minor::numeric is distinct from v_ledger_refund then
    raise exception 'rewardful_sale_refund_snapshot_mismatch';
  end if;
  return new;
end
$$;

create or replace function private.guard_rewardful_commission_financial_basis()
returns trigger
language plpgsql
set search_path = pg_catalog, public, private
as $$
begin
  if new.provider_id is distinct from old.provider_id
     or new.provider_commission_id is distinct from old.provider_commission_id
     or new.amount_minor is distinct from old.amount_minor
     or new.currency is distinct from old.currency
     or new.minor_unit_scale is distinct from old.minor_unit_scale
     or new.sale_id is distinct from old.sale_id then
    raise exception 'rewardful_commission_financial_basis_immutable';
  end if;
  return new;
end
$$;

drop trigger if exists trg_rewardful_sale_financial_basis
  on private.affiliate_provider_sales;
create trigger trg_rewardful_sale_financial_basis
before update on private.affiliate_provider_sales
for each row execute function private.guard_rewardful_sale_financial_basis();

drop trigger if exists trg_rewardful_commission_financial_basis
  on private.affiliate_provider_commissions;
create trigger trg_rewardful_commission_financial_basis
before update on private.affiliate_provider_commissions
for each row execute function private.guard_rewardful_commission_financial_basis();

revoke all on function private.guard_rewardful_sale_financial_basis() from public,anon,authenticated;
revoke all on function private.guard_rewardful_commission_financial_basis() from public,anon,authenticated;

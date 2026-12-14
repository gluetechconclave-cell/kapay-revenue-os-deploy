-- Rewardful provider lifecycle reconciliation — review draft only.
-- Apply after target ledger, integrity guards, conflict ledger and atomic RPC
-- in disposable PostgreSQL 17 only. NOT a Supabase migration.
-- Merchant payload semantics and event mapping must be verified before use.

alter table private.affiliate_provider_sales
  add column if not exists provider_event_created_at timestamptz,
  add column if not exists provider_event_id text;
alter table private.affiliate_provider_commissions
  add column if not exists provider_event_created_at timestamptz,
  add column if not exists provider_event_id text;

create or replace function private.reconcile_rewardful_provider_lifecycle_v1(
  p_object_kind text,
  p_provider_object_id text,
  p_provider_state text,
  p_provider_deleted boolean,
  p_paid_at timestamptz,
  p_provider_updated_at timestamptz,
  p_event_created_at timestamptz,
  p_event_id text
)
returns text
language plpgsql
security invoker
set search_path = pg_catalog, public, private
as $$
declare
  v_sale private.affiliate_provider_sales%rowtype;
  v_commission private.affiliate_provider_commissions%rowtype;
  v_old_updated timestamptz;
  v_old_event_created timestamptz;
  v_old_event_id text;
  v_old_state text;
  v_old_deleted boolean;
  v_old_paid_at timestamptz;
  v_cmp integer;
  v_new_deleted boolean;
begin
  if p_object_kind is null or p_object_kind not in ('sale','commission')
     or p_provider_object_id is null
     or length(p_provider_object_id) not between 1 and 180
     or p_provider_state is null or length(p_provider_state) not between 1 and 120
     or p_provider_deleted is null
     or (p_object_kind='sale' and p_paid_at is not null)
     or p_event_id is null or length(p_event_id) not between 1 and 180 then
    raise exception 'rewardful_lifecycle_invalid_input';
  end if;

  if p_object_kind='commission' then
    if p_provider_state not in ('pending','due','paid','voided') then
      raise exception 'rewardful_lifecycle_unsupported_commission_state';
    end if;
    if p_provider_state='paid' and p_paid_at is null then
      raise exception 'rewardful_lifecycle_paid_at_required';
    end if;
    if p_provider_state<>'paid' and p_paid_at is not null then
      raise exception 'rewardful_lifecycle_unexpected_paid_at';
    end if;

    select * into v_commission
    from private.affiliate_provider_commissions
    where provider_id='rewardful'
      and provider_commission_id=p_provider_object_id
    for update;
    if not found then return 'not_found'; end if;

    v_old_updated:=v_commission.provider_updated_at;
    v_old_event_created:=v_commission.provider_event_created_at;
    v_old_event_id:=v_commission.provider_event_id;
    v_old_state:=v_commission.provider_state;
    v_old_deleted:=v_commission.provider_deleted;
    v_old_paid_at:=v_commission.paid_at;
  else
    select * into v_sale
    from private.affiliate_provider_sales
    where provider_id='rewardful'
      and provider_sale_id=p_provider_object_id
    for update;
    if not found then return 'not_found'; end if;

    v_old_updated:=v_sale.provider_updated_at;
    v_old_event_created:=v_sale.provider_event_created_at;
    v_old_event_id:=v_sale.provider_event_id;
    v_old_state:=v_sale.provider_state;
    v_old_deleted:=v_sale.provider_deleted;
    v_old_paid_at:=null;
  end if;

  if v_old_deleted and not p_provider_deleted then
    return 'quarantined_tombstone_restore';
  end if;

  -- Missing provider ordering timestamps cannot be repaired with local receipt time.
  -- Return a quarantine outcome so the caller can commit the durable receipt.
  if p_provider_updated_at is null or p_event_created_at is null then
    return 'quarantined_missing_watermark';
  end if;

  -- Compare the provider object timestamp first, then envelope event time,
  -- then bytewise event ID for deterministic convergence.
  if v_old_updated is not null then
    if p_provider_updated_at < v_old_updated then return 'stale_ignored'; end if;
    if p_provider_updated_at = v_old_updated then
      if v_old_event_created is null or v_old_event_id is null then
        return 'quarantined_missing_watermark';
      end if;
      if p_event_created_at < v_old_event_created then return 'stale_ignored'; end if;
      if p_event_created_at = v_old_event_created then
        v_cmp:=case
          when p_event_id collate "C" < v_old_event_id collate "C" then -1
          when p_event_id collate "C" > v_old_event_id collate "C" then 1
          else 0
        end;
        if v_cmp < 0 then return 'stale_ignored'; end if;
        if v_cmp = 0 then
          if p_provider_state is distinct from v_old_state
             or p_provider_deleted is distinct from v_old_deleted
             or p_paid_at is distinct from v_old_paid_at then
            return 'quarantined_same_watermark_conflict';
          end if;
          return 'unchanged';
        end if;
      end if;
    end if;
  end if;

  v_new_deleted:=coalesce(v_old_deleted,false) or p_provider_deleted;

  if p_object_kind='commission' then
    update private.affiliate_provider_commissions
    set provider_state=p_provider_state,
        provider_deleted=v_new_deleted,
        paid_at=p_paid_at,
        provider_updated_at=p_provider_updated_at,
        provider_event_created_at=p_event_created_at,
        provider_event_id=p_event_id,
        updated_at=now()
    where id=v_commission.id;
  else
    update private.affiliate_provider_sales
    set provider_state=p_provider_state,
        provider_deleted=v_new_deleted,
        provider_updated_at=p_provider_updated_at,
        provider_event_created_at=p_event_created_at,
        provider_event_id=p_event_id,
        updated_at=now()
    where id=v_sale.id;
  end if;

  return 'applied';
end
$$;

revoke all on function private.reconcile_rewardful_provider_lifecycle_v1(
  text,text,text,boolean,timestamptz,timestamptz,timestamptz,text
) from public,anon,authenticated;
grant execute on function private.reconcile_rewardful_provider_lifecycle_v1(
  text,text,text,boolean,timestamptz,timestamptz,timestamptz,text
) to service_role;

-- This RPC is not yet wired into ingest_rewardful_event_v1. The future adapter
-- must invoke both receipt ingestion and lifecycle reconciliation in one DB
-- transaction after exact provider event/payload mapping has been confirmed.

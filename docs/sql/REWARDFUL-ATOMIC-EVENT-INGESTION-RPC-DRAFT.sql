-- KAPAY Rewardful normalized event ingestion RPC — review draft only.
-- Depends on REWARDFUL-LEDGER-TARGET-DRAFT.sql,
-- REWARDFUL-LEDGER-INTEGRITY-GUARDS-DRAFT.sql and
-- REWARDFUL-EVENT-CONFLICTS-DRAFT.sql.
-- NOT a migration. Test only in disposable PostgreSQL; never apply to Production.
--
-- The edge adapter must verify the raw-body HMAC before calling this function.
-- This RPC accepts normalized data only; it never accepts tenant IDs or click IDs.
-- Event "kind" values below are KAPAY adapter vocabulary, NOT claimed Rewardful
-- webhook event names. Mapping to official provider event names remains a gate.

create or replace function private.ingest_rewardful_event_v1(
  p_provider_event_id text,
  p_provider_request_id text,
  p_event_type text,
  p_payload_sha256 bytea,
  p_normalized_event jsonb
)
returns table(outcome text, receipt_id uuid, outcome_code text)
language plpgsql
security invoker
set search_path = pg_catalog, public, private
as $$
declare
  v_receipt private.affiliate_provider_event_receipts_v2%rowtype;
  v_receipt_id uuid;
  v_inserted integer;
  v_kind text;
  v_sale_id uuid;
  v_commission_id uuid;
  v_adjustment_id uuid;
  v_existing_sale_adjustment private.affiliate_sale_adjustments%rowtype;
  v_existing_commission_adjustment private.affiliate_commission_adjustments%rowtype;
  v_attribution private.affiliate_provider_referral_attributions%rowtype;
  v_sale private.affiliate_provider_sales%rowtype;
  v_commission private.affiliate_provider_commissions%rowtype;
  v_item jsonb;
  v_count integer := 0;
  v_provider text := 'rewardful';
  v_amount bigint;
  v_currency text;
  v_scale smallint;
begin
  if p_provider_event_id is null or length(p_provider_event_id) not between 1 and 180
     or p_event_type is null or length(p_event_type) not between 1 and 120
     or p_payload_sha256 is null or octet_length(p_payload_sha256) <> 32
     or p_normalized_event is null or jsonb_typeof(p_normalized_event) <> 'object' then
    raise exception 'rewardful_ingest_invalid_envelope';
  end if;

  if p_provider_request_id is not null and length(p_provider_request_id) > 180 then
    raise exception 'rewardful_ingest_invalid_request_id';
  end if;

  -- A strict allowlist of KAPAY-normalized kinds. The edge adapter maps exact
  -- provider event names only after official docs + merchant test payload review.
  v_kind := p_normalized_event->>'kind';
  if v_kind is null or v_kind not in ('sale','sale_adjustment','commission_adjustment') then
    raise exception 'rewardful_ingest_unsupported_normalized_kind';
  end if;

  insert into private.affiliate_provider_event_receipts_v2(
    provider_id,provider_event_id,provider_request_id,event_type,payload_sha256
  ) values (
    v_provider,p_provider_event_id,p_provider_request_id,p_event_type,p_payload_sha256
  )
  on conflict(provider_id,provider_event_id) do nothing
  returning id into v_receipt_id;

  if v_receipt_id is null then
    select * into v_receipt
    from private.affiliate_provider_event_receipts_v2
    where provider_id=v_provider and provider_event_id=p_provider_event_id
    for update;

    if v_receipt.payload_sha256 = p_payload_sha256 then
      return query select 'duplicate'::text,v_receipt.id,
        coalesce(v_receipt.outcome_code,'already_seen')::text;
      return;
    end if;

    insert into private.affiliate_provider_event_conflicts(
      provider_id,provider_event_id,provider_request_id,event_type,
      original_payload_sha256,conflicting_payload_sha256
    ) values (
      v_provider,p_provider_event_id,p_provider_request_id,p_event_type,
      v_receipt.payload_sha256,p_payload_sha256
    ) on conflict(provider_id,provider_event_id,conflicting_payload_sha256) do nothing;

    return query select 'conflict'::text,v_receipt.id,'event_digest_mismatch'::text;
    return;
  end if;

  -- Resolve verified referral from a previously captured first-party binding.
  -- Never accept click_id/workspace_id/direction_id from normalized webhook data.
  if v_kind='sale' then
    if (p_normalized_event - array[
      'kind','provider_sale_id','provider_referral_id','amount_minor',
      'currency','minor_unit_scale','provider_state','occurred_at',
      'provider_updated_at','commissions'
    ]) <> '{}'::jsonb then
      raise exception 'rewardful_sale_unknown_normalized_fields';
    end if;

    if p_normalized_event ? 'commissions'
       and jsonb_typeof(p_normalized_event->'commissions') <> 'array' then
      raise exception 'rewardful_sale_invalid_commissions';
    end if;
    if jsonb_array_length(coalesce(p_normalized_event->'commissions','[]'::jsonb)) > 100 then
      raise exception 'rewardful_sale_invalid_commissions';
    end if;

    if nullif(p_normalized_event->>'provider_sale_id','') is null
       or length(p_normalized_event->>'provider_sale_id') > 180
       or p_normalized_event->>'amount_minor' is null
       or (p_normalized_event->>'amount_minor') !~ '^[0-9]{1,18}
      raise exception 'rewardful_sale_invalid_financial_fields';
    end if;

    v_amount := (p_normalized_event->>'amount_minor')::bigint;
    v_currency := p_normalized_event->>'currency';
    v_scale := (p_normalized_event->>'minor_unit_scale')::smallint;

    select * into v_attribution
    from private.affiliate_provider_referral_attributions a
    where a.provider_id=v_provider
      and a.provider_referral_id=p_normalized_event->>'provider_referral_id'
      and a.verification_state='verified'
    for key share;

    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='verified_referral_mapping_missing',
          processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,
        'verified_referral_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_provider_sales(
      provider_id,provider_sale_id,referral_attribution_id,click_id,
      workspace_id,direction_id,amount_minor,currency,minor_unit_scale,
      provider_state,occurred_at,provider_updated_at
    ) values (
      v_provider,p_normalized_event->>'provider_sale_id',v_attribution.id,
      v_attribution.click_id,v_attribution.workspace_id,v_attribution.direction_id,
      v_amount,v_currency,v_scale,p_normalized_event->>'provider_state',
      nullif(p_normalized_event->>'occurred_at','')::timestamptz,
      nullif(p_normalized_event->>'provider_updated_at','')::timestamptz
    )
    on conflict(provider_id,provider_sale_id) do nothing
    returning id into v_sale_id;

    if v_sale_id is null then
      select * into v_sale from private.affiliate_provider_sales s
      where s.provider_id=v_provider
        and s.provider_sale_id=p_normalized_event->>'provider_sale_id'
      for update;
      if v_sale.amount_minor<>v_amount or v_sale.currency<>v_currency
         or v_sale.minor_unit_scale<>v_scale
         or v_sale.referral_attribution_id<>v_attribution.id then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='sale_financial_basis_or_attribution_conflict',
            processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,
          'sale_financial_basis_or_attribution_conflict'::text;
        return;
      end if;
      v_sale_id:=v_sale.id;
    end if;

    for v_item in select value from jsonb_array_elements(
      coalesce(p_normalized_event->'commissions','[]'::jsonb)
    )
    loop
      v_count:=v_count+1;
      if jsonb_typeof(v_item)<>'object'
         or (v_item - array['provider_commission_id','amount_minor','currency',
                           'minor_unit_scale','provider_state'])<>'{}'::jsonb
         or nullif(v_item->>'provider_commission_id','') is null
         or length(v_item->>'provider_commission_id')>180
         or v_item->>'amount_minor' is null
         or (v_item->>'amount_minor') !~ '^[0-9]{1,18}
        raise exception 'rewardful_commission_invalid_normalized_fields';
      end if;

      insert into private.affiliate_provider_commissions(
        sale_id,provider_id,provider_commission_id,amount_minor,currency,
        minor_unit_scale,provider_state
      ) values (
        v_sale_id,v_provider,v_item->>'provider_commission_id',
        (v_item->>'amount_minor')::bigint,v_item->>'currency',
        (v_item->>'minor_unit_scale')::smallint,v_item->>'provider_state'
      ) on conflict(provider_id,provider_commission_id) do nothing
      returning id into v_commission_id;

      if v_commission_id is null then
        select * into v_commission from private.affiliate_provider_commissions c
        where c.provider_id=v_provider
          and c.provider_commission_id=v_item->>'provider_commission_id'
        for update;
        if v_commission.sale_id<>v_sale_id
           or v_commission.amount_minor<>(v_item->>'amount_minor')::bigint
           or v_commission.currency<>v_item->>'currency'
           or v_commission.minor_unit_scale<>(v_item->>'minor_unit_scale')::smallint then
          raise exception 'rewardful_commission_financial_basis_conflict';
        end if;
      end if;
    end loop;

  elsif v_kind='sale_adjustment' then
    if (p_normalized_event - array[
      'kind','provider_sale_id','provider_adjustment_id','adjustment_type',
      'amount_minor','currency','minor_unit_scale','effective_at'
    ]) <> '{}'::jsonb then
      raise exception 'rewardful_sale_adjustment_unknown_fields';
    end if;
    if nullif(p_normalized_event->>'provider_sale_id','') is null
       or nullif(p_normalized_event->>'provider_adjustment_id','') is null
       or p_normalized_event->>'adjustment_type' not in ('refund','reversal','correction')
       or p_normalized_event->>'amount_minor' is null
       or (p_normalized_event->>'amount_minor') !~ '^[1-9][0-9]{0,17}
      raise exception 'rewardful_sale_adjustment_invalid_fields';
    end if;

    select * into v_sale from private.affiliate_provider_sales s
    where s.provider_id=v_provider and s.provider_sale_id=p_normalized_event->>'provider_sale_id'
    for key share;
    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='sale_mapping_missing',processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,'sale_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_sale_adjustments(
      sale_id,provider_id,provider_adjustment_id,adjustment_type,amount_minor,
      currency,minor_unit_scale,source_event_id,effective_at
    ) values (
      v_sale.id,v_provider,p_normalized_event->>'provider_adjustment_id',
      p_normalized_event->>'adjustment_type',(p_normalized_event->>'amount_minor')::bigint,
      p_normalized_event->>'currency',(p_normalized_event->>'minor_unit_scale')::smallint,
      p_provider_event_id,nullif(p_normalized_event->>'effective_at','')::timestamptz
    ) on conflict(provider_id,provider_adjustment_id) do nothing
    returning id into v_adjustment_id;

    if v_adjustment_id is null then
      select * into v_existing_sale_adjustment
      from private.affiliate_sale_adjustments a
      where a.provider_id=v_provider
        and a.provider_adjustment_id=p_normalized_event->>'provider_adjustment_id'
      for key share;
      if v_existing_sale_adjustment.sale_id<>v_sale.id
         or v_existing_sale_adjustment.adjustment_type<>p_normalized_event->>'adjustment_type'
         or v_existing_sale_adjustment.amount_minor<>(p_normalized_event->>'amount_minor')::bigint
         or v_existing_sale_adjustment.currency<>p_normalized_event->>'currency'
         or v_existing_sale_adjustment.minor_unit_scale<>(p_normalized_event->>'minor_unit_scale')::smallint then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='sale_adjustment_identity_conflict',processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,'sale_adjustment_identity_conflict'::text;
        return;
      end if;
    end if;

  elsif v_kind='commission_adjustment' then
    if (p_normalized_event - array[
      'kind','provider_commission_id','provider_adjustment_id','adjustment_type',
      'amount_minor','currency','minor_unit_scale','provider_state','effective_at'
    ]) <> '{}'::jsonb then
      raise exception 'rewardful_commission_adjustment_unknown_fields';
    end if;
    if nullif(p_normalized_event->>'provider_commission_id','') is null
       or nullif(p_normalized_event->>'provider_adjustment_id','') is null
       or p_normalized_event->>'adjustment_type' not in ('refund','reversal','correction')
       or (p_normalized_event->>'amount_minor') !~ '^[1-9][0-9]{0,17}$'
       or (p_normalized_event->>'currency') !~ '^[A-Z]{3}$'
       or (p_normalized_event->>'minor_unit_scale') !~ '^[0-6]$' then
      raise exception 'rewardful_commission_adjustment_invalid_fields';
    end if;

    select * into v_commission from private.affiliate_provider_commissions c
    where c.provider_id=v_provider
      and c.provider_commission_id=p_normalized_event->>'provider_commission_id'
    for key share;
    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='commission_mapping_missing',processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,'commission_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_commission_adjustments(
      commission_id,provider_id,provider_adjustment_id,adjustment_type,amount_minor,
      currency,minor_unit_scale,provider_state,source_event_id,effective_at
    ) values (
      v_commission.id,v_provider,p_normalized_event->>'provider_adjustment_id',
      p_normalized_event->>'adjustment_type',(p_normalized_event->>'amount_minor')::bigint,
      p_normalized_event->>'currency',(p_normalized_event->>'minor_unit_scale')::smallint,
      p_normalized_event->>'provider_state',p_provider_event_id,
      nullif(p_normalized_event->>'effective_at','')::timestamptz
    ) on conflict(provider_id,provider_adjustment_id) do nothing
    returning id into v_adjustment_id;

    if v_adjustment_id is null then
      select * into v_existing_commission_adjustment
      from private.affiliate_commission_adjustments a
      where a.provider_id=v_provider
        and a.provider_adjustment_id=p_normalized_event->>'provider_adjustment_id'
      for key share;
      if v_existing_commission_adjustment.commission_id<>v_commission.id
         or v_existing_commission_adjustment.adjustment_type<>p_normalized_event->>'adjustment_type'
         or v_existing_commission_adjustment.amount_minor<>(p_normalized_event->>'amount_minor')::bigint
         or v_existing_commission_adjustment.currency<>p_normalized_event->>'currency'
         or v_existing_commission_adjustment.minor_unit_scale<>(p_normalized_event->>'minor_unit_scale')::smallint then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='commission_adjustment_identity_conflict',processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,'commission_adjustment_identity_conflict'::text;
        return;
      end if;
    end if;
  end if;

  update private.affiliate_provider_event_receipts_v2
  set processing_state='processed',outcome_code='applied',processed_at=now()
  where id=v_receipt_id;

  return query select 'processed'::text,v_receipt_id,'applied'::text;
end
$$;

revoke all on function private.ingest_rewardful_event_v1(text,text,text,bytea,jsonb)
  from public,anon,authenticated;
grant execute on function private.ingest_rewardful_event_v1(text,text,text,bytea,jsonb)
  to service_role;

       or p_normalized_event->>'minor_unit_scale' is null
       or (p_normalized_event->>'minor_unit_scale') !~ '^[0-6]
      raise exception 'rewardful_sale_invalid_financial_fields';
    end if;

    v_amount := (p_normalized_event->>'amount_minor')::bigint;
    v_currency := p_normalized_event->>'currency';
    v_scale := (p_normalized_event->>'minor_unit_scale')::smallint;

    select * into v_attribution
    from private.affiliate_provider_referral_attributions a
    where a.provider_id=v_provider
      and a.provider_referral_id=p_normalized_event->>'provider_referral_id'
      and a.verification_state='verified'
    for key share;

    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='verified_referral_mapping_missing',
          processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,
        'verified_referral_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_provider_sales(
      provider_id,provider_sale_id,referral_attribution_id,click_id,
      workspace_id,direction_id,amount_minor,currency,minor_unit_scale,
      provider_state,occurred_at,provider_updated_at
    ) values (
      v_provider,p_normalized_event->>'provider_sale_id',v_attribution.id,
      v_attribution.click_id,v_attribution.workspace_id,v_attribution.direction_id,
      v_amount,v_currency,v_scale,p_normalized_event->>'provider_state',
      nullif(p_normalized_event->>'occurred_at','')::timestamptz,
      nullif(p_normalized_event->>'provider_updated_at','')::timestamptz
    )
    on conflict(provider_id,provider_sale_id) do nothing
    returning id into v_sale_id;

    if v_sale_id is null then
      select * into v_sale from private.affiliate_provider_sales s
      where s.provider_id=v_provider
        and s.provider_sale_id=p_normalized_event->>'provider_sale_id'
      for update;
      if v_sale.amount_minor<>v_amount or v_sale.currency<>v_currency
         or v_sale.minor_unit_scale<>v_scale
         or v_sale.referral_attribution_id<>v_attribution.id then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='sale_financial_basis_or_attribution_conflict',
            processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,
          'sale_financial_basis_or_attribution_conflict'::text;
        return;
      end if;
      v_sale_id:=v_sale.id;
    end if;

    for v_item in select value from jsonb_array_elements(
      coalesce(p_normalized_event->'commissions','[]'::jsonb)
    )
    loop
      v_count:=v_count+1;
      if jsonb_typeof(v_item)<>'object'
         or (v_item - array['provider_commission_id','amount_minor','currency',
                           'minor_unit_scale','provider_state'])<>'{}'::jsonb
         or nullif(v_item->>'provider_commission_id','') is null
         or length(v_item->>'provider_commission_id')>180
         or (v_item->>'amount_minor') !~ '^[0-9]{1,18}$'
         or (v_item->>'minor_unit_scale') !~ '^[0-6]$'
         or (v_item->>'currency') !~ '^[A-Z]{3}$'
         or nullif(v_item->>'provider_state','') is null then
        raise exception 'rewardful_commission_invalid_normalized_fields';
      end if;

      insert into private.affiliate_provider_commissions(
        sale_id,provider_id,provider_commission_id,amount_minor,currency,
        minor_unit_scale,provider_state
      ) values (
        v_sale_id,v_provider,v_item->>'provider_commission_id',
        (v_item->>'amount_minor')::bigint,v_item->>'currency',
        (v_item->>'minor_unit_scale')::smallint,v_item->>'provider_state'
      ) on conflict(provider_id,provider_commission_id) do nothing
      returning id into v_commission_id;

      if v_commission_id is null then
        select * into v_commission from private.affiliate_provider_commissions c
        where c.provider_id=v_provider
          and c.provider_commission_id=v_item->>'provider_commission_id'
        for update;
        if v_commission.sale_id<>v_sale_id
           or v_commission.amount_minor<>(v_item->>'amount_minor')::bigint
           or v_commission.currency<>v_item->>'currency'
           or v_commission.minor_unit_scale<>(v_item->>'minor_unit_scale')::smallint then
          raise exception 'rewardful_commission_financial_basis_conflict';
        end if;
      end if;
    end loop;

  elsif v_kind='sale_adjustment' then
    if (p_normalized_event - array[
      'kind','provider_sale_id','provider_adjustment_id','adjustment_type',
      'amount_minor','currency','minor_unit_scale','effective_at'
    ]) <> '{}'::jsonb then
      raise exception 'rewardful_sale_adjustment_unknown_fields';
    end if;
    if nullif(p_normalized_event->>'provider_sale_id','') is null
       or nullif(p_normalized_event->>'provider_adjustment_id','') is null
       or p_normalized_event->>'adjustment_type' not in ('refund','reversal','correction')
       or (p_normalized_event->>'amount_minor') !~ '^[1-9][0-9]{0,17}$'
       or (p_normalized_event->>'currency') !~ '^[A-Z]{3}$'
       or (p_normalized_event->>'minor_unit_scale') !~ '^[0-6]$' then
      raise exception 'rewardful_sale_adjustment_invalid_fields';
    end if;

    select * into v_sale from private.affiliate_provider_sales s
    where s.provider_id=v_provider and s.provider_sale_id=p_normalized_event->>'provider_sale_id'
    for key share;
    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='sale_mapping_missing',processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,'sale_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_sale_adjustments(
      sale_id,provider_id,provider_adjustment_id,adjustment_type,amount_minor,
      currency,minor_unit_scale,source_event_id,effective_at
    ) values (
      v_sale.id,v_provider,p_normalized_event->>'provider_adjustment_id',
      p_normalized_event->>'adjustment_type',(p_normalized_event->>'amount_minor')::bigint,
      p_normalized_event->>'currency',(p_normalized_event->>'minor_unit_scale')::smallint,
      p_provider_event_id,nullif(p_normalized_event->>'effective_at','')::timestamptz
    ) on conflict(provider_id,provider_adjustment_id) do nothing
    returning id into v_adjustment_id;

    if v_adjustment_id is null then
      select * into v_existing_sale_adjustment
      from private.affiliate_sale_adjustments a
      where a.provider_id=v_provider
        and a.provider_adjustment_id=p_normalized_event->>'provider_adjustment_id'
      for key share;
      if v_existing_sale_adjustment.sale_id<>v_sale.id
         or v_existing_sale_adjustment.adjustment_type<>p_normalized_event->>'adjustment_type'
         or v_existing_sale_adjustment.amount_minor<>(p_normalized_event->>'amount_minor')::bigint
         or v_existing_sale_adjustment.currency<>p_normalized_event->>'currency'
         or v_existing_sale_adjustment.minor_unit_scale<>(p_normalized_event->>'minor_unit_scale')::smallint then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='sale_adjustment_identity_conflict',processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,'sale_adjustment_identity_conflict'::text;
        return;
      end if;
    end if;

  elsif v_kind='commission_adjustment' then
    if (p_normalized_event - array[
      'kind','provider_commission_id','provider_adjustment_id','adjustment_type',
      'amount_minor','currency','minor_unit_scale','provider_state','effective_at'
    ]) <> '{}'::jsonb then
      raise exception 'rewardful_commission_adjustment_unknown_fields';
    end if;
    if nullif(p_normalized_event->>'provider_commission_id','') is null
       or nullif(p_normalized_event->>'provider_adjustment_id','') is null
       or p_normalized_event->>'adjustment_type' not in ('refund','reversal','correction')
       or (p_normalized_event->>'amount_minor') !~ '^[1-9][0-9]{0,17}$'
       or (p_normalized_event->>'currency') !~ '^[A-Z]{3}$'
       or (p_normalized_event->>'minor_unit_scale') !~ '^[0-6]$' then
      raise exception 'rewardful_commission_adjustment_invalid_fields';
    end if;

    select * into v_commission from private.affiliate_provider_commissions c
    where c.provider_id=v_provider
      and c.provider_commission_id=p_normalized_event->>'provider_commission_id'
    for key share;
    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='commission_mapping_missing',processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,'commission_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_commission_adjustments(
      commission_id,provider_id,provider_adjustment_id,adjustment_type,amount_minor,
      currency,minor_unit_scale,provider_state,source_event_id,effective_at
    ) values (
      v_commission.id,v_provider,p_normalized_event->>'provider_adjustment_id',
      p_normalized_event->>'adjustment_type',(p_normalized_event->>'amount_minor')::bigint,
      p_normalized_event->>'currency',(p_normalized_event->>'minor_unit_scale')::smallint,
      p_normalized_event->>'provider_state',p_provider_event_id,
      nullif(p_normalized_event->>'effective_at','')::timestamptz
    ) on conflict(provider_id,provider_adjustment_id) do nothing
    returning id into v_adjustment_id;

    if v_adjustment_id is null then
      select * into v_existing_commission_adjustment
      from private.affiliate_commission_adjustments a
      where a.provider_id=v_provider
        and a.provider_adjustment_id=p_normalized_event->>'provider_adjustment_id'
      for key share;
      if v_existing_commission_adjustment.commission_id<>v_commission.id
         or v_existing_commission_adjustment.adjustment_type<>p_normalized_event->>'adjustment_type'
         or v_existing_commission_adjustment.amount_minor<>(p_normalized_event->>'amount_minor')::bigint
         or v_existing_commission_adjustment.currency<>p_normalized_event->>'currency'
         or v_existing_commission_adjustment.minor_unit_scale<>(p_normalized_event->>'minor_unit_scale')::smallint then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='commission_adjustment_identity_conflict',processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,'commission_adjustment_identity_conflict'::text;
        return;
      end if;
    end if;
  end if;

  update private.affiliate_provider_event_receipts_v2
  set processing_state='processed',outcome_code='applied',processed_at=now()
  where id=v_receipt_id;

  return query select 'processed'::text,v_receipt_id,'applied'::text;
end
$$;

revoke all on function private.ingest_rewardful_event_v1(text,text,text,bytea,jsonb)
  from public,anon,authenticated;
grant execute on function private.ingest_rewardful_event_v1(text,text,text,bytea,jsonb)
  to service_role;

       or p_normalized_event->>'currency' is null
       or (p_normalized_event->>'currency') !~ '^[A-Z]{3}
      raise exception 'rewardful_sale_invalid_financial_fields';
    end if;

    v_amount := (p_normalized_event->>'amount_minor')::bigint;
    v_currency := p_normalized_event->>'currency';
    v_scale := (p_normalized_event->>'minor_unit_scale')::smallint;

    select * into v_attribution
    from private.affiliate_provider_referral_attributions a
    where a.provider_id=v_provider
      and a.provider_referral_id=p_normalized_event->>'provider_referral_id'
      and a.verification_state='verified'
    for key share;

    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='verified_referral_mapping_missing',
          processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,
        'verified_referral_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_provider_sales(
      provider_id,provider_sale_id,referral_attribution_id,click_id,
      workspace_id,direction_id,amount_minor,currency,minor_unit_scale,
      provider_state,occurred_at,provider_updated_at
    ) values (
      v_provider,p_normalized_event->>'provider_sale_id',v_attribution.id,
      v_attribution.click_id,v_attribution.workspace_id,v_attribution.direction_id,
      v_amount,v_currency,v_scale,p_normalized_event->>'provider_state',
      nullif(p_normalized_event->>'occurred_at','')::timestamptz,
      nullif(p_normalized_event->>'provider_updated_at','')::timestamptz
    )
    on conflict(provider_id,provider_sale_id) do nothing
    returning id into v_sale_id;

    if v_sale_id is null then
      select * into v_sale from private.affiliate_provider_sales s
      where s.provider_id=v_provider
        and s.provider_sale_id=p_normalized_event->>'provider_sale_id'
      for update;
      if v_sale.amount_minor<>v_amount or v_sale.currency<>v_currency
         or v_sale.minor_unit_scale<>v_scale
         or v_sale.referral_attribution_id<>v_attribution.id then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='sale_financial_basis_or_attribution_conflict',
            processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,
          'sale_financial_basis_or_attribution_conflict'::text;
        return;
      end if;
      v_sale_id:=v_sale.id;
    end if;

    for v_item in select value from jsonb_array_elements(
      coalesce(p_normalized_event->'commissions','[]'::jsonb)
    )
    loop
      v_count:=v_count+1;
      if jsonb_typeof(v_item)<>'object'
         or (v_item - array['provider_commission_id','amount_minor','currency',
                           'minor_unit_scale','provider_state'])<>'{}'::jsonb
         or nullif(v_item->>'provider_commission_id','') is null
         or length(v_item->>'provider_commission_id')>180
         or (v_item->>'amount_minor') !~ '^[0-9]{1,18}$'
         or (v_item->>'minor_unit_scale') !~ '^[0-6]$'
         or (v_item->>'currency') !~ '^[A-Z]{3}$'
         or nullif(v_item->>'provider_state','') is null then
        raise exception 'rewardful_commission_invalid_normalized_fields';
      end if;

      insert into private.affiliate_provider_commissions(
        sale_id,provider_id,provider_commission_id,amount_minor,currency,
        minor_unit_scale,provider_state
      ) values (
        v_sale_id,v_provider,v_item->>'provider_commission_id',
        (v_item->>'amount_minor')::bigint,v_item->>'currency',
        (v_item->>'minor_unit_scale')::smallint,v_item->>'provider_state'
      ) on conflict(provider_id,provider_commission_id) do nothing
      returning id into v_commission_id;

      if v_commission_id is null then
        select * into v_commission from private.affiliate_provider_commissions c
        where c.provider_id=v_provider
          and c.provider_commission_id=v_item->>'provider_commission_id'
        for update;
        if v_commission.sale_id<>v_sale_id
           or v_commission.amount_minor<>(v_item->>'amount_minor')::bigint
           or v_commission.currency<>v_item->>'currency'
           or v_commission.minor_unit_scale<>(v_item->>'minor_unit_scale')::smallint then
          raise exception 'rewardful_commission_financial_basis_conflict';
        end if;
      end if;
    end loop;

  elsif v_kind='sale_adjustment' then
    if (p_normalized_event - array[
      'kind','provider_sale_id','provider_adjustment_id','adjustment_type',
      'amount_minor','currency','minor_unit_scale','effective_at'
    ]) <> '{}'::jsonb then
      raise exception 'rewardful_sale_adjustment_unknown_fields';
    end if;
    if nullif(p_normalized_event->>'provider_sale_id','') is null
       or nullif(p_normalized_event->>'provider_adjustment_id','') is null
       or p_normalized_event->>'adjustment_type' not in ('refund','reversal','correction')
       or (p_normalized_event->>'amount_minor') !~ '^[1-9][0-9]{0,17}$'
       or (p_normalized_event->>'currency') !~ '^[A-Z]{3}$'
       or (p_normalized_event->>'minor_unit_scale') !~ '^[0-6]$' then
      raise exception 'rewardful_sale_adjustment_invalid_fields';
    end if;

    select * into v_sale from private.affiliate_provider_sales s
    where s.provider_id=v_provider and s.provider_sale_id=p_normalized_event->>'provider_sale_id'
    for key share;
    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='sale_mapping_missing',processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,'sale_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_sale_adjustments(
      sale_id,provider_id,provider_adjustment_id,adjustment_type,amount_minor,
      currency,minor_unit_scale,source_event_id,effective_at
    ) values (
      v_sale.id,v_provider,p_normalized_event->>'provider_adjustment_id',
      p_normalized_event->>'adjustment_type',(p_normalized_event->>'amount_minor')::bigint,
      p_normalized_event->>'currency',(p_normalized_event->>'minor_unit_scale')::smallint,
      p_provider_event_id,nullif(p_normalized_event->>'effective_at','')::timestamptz
    ) on conflict(provider_id,provider_adjustment_id) do nothing
    returning id into v_adjustment_id;

    if v_adjustment_id is null then
      select * into v_existing_sale_adjustment
      from private.affiliate_sale_adjustments a
      where a.provider_id=v_provider
        and a.provider_adjustment_id=p_normalized_event->>'provider_adjustment_id'
      for key share;
      if v_existing_sale_adjustment.sale_id<>v_sale.id
         or v_existing_sale_adjustment.adjustment_type<>p_normalized_event->>'adjustment_type'
         or v_existing_sale_adjustment.amount_minor<>(p_normalized_event->>'amount_minor')::bigint
         or v_existing_sale_adjustment.currency<>p_normalized_event->>'currency'
         or v_existing_sale_adjustment.minor_unit_scale<>(p_normalized_event->>'minor_unit_scale')::smallint then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='sale_adjustment_identity_conflict',processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,'sale_adjustment_identity_conflict'::text;
        return;
      end if;
    end if;

  elsif v_kind='commission_adjustment' then
    if (p_normalized_event - array[
      'kind','provider_commission_id','provider_adjustment_id','adjustment_type',
      'amount_minor','currency','minor_unit_scale','provider_state','effective_at'
    ]) <> '{}'::jsonb then
      raise exception 'rewardful_commission_adjustment_unknown_fields';
    end if;
    if nullif(p_normalized_event->>'provider_commission_id','') is null
       or nullif(p_normalized_event->>'provider_adjustment_id','') is null
       or p_normalized_event->>'adjustment_type' not in ('refund','reversal','correction')
       or (p_normalized_event->>'amount_minor') !~ '^[1-9][0-9]{0,17}$'
       or (p_normalized_event->>'currency') !~ '^[A-Z]{3}$'
       or (p_normalized_event->>'minor_unit_scale') !~ '^[0-6]$' then
      raise exception 'rewardful_commission_adjustment_invalid_fields';
    end if;

    select * into v_commission from private.affiliate_provider_commissions c
    where c.provider_id=v_provider
      and c.provider_commission_id=p_normalized_event->>'provider_commission_id'
    for key share;
    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='commission_mapping_missing',processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,'commission_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_commission_adjustments(
      commission_id,provider_id,provider_adjustment_id,adjustment_type,amount_minor,
      currency,minor_unit_scale,provider_state,source_event_id,effective_at
    ) values (
      v_commission.id,v_provider,p_normalized_event->>'provider_adjustment_id',
      p_normalized_event->>'adjustment_type',(p_normalized_event->>'amount_minor')::bigint,
      p_normalized_event->>'currency',(p_normalized_event->>'minor_unit_scale')::smallint,
      p_normalized_event->>'provider_state',p_provider_event_id,
      nullif(p_normalized_event->>'effective_at','')::timestamptz
    ) on conflict(provider_id,provider_adjustment_id) do nothing
    returning id into v_adjustment_id;

    if v_adjustment_id is null then
      select * into v_existing_commission_adjustment
      from private.affiliate_commission_adjustments a
      where a.provider_id=v_provider
        and a.provider_adjustment_id=p_normalized_event->>'provider_adjustment_id'
      for key share;
      if v_existing_commission_adjustment.commission_id<>v_commission.id
         or v_existing_commission_adjustment.adjustment_type<>p_normalized_event->>'adjustment_type'
         or v_existing_commission_adjustment.amount_minor<>(p_normalized_event->>'amount_minor')::bigint
         or v_existing_commission_adjustment.currency<>p_normalized_event->>'currency'
         or v_existing_commission_adjustment.minor_unit_scale<>(p_normalized_event->>'minor_unit_scale')::smallint then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='commission_adjustment_identity_conflict',processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,'commission_adjustment_identity_conflict'::text;
        return;
      end if;
    end if;
  end if;

  update private.affiliate_provider_event_receipts_v2
  set processing_state='processed',outcome_code='applied',processed_at=now()
  where id=v_receipt_id;

  return query select 'processed'::text,v_receipt_id,'applied'::text;
end
$$;

revoke all on function private.ingest_rewardful_event_v1(text,text,text,bytea,jsonb)
  from public,anon,authenticated;
grant execute on function private.ingest_rewardful_event_v1(text,text,text,bytea,jsonb)
  to service_role;

       or nullif(p_normalized_event->>'provider_state','') is null then
      raise exception 'rewardful_sale_invalid_financial_fields';
    end if;

    v_amount := (p_normalized_event->>'amount_minor')::bigint;
    v_currency := p_normalized_event->>'currency';
    v_scale := (p_normalized_event->>'minor_unit_scale')::smallint;

    select * into v_attribution
    from private.affiliate_provider_referral_attributions a
    where a.provider_id=v_provider
      and a.provider_referral_id=p_normalized_event->>'provider_referral_id'
      and a.verification_state='verified'
    for key share;

    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='verified_referral_mapping_missing',
          processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,
        'verified_referral_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_provider_sales(
      provider_id,provider_sale_id,referral_attribution_id,click_id,
      workspace_id,direction_id,amount_minor,currency,minor_unit_scale,
      provider_state,occurred_at,provider_updated_at
    ) values (
      v_provider,p_normalized_event->>'provider_sale_id',v_attribution.id,
      v_attribution.click_id,v_attribution.workspace_id,v_attribution.direction_id,
      v_amount,v_currency,v_scale,p_normalized_event->>'provider_state',
      nullif(p_normalized_event->>'occurred_at','')::timestamptz,
      nullif(p_normalized_event->>'provider_updated_at','')::timestamptz
    )
    on conflict(provider_id,provider_sale_id) do nothing
    returning id into v_sale_id;

    if v_sale_id is null then
      select * into v_sale from private.affiliate_provider_sales s
      where s.provider_id=v_provider
        and s.provider_sale_id=p_normalized_event->>'provider_sale_id'
      for update;
      if v_sale.amount_minor<>v_amount or v_sale.currency<>v_currency
         or v_sale.minor_unit_scale<>v_scale
         or v_sale.referral_attribution_id<>v_attribution.id then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='sale_financial_basis_or_attribution_conflict',
            processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,
          'sale_financial_basis_or_attribution_conflict'::text;
        return;
      end if;
      v_sale_id:=v_sale.id;
    end if;

    for v_item in select value from jsonb_array_elements(
      coalesce(p_normalized_event->'commissions','[]'::jsonb)
    )
    loop
      v_count:=v_count+1;
      if jsonb_typeof(v_item)<>'object'
         or (v_item - array['provider_commission_id','amount_minor','currency',
                           'minor_unit_scale','provider_state'])<>'{}'::jsonb
         or nullif(v_item->>'provider_commission_id','') is null
         or length(v_item->>'provider_commission_id')>180
         or (v_item->>'amount_minor') !~ '^[0-9]{1,18}$'
         or (v_item->>'minor_unit_scale') !~ '^[0-6]$'
         or (v_item->>'currency') !~ '^[A-Z]{3}$'
         or nullif(v_item->>'provider_state','') is null then
        raise exception 'rewardful_commission_invalid_normalized_fields';
      end if;

      insert into private.affiliate_provider_commissions(
        sale_id,provider_id,provider_commission_id,amount_minor,currency,
        minor_unit_scale,provider_state
      ) values (
        v_sale_id,v_provider,v_item->>'provider_commission_id',
        (v_item->>'amount_minor')::bigint,v_item->>'currency',
        (v_item->>'minor_unit_scale')::smallint,v_item->>'provider_state'
      ) on conflict(provider_id,provider_commission_id) do nothing
      returning id into v_commission_id;

      if v_commission_id is null then
        select * into v_commission from private.affiliate_provider_commissions c
        where c.provider_id=v_provider
          and c.provider_commission_id=v_item->>'provider_commission_id'
        for update;
        if v_commission.sale_id<>v_sale_id
           or v_commission.amount_minor<>(v_item->>'amount_minor')::bigint
           or v_commission.currency<>v_item->>'currency'
           or v_commission.minor_unit_scale<>(v_item->>'minor_unit_scale')::smallint then
          raise exception 'rewardful_commission_financial_basis_conflict';
        end if;
      end if;
    end loop;

  elsif v_kind='sale_adjustment' then
    if (p_normalized_event - array[
      'kind','provider_sale_id','provider_adjustment_id','adjustment_type',
      'amount_minor','currency','minor_unit_scale','effective_at'
    ]) <> '{}'::jsonb then
      raise exception 'rewardful_sale_adjustment_unknown_fields';
    end if;
    if nullif(p_normalized_event->>'provider_sale_id','') is null
       or nullif(p_normalized_event->>'provider_adjustment_id','') is null
       or p_normalized_event->>'adjustment_type' not in ('refund','reversal','correction')
       or (p_normalized_event->>'amount_minor') !~ '^[1-9][0-9]{0,17}$'
       or (p_normalized_event->>'currency') !~ '^[A-Z]{3}$'
       or (p_normalized_event->>'minor_unit_scale') !~ '^[0-6]$' then
      raise exception 'rewardful_sale_adjustment_invalid_fields';
    end if;

    select * into v_sale from private.affiliate_provider_sales s
    where s.provider_id=v_provider and s.provider_sale_id=p_normalized_event->>'provider_sale_id'
    for key share;
    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='sale_mapping_missing',processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,'sale_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_sale_adjustments(
      sale_id,provider_id,provider_adjustment_id,adjustment_type,amount_minor,
      currency,minor_unit_scale,source_event_id,effective_at
    ) values (
      v_sale.id,v_provider,p_normalized_event->>'provider_adjustment_id',
      p_normalized_event->>'adjustment_type',(p_normalized_event->>'amount_minor')::bigint,
      p_normalized_event->>'currency',(p_normalized_event->>'minor_unit_scale')::smallint,
      p_provider_event_id,nullif(p_normalized_event->>'effective_at','')::timestamptz
    ) on conflict(provider_id,provider_adjustment_id) do nothing
    returning id into v_adjustment_id;

    if v_adjustment_id is null then
      select * into v_existing_sale_adjustment
      from private.affiliate_sale_adjustments a
      where a.provider_id=v_provider
        and a.provider_adjustment_id=p_normalized_event->>'provider_adjustment_id'
      for key share;
      if v_existing_sale_adjustment.sale_id<>v_sale.id
         or v_existing_sale_adjustment.adjustment_type<>p_normalized_event->>'adjustment_type'
         or v_existing_sale_adjustment.amount_minor<>(p_normalized_event->>'amount_minor')::bigint
         or v_existing_sale_adjustment.currency<>p_normalized_event->>'currency'
         or v_existing_sale_adjustment.minor_unit_scale<>(p_normalized_event->>'minor_unit_scale')::smallint then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='sale_adjustment_identity_conflict',processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,'sale_adjustment_identity_conflict'::text;
        return;
      end if;
    end if;

  elsif v_kind='commission_adjustment' then
    if (p_normalized_event - array[
      'kind','provider_commission_id','provider_adjustment_id','adjustment_type',
      'amount_minor','currency','minor_unit_scale','provider_state','effective_at'
    ]) <> '{}'::jsonb then
      raise exception 'rewardful_commission_adjustment_unknown_fields';
    end if;
    if nullif(p_normalized_event->>'provider_commission_id','') is null
       or nullif(p_normalized_event->>'provider_adjustment_id','') is null
       or p_normalized_event->>'adjustment_type' not in ('refund','reversal','correction')
       or (p_normalized_event->>'amount_minor') !~ '^[1-9][0-9]{0,17}$'
       or (p_normalized_event->>'currency') !~ '^[A-Z]{3}$'
       or (p_normalized_event->>'minor_unit_scale') !~ '^[0-6]$' then
      raise exception 'rewardful_commission_adjustment_invalid_fields';
    end if;

    select * into v_commission from private.affiliate_provider_commissions c
    where c.provider_id=v_provider
      and c.provider_commission_id=p_normalized_event->>'provider_commission_id'
    for key share;
    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='commission_mapping_missing',processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,'commission_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_commission_adjustments(
      commission_id,provider_id,provider_adjustment_id,adjustment_type,amount_minor,
      currency,minor_unit_scale,provider_state,source_event_id,effective_at
    ) values (
      v_commission.id,v_provider,p_normalized_event->>'provider_adjustment_id',
      p_normalized_event->>'adjustment_type',(p_normalized_event->>'amount_minor')::bigint,
      p_normalized_event->>'currency',(p_normalized_event->>'minor_unit_scale')::smallint,
      p_normalized_event->>'provider_state',p_provider_event_id,
      nullif(p_normalized_event->>'effective_at','')::timestamptz
    ) on conflict(provider_id,provider_adjustment_id) do nothing
    returning id into v_adjustment_id;

    if v_adjustment_id is null then
      select * into v_existing_commission_adjustment
      from private.affiliate_commission_adjustments a
      where a.provider_id=v_provider
        and a.provider_adjustment_id=p_normalized_event->>'provider_adjustment_id'
      for key share;
      if v_existing_commission_adjustment.commission_id<>v_commission.id
         or v_existing_commission_adjustment.adjustment_type<>p_normalized_event->>'adjustment_type'
         or v_existing_commission_adjustment.amount_minor<>(p_normalized_event->>'amount_minor')::bigint
         or v_existing_commission_adjustment.currency<>p_normalized_event->>'currency'
         or v_existing_commission_adjustment.minor_unit_scale<>(p_normalized_event->>'minor_unit_scale')::smallint then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='commission_adjustment_identity_conflict',processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,'commission_adjustment_identity_conflict'::text;
        return;
      end if;
    end if;
  end if;

  update private.affiliate_provider_event_receipts_v2
  set processing_state='processed',outcome_code='applied',processed_at=now()
  where id=v_receipt_id;

  return query select 'processed'::text,v_receipt_id,'applied'::text;
end
$$;

revoke all on function private.ingest_rewardful_event_v1(text,text,text,bytea,jsonb)
  from public,anon,authenticated;
grant execute on function private.ingest_rewardful_event_v1(text,text,text,bytea,jsonb)
  to service_role;

         or v_item->>'minor_unit_scale' is null
         or (v_item->>'minor_unit_scale') !~ '^[0-6]
        raise exception 'rewardful_commission_invalid_normalized_fields';
      end if;

      insert into private.affiliate_provider_commissions(
        sale_id,provider_id,provider_commission_id,amount_minor,currency,
        minor_unit_scale,provider_state
      ) values (
        v_sale_id,v_provider,v_item->>'provider_commission_id',
        (v_item->>'amount_minor')::bigint,v_item->>'currency',
        (v_item->>'minor_unit_scale')::smallint,v_item->>'provider_state'
      ) on conflict(provider_id,provider_commission_id) do nothing
      returning id into v_commission_id;

      if v_commission_id is null then
        select * into v_commission from private.affiliate_provider_commissions c
        where c.provider_id=v_provider
          and c.provider_commission_id=v_item->>'provider_commission_id'
        for update;
        if v_commission.sale_id<>v_sale_id
           or v_commission.amount_minor<>(v_item->>'amount_minor')::bigint
           or v_commission.currency<>v_item->>'currency'
           or v_commission.minor_unit_scale<>(v_item->>'minor_unit_scale')::smallint then
          raise exception 'rewardful_commission_financial_basis_conflict';
        end if;
      end if;
    end loop;

  elsif v_kind='sale_adjustment' then
    if (p_normalized_event - array[
      'kind','provider_sale_id','provider_adjustment_id','adjustment_type',
      'amount_minor','currency','minor_unit_scale','effective_at'
    ]) <> '{}'::jsonb then
      raise exception 'rewardful_sale_adjustment_unknown_fields';
    end if;
    if nullif(p_normalized_event->>'provider_sale_id','') is null
       or nullif(p_normalized_event->>'provider_adjustment_id','') is null
       or p_normalized_event->>'adjustment_type' not in ('refund','reversal','correction')
       or (p_normalized_event->>'amount_minor') !~ '^[1-9][0-9]{0,17}$'
       or (p_normalized_event->>'currency') !~ '^[A-Z]{3}$'
       or (p_normalized_event->>'minor_unit_scale') !~ '^[0-6]$' then
      raise exception 'rewardful_sale_adjustment_invalid_fields';
    end if;

    select * into v_sale from private.affiliate_provider_sales s
    where s.provider_id=v_provider and s.provider_sale_id=p_normalized_event->>'provider_sale_id'
    for key share;
    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='sale_mapping_missing',processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,'sale_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_sale_adjustments(
      sale_id,provider_id,provider_adjustment_id,adjustment_type,amount_minor,
      currency,minor_unit_scale,source_event_id,effective_at
    ) values (
      v_sale.id,v_provider,p_normalized_event->>'provider_adjustment_id',
      p_normalized_event->>'adjustment_type',(p_normalized_event->>'amount_minor')::bigint,
      p_normalized_event->>'currency',(p_normalized_event->>'minor_unit_scale')::smallint,
      p_provider_event_id,nullif(p_normalized_event->>'effective_at','')::timestamptz
    ) on conflict(provider_id,provider_adjustment_id) do nothing
    returning id into v_adjustment_id;

    if v_adjustment_id is null then
      select * into v_existing_sale_adjustment
      from private.affiliate_sale_adjustments a
      where a.provider_id=v_provider
        and a.provider_adjustment_id=p_normalized_event->>'provider_adjustment_id'
      for key share;
      if v_existing_sale_adjustment.sale_id<>v_sale.id
         or v_existing_sale_adjustment.adjustment_type<>p_normalized_event->>'adjustment_type'
         or v_existing_sale_adjustment.amount_minor<>(p_normalized_event->>'amount_minor')::bigint
         or v_existing_sale_adjustment.currency<>p_normalized_event->>'currency'
         or v_existing_sale_adjustment.minor_unit_scale<>(p_normalized_event->>'minor_unit_scale')::smallint then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='sale_adjustment_identity_conflict',processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,'sale_adjustment_identity_conflict'::text;
        return;
      end if;
    end if;

  elsif v_kind='commission_adjustment' then
    if (p_normalized_event - array[
      'kind','provider_commission_id','provider_adjustment_id','adjustment_type',
      'amount_minor','currency','minor_unit_scale','provider_state','effective_at'
    ]) <> '{}'::jsonb then
      raise exception 'rewardful_commission_adjustment_unknown_fields';
    end if;
    if nullif(p_normalized_event->>'provider_commission_id','') is null
       or nullif(p_normalized_event->>'provider_adjustment_id','') is null
       or p_normalized_event->>'adjustment_type' not in ('refund','reversal','correction')
       or (p_normalized_event->>'amount_minor') !~ '^[1-9][0-9]{0,17}$'
       or (p_normalized_event->>'currency') !~ '^[A-Z]{3}$'
       or (p_normalized_event->>'minor_unit_scale') !~ '^[0-6]$' then
      raise exception 'rewardful_commission_adjustment_invalid_fields';
    end if;

    select * into v_commission from private.affiliate_provider_commissions c
    where c.provider_id=v_provider
      and c.provider_commission_id=p_normalized_event->>'provider_commission_id'
    for key share;
    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='commission_mapping_missing',processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,'commission_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_commission_adjustments(
      commission_id,provider_id,provider_adjustment_id,adjustment_type,amount_minor,
      currency,minor_unit_scale,provider_state,source_event_id,effective_at
    ) values (
      v_commission.id,v_provider,p_normalized_event->>'provider_adjustment_id',
      p_normalized_event->>'adjustment_type',(p_normalized_event->>'amount_minor')::bigint,
      p_normalized_event->>'currency',(p_normalized_event->>'minor_unit_scale')::smallint,
      p_normalized_event->>'provider_state',p_provider_event_id,
      nullif(p_normalized_event->>'effective_at','')::timestamptz
    ) on conflict(provider_id,provider_adjustment_id) do nothing
    returning id into v_adjustment_id;

    if v_adjustment_id is null then
      select * into v_existing_commission_adjustment
      from private.affiliate_commission_adjustments a
      where a.provider_id=v_provider
        and a.provider_adjustment_id=p_normalized_event->>'provider_adjustment_id'
      for key share;
      if v_existing_commission_adjustment.commission_id<>v_commission.id
         or v_existing_commission_adjustment.adjustment_type<>p_normalized_event->>'adjustment_type'
         or v_existing_commission_adjustment.amount_minor<>(p_normalized_event->>'amount_minor')::bigint
         or v_existing_commission_adjustment.currency<>p_normalized_event->>'currency'
         or v_existing_commission_adjustment.minor_unit_scale<>(p_normalized_event->>'minor_unit_scale')::smallint then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='commission_adjustment_identity_conflict',processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,'commission_adjustment_identity_conflict'::text;
        return;
      end if;
    end if;
  end if;

  update private.affiliate_provider_event_receipts_v2
  set processing_state='processed',outcome_code='applied',processed_at=now()
  where id=v_receipt_id;

  return query select 'processed'::text,v_receipt_id,'applied'::text;
end
$$;

revoke all on function private.ingest_rewardful_event_v1(text,text,text,bytea,jsonb)
  from public,anon,authenticated;
grant execute on function private.ingest_rewardful_event_v1(text,text,text,bytea,jsonb)
  to service_role;

       or p_normalized_event->>'minor_unit_scale' is null
       or (p_normalized_event->>'minor_unit_scale') !~ '^[0-6]
      raise exception 'rewardful_sale_invalid_financial_fields';
    end if;

    v_amount := (p_normalized_event->>'amount_minor')::bigint;
    v_currency := p_normalized_event->>'currency';
    v_scale := (p_normalized_event->>'minor_unit_scale')::smallint;

    select * into v_attribution
    from private.affiliate_provider_referral_attributions a
    where a.provider_id=v_provider
      and a.provider_referral_id=p_normalized_event->>'provider_referral_id'
      and a.verification_state='verified'
    for key share;

    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='verified_referral_mapping_missing',
          processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,
        'verified_referral_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_provider_sales(
      provider_id,provider_sale_id,referral_attribution_id,click_id,
      workspace_id,direction_id,amount_minor,currency,minor_unit_scale,
      provider_state,occurred_at,provider_updated_at
    ) values (
      v_provider,p_normalized_event->>'provider_sale_id',v_attribution.id,
      v_attribution.click_id,v_attribution.workspace_id,v_attribution.direction_id,
      v_amount,v_currency,v_scale,p_normalized_event->>'provider_state',
      nullif(p_normalized_event->>'occurred_at','')::timestamptz,
      nullif(p_normalized_event->>'provider_updated_at','')::timestamptz
    )
    on conflict(provider_id,provider_sale_id) do nothing
    returning id into v_sale_id;

    if v_sale_id is null then
      select * into v_sale from private.affiliate_provider_sales s
      where s.provider_id=v_provider
        and s.provider_sale_id=p_normalized_event->>'provider_sale_id'
      for update;
      if v_sale.amount_minor<>v_amount or v_sale.currency<>v_currency
         or v_sale.minor_unit_scale<>v_scale
         or v_sale.referral_attribution_id<>v_attribution.id then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='sale_financial_basis_or_attribution_conflict',
            processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,
          'sale_financial_basis_or_attribution_conflict'::text;
        return;
      end if;
      v_sale_id:=v_sale.id;
    end if;

    for v_item in select value from jsonb_array_elements(
      coalesce(p_normalized_event->'commissions','[]'::jsonb)
    )
    loop
      v_count:=v_count+1;
      if jsonb_typeof(v_item)<>'object'
         or (v_item - array['provider_commission_id','amount_minor','currency',
                           'minor_unit_scale','provider_state'])<>'{}'::jsonb
         or nullif(v_item->>'provider_commission_id','') is null
         or length(v_item->>'provider_commission_id')>180
         or (v_item->>'amount_minor') !~ '^[0-9]{1,18}$'
         or (v_item->>'minor_unit_scale') !~ '^[0-6]$'
         or (v_item->>'currency') !~ '^[A-Z]{3}$'
         or nullif(v_item->>'provider_state','') is null then
        raise exception 'rewardful_commission_invalid_normalized_fields';
      end if;

      insert into private.affiliate_provider_commissions(
        sale_id,provider_id,provider_commission_id,amount_minor,currency,
        minor_unit_scale,provider_state
      ) values (
        v_sale_id,v_provider,v_item->>'provider_commission_id',
        (v_item->>'amount_minor')::bigint,v_item->>'currency',
        (v_item->>'minor_unit_scale')::smallint,v_item->>'provider_state'
      ) on conflict(provider_id,provider_commission_id) do nothing
      returning id into v_commission_id;

      if v_commission_id is null then
        select * into v_commission from private.affiliate_provider_commissions c
        where c.provider_id=v_provider
          and c.provider_commission_id=v_item->>'provider_commission_id'
        for update;
        if v_commission.sale_id<>v_sale_id
           or v_commission.amount_minor<>(v_item->>'amount_minor')::bigint
           or v_commission.currency<>v_item->>'currency'
           or v_commission.minor_unit_scale<>(v_item->>'minor_unit_scale')::smallint then
          raise exception 'rewardful_commission_financial_basis_conflict';
        end if;
      end if;
    end loop;

  elsif v_kind='sale_adjustment' then
    if (p_normalized_event - array[
      'kind','provider_sale_id','provider_adjustment_id','adjustment_type',
      'amount_minor','currency','minor_unit_scale','effective_at'
    ]) <> '{}'::jsonb then
      raise exception 'rewardful_sale_adjustment_unknown_fields';
    end if;
    if nullif(p_normalized_event->>'provider_sale_id','') is null
       or nullif(p_normalized_event->>'provider_adjustment_id','') is null
       or p_normalized_event->>'adjustment_type' not in ('refund','reversal','correction')
       or (p_normalized_event->>'amount_minor') !~ '^[1-9][0-9]{0,17}$'
       or (p_normalized_event->>'currency') !~ '^[A-Z]{3}$'
       or (p_normalized_event->>'minor_unit_scale') !~ '^[0-6]$' then
      raise exception 'rewardful_sale_adjustment_invalid_fields';
    end if;

    select * into v_sale from private.affiliate_provider_sales s
    where s.provider_id=v_provider and s.provider_sale_id=p_normalized_event->>'provider_sale_id'
    for key share;
    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='sale_mapping_missing',processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,'sale_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_sale_adjustments(
      sale_id,provider_id,provider_adjustment_id,adjustment_type,amount_minor,
      currency,minor_unit_scale,source_event_id,effective_at
    ) values (
      v_sale.id,v_provider,p_normalized_event->>'provider_adjustment_id',
      p_normalized_event->>'adjustment_type',(p_normalized_event->>'amount_minor')::bigint,
      p_normalized_event->>'currency',(p_normalized_event->>'minor_unit_scale')::smallint,
      p_provider_event_id,nullif(p_normalized_event->>'effective_at','')::timestamptz
    ) on conflict(provider_id,provider_adjustment_id) do nothing
    returning id into v_adjustment_id;

    if v_adjustment_id is null then
      select * into v_existing_sale_adjustment
      from private.affiliate_sale_adjustments a
      where a.provider_id=v_provider
        and a.provider_adjustment_id=p_normalized_event->>'provider_adjustment_id'
      for key share;
      if v_existing_sale_adjustment.sale_id<>v_sale.id
         or v_existing_sale_adjustment.adjustment_type<>p_normalized_event->>'adjustment_type'
         or v_existing_sale_adjustment.amount_minor<>(p_normalized_event->>'amount_minor')::bigint
         or v_existing_sale_adjustment.currency<>p_normalized_event->>'currency'
         or v_existing_sale_adjustment.minor_unit_scale<>(p_normalized_event->>'minor_unit_scale')::smallint then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='sale_adjustment_identity_conflict',processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,'sale_adjustment_identity_conflict'::text;
        return;
      end if;
    end if;

  elsif v_kind='commission_adjustment' then
    if (p_normalized_event - array[
      'kind','provider_commission_id','provider_adjustment_id','adjustment_type',
      'amount_minor','currency','minor_unit_scale','provider_state','effective_at'
    ]) <> '{}'::jsonb then
      raise exception 'rewardful_commission_adjustment_unknown_fields';
    end if;
    if nullif(p_normalized_event->>'provider_commission_id','') is null
       or nullif(p_normalized_event->>'provider_adjustment_id','') is null
       or p_normalized_event->>'adjustment_type' not in ('refund','reversal','correction')
       or (p_normalized_event->>'amount_minor') !~ '^[1-9][0-9]{0,17}$'
       or (p_normalized_event->>'currency') !~ '^[A-Z]{3}$'
       or (p_normalized_event->>'minor_unit_scale') !~ '^[0-6]$' then
      raise exception 'rewardful_commission_adjustment_invalid_fields';
    end if;

    select * into v_commission from private.affiliate_provider_commissions c
    where c.provider_id=v_provider
      and c.provider_commission_id=p_normalized_event->>'provider_commission_id'
    for key share;
    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='commission_mapping_missing',processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,'commission_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_commission_adjustments(
      commission_id,provider_id,provider_adjustment_id,adjustment_type,amount_minor,
      currency,minor_unit_scale,provider_state,source_event_id,effective_at
    ) values (
      v_commission.id,v_provider,p_normalized_event->>'provider_adjustment_id',
      p_normalized_event->>'adjustment_type',(p_normalized_event->>'amount_minor')::bigint,
      p_normalized_event->>'currency',(p_normalized_event->>'minor_unit_scale')::smallint,
      p_normalized_event->>'provider_state',p_provider_event_id,
      nullif(p_normalized_event->>'effective_at','')::timestamptz
    ) on conflict(provider_id,provider_adjustment_id) do nothing
    returning id into v_adjustment_id;

    if v_adjustment_id is null then
      select * into v_existing_commission_adjustment
      from private.affiliate_commission_adjustments a
      where a.provider_id=v_provider
        and a.provider_adjustment_id=p_normalized_event->>'provider_adjustment_id'
      for key share;
      if v_existing_commission_adjustment.commission_id<>v_commission.id
         or v_existing_commission_adjustment.adjustment_type<>p_normalized_event->>'adjustment_type'
         or v_existing_commission_adjustment.amount_minor<>(p_normalized_event->>'amount_minor')::bigint
         or v_existing_commission_adjustment.currency<>p_normalized_event->>'currency'
         or v_existing_commission_adjustment.minor_unit_scale<>(p_normalized_event->>'minor_unit_scale')::smallint then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='commission_adjustment_identity_conflict',processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,'commission_adjustment_identity_conflict'::text;
        return;
      end if;
    end if;
  end if;

  update private.affiliate_provider_event_receipts_v2
  set processing_state='processed',outcome_code='applied',processed_at=now()
  where id=v_receipt_id;

  return query select 'processed'::text,v_receipt_id,'applied'::text;
end
$$;

revoke all on function private.ingest_rewardful_event_v1(text,text,text,bytea,jsonb)
  from public,anon,authenticated;
grant execute on function private.ingest_rewardful_event_v1(text,text,text,bytea,jsonb)
  to service_role;

       or p_normalized_event->>'currency' is null
       or (p_normalized_event->>'currency') !~ '^[A-Z]{3}
      raise exception 'rewardful_sale_invalid_financial_fields';
    end if;

    v_amount := (p_normalized_event->>'amount_minor')::bigint;
    v_currency := p_normalized_event->>'currency';
    v_scale := (p_normalized_event->>'minor_unit_scale')::smallint;

    select * into v_attribution
    from private.affiliate_provider_referral_attributions a
    where a.provider_id=v_provider
      and a.provider_referral_id=p_normalized_event->>'provider_referral_id'
      and a.verification_state='verified'
    for key share;

    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='verified_referral_mapping_missing',
          processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,
        'verified_referral_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_provider_sales(
      provider_id,provider_sale_id,referral_attribution_id,click_id,
      workspace_id,direction_id,amount_minor,currency,minor_unit_scale,
      provider_state,occurred_at,provider_updated_at
    ) values (
      v_provider,p_normalized_event->>'provider_sale_id',v_attribution.id,
      v_attribution.click_id,v_attribution.workspace_id,v_attribution.direction_id,
      v_amount,v_currency,v_scale,p_normalized_event->>'provider_state',
      nullif(p_normalized_event->>'occurred_at','')::timestamptz,
      nullif(p_normalized_event->>'provider_updated_at','')::timestamptz
    )
    on conflict(provider_id,provider_sale_id) do nothing
    returning id into v_sale_id;

    if v_sale_id is null then
      select * into v_sale from private.affiliate_provider_sales s
      where s.provider_id=v_provider
        and s.provider_sale_id=p_normalized_event->>'provider_sale_id'
      for update;
      if v_sale.amount_minor<>v_amount or v_sale.currency<>v_currency
         or v_sale.minor_unit_scale<>v_scale
         or v_sale.referral_attribution_id<>v_attribution.id then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='sale_financial_basis_or_attribution_conflict',
            processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,
          'sale_financial_basis_or_attribution_conflict'::text;
        return;
      end if;
      v_sale_id:=v_sale.id;
    end if;

    for v_item in select value from jsonb_array_elements(
      coalesce(p_normalized_event->'commissions','[]'::jsonb)
    )
    loop
      v_count:=v_count+1;
      if jsonb_typeof(v_item)<>'object'
         or (v_item - array['provider_commission_id','amount_minor','currency',
                           'minor_unit_scale','provider_state'])<>'{}'::jsonb
         or nullif(v_item->>'provider_commission_id','') is null
         or length(v_item->>'provider_commission_id')>180
         or (v_item->>'amount_minor') !~ '^[0-9]{1,18}$'
         or (v_item->>'minor_unit_scale') !~ '^[0-6]$'
         or (v_item->>'currency') !~ '^[A-Z]{3}$'
         or nullif(v_item->>'provider_state','') is null then
        raise exception 'rewardful_commission_invalid_normalized_fields';
      end if;

      insert into private.affiliate_provider_commissions(
        sale_id,provider_id,provider_commission_id,amount_minor,currency,
        minor_unit_scale,provider_state
      ) values (
        v_sale_id,v_provider,v_item->>'provider_commission_id',
        (v_item->>'amount_minor')::bigint,v_item->>'currency',
        (v_item->>'minor_unit_scale')::smallint,v_item->>'provider_state'
      ) on conflict(provider_id,provider_commission_id) do nothing
      returning id into v_commission_id;

      if v_commission_id is null then
        select * into v_commission from private.affiliate_provider_commissions c
        where c.provider_id=v_provider
          and c.provider_commission_id=v_item->>'provider_commission_id'
        for update;
        if v_commission.sale_id<>v_sale_id
           or v_commission.amount_minor<>(v_item->>'amount_minor')::bigint
           or v_commission.currency<>v_item->>'currency'
           or v_commission.minor_unit_scale<>(v_item->>'minor_unit_scale')::smallint then
          raise exception 'rewardful_commission_financial_basis_conflict';
        end if;
      end if;
    end loop;

  elsif v_kind='sale_adjustment' then
    if (p_normalized_event - array[
      'kind','provider_sale_id','provider_adjustment_id','adjustment_type',
      'amount_minor','currency','minor_unit_scale','effective_at'
    ]) <> '{}'::jsonb then
      raise exception 'rewardful_sale_adjustment_unknown_fields';
    end if;
    if nullif(p_normalized_event->>'provider_sale_id','') is null
       or nullif(p_normalized_event->>'provider_adjustment_id','') is null
       or p_normalized_event->>'adjustment_type' not in ('refund','reversal','correction')
       or (p_normalized_event->>'amount_minor') !~ '^[1-9][0-9]{0,17}$'
       or (p_normalized_event->>'currency') !~ '^[A-Z]{3}$'
       or (p_normalized_event->>'minor_unit_scale') !~ '^[0-6]$' then
      raise exception 'rewardful_sale_adjustment_invalid_fields';
    end if;

    select * into v_sale from private.affiliate_provider_sales s
    where s.provider_id=v_provider and s.provider_sale_id=p_normalized_event->>'provider_sale_id'
    for key share;
    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='sale_mapping_missing',processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,'sale_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_sale_adjustments(
      sale_id,provider_id,provider_adjustment_id,adjustment_type,amount_minor,
      currency,minor_unit_scale,source_event_id,effective_at
    ) values (
      v_sale.id,v_provider,p_normalized_event->>'provider_adjustment_id',
      p_normalized_event->>'adjustment_type',(p_normalized_event->>'amount_minor')::bigint,
      p_normalized_event->>'currency',(p_normalized_event->>'minor_unit_scale')::smallint,
      p_provider_event_id,nullif(p_normalized_event->>'effective_at','')::timestamptz
    ) on conflict(provider_id,provider_adjustment_id) do nothing
    returning id into v_adjustment_id;

    if v_adjustment_id is null then
      select * into v_existing_sale_adjustment
      from private.affiliate_sale_adjustments a
      where a.provider_id=v_provider
        and a.provider_adjustment_id=p_normalized_event->>'provider_adjustment_id'
      for key share;
      if v_existing_sale_adjustment.sale_id<>v_sale.id
         or v_existing_sale_adjustment.adjustment_type<>p_normalized_event->>'adjustment_type'
         or v_existing_sale_adjustment.amount_minor<>(p_normalized_event->>'amount_minor')::bigint
         or v_existing_sale_adjustment.currency<>p_normalized_event->>'currency'
         or v_existing_sale_adjustment.minor_unit_scale<>(p_normalized_event->>'minor_unit_scale')::smallint then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='sale_adjustment_identity_conflict',processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,'sale_adjustment_identity_conflict'::text;
        return;
      end if;
    end if;

  elsif v_kind='commission_adjustment' then
    if (p_normalized_event - array[
      'kind','provider_commission_id','provider_adjustment_id','adjustment_type',
      'amount_minor','currency','minor_unit_scale','provider_state','effective_at'
    ]) <> '{}'::jsonb then
      raise exception 'rewardful_commission_adjustment_unknown_fields';
    end if;
    if nullif(p_normalized_event->>'provider_commission_id','') is null
       or nullif(p_normalized_event->>'provider_adjustment_id','') is null
       or p_normalized_event->>'adjustment_type' not in ('refund','reversal','correction')
       or (p_normalized_event->>'amount_minor') !~ '^[1-9][0-9]{0,17}$'
       or (p_normalized_event->>'currency') !~ '^[A-Z]{3}$'
       or (p_normalized_event->>'minor_unit_scale') !~ '^[0-6]$' then
      raise exception 'rewardful_commission_adjustment_invalid_fields';
    end if;

    select * into v_commission from private.affiliate_provider_commissions c
    where c.provider_id=v_provider
      and c.provider_commission_id=p_normalized_event->>'provider_commission_id'
    for key share;
    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='commission_mapping_missing',processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,'commission_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_commission_adjustments(
      commission_id,provider_id,provider_adjustment_id,adjustment_type,amount_minor,
      currency,minor_unit_scale,provider_state,source_event_id,effective_at
    ) values (
      v_commission.id,v_provider,p_normalized_event->>'provider_adjustment_id',
      p_normalized_event->>'adjustment_type',(p_normalized_event->>'amount_minor')::bigint,
      p_normalized_event->>'currency',(p_normalized_event->>'minor_unit_scale')::smallint,
      p_normalized_event->>'provider_state',p_provider_event_id,
      nullif(p_normalized_event->>'effective_at','')::timestamptz
    ) on conflict(provider_id,provider_adjustment_id) do nothing
    returning id into v_adjustment_id;

    if v_adjustment_id is null then
      select * into v_existing_commission_adjustment
      from private.affiliate_commission_adjustments a
      where a.provider_id=v_provider
        and a.provider_adjustment_id=p_normalized_event->>'provider_adjustment_id'
      for key share;
      if v_existing_commission_adjustment.commission_id<>v_commission.id
         or v_existing_commission_adjustment.adjustment_type<>p_normalized_event->>'adjustment_type'
         or v_existing_commission_adjustment.amount_minor<>(p_normalized_event->>'amount_minor')::bigint
         or v_existing_commission_adjustment.currency<>p_normalized_event->>'currency'
         or v_existing_commission_adjustment.minor_unit_scale<>(p_normalized_event->>'minor_unit_scale')::smallint then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='commission_adjustment_identity_conflict',processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,'commission_adjustment_identity_conflict'::text;
        return;
      end if;
    end if;
  end if;

  update private.affiliate_provider_event_receipts_v2
  set processing_state='processed',outcome_code='applied',processed_at=now()
  where id=v_receipt_id;

  return query select 'processed'::text,v_receipt_id,'applied'::text;
end
$$;

revoke all on function private.ingest_rewardful_event_v1(text,text,text,bytea,jsonb)
  from public,anon,authenticated;
grant execute on function private.ingest_rewardful_event_v1(text,text,text,bytea,jsonb)
  to service_role;

       or nullif(p_normalized_event->>'provider_state','') is null then
      raise exception 'rewardful_sale_invalid_financial_fields';
    end if;

    v_amount := (p_normalized_event->>'amount_minor')::bigint;
    v_currency := p_normalized_event->>'currency';
    v_scale := (p_normalized_event->>'minor_unit_scale')::smallint;

    select * into v_attribution
    from private.affiliate_provider_referral_attributions a
    where a.provider_id=v_provider
      and a.provider_referral_id=p_normalized_event->>'provider_referral_id'
      and a.verification_state='verified'
    for key share;

    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='verified_referral_mapping_missing',
          processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,
        'verified_referral_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_provider_sales(
      provider_id,provider_sale_id,referral_attribution_id,click_id,
      workspace_id,direction_id,amount_minor,currency,minor_unit_scale,
      provider_state,occurred_at,provider_updated_at
    ) values (
      v_provider,p_normalized_event->>'provider_sale_id',v_attribution.id,
      v_attribution.click_id,v_attribution.workspace_id,v_attribution.direction_id,
      v_amount,v_currency,v_scale,p_normalized_event->>'provider_state',
      nullif(p_normalized_event->>'occurred_at','')::timestamptz,
      nullif(p_normalized_event->>'provider_updated_at','')::timestamptz
    )
    on conflict(provider_id,provider_sale_id) do nothing
    returning id into v_sale_id;

    if v_sale_id is null then
      select * into v_sale from private.affiliate_provider_sales s
      where s.provider_id=v_provider
        and s.provider_sale_id=p_normalized_event->>'provider_sale_id'
      for update;
      if v_sale.amount_minor<>v_amount or v_sale.currency<>v_currency
         or v_sale.minor_unit_scale<>v_scale
         or v_sale.referral_attribution_id<>v_attribution.id then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='sale_financial_basis_or_attribution_conflict',
            processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,
          'sale_financial_basis_or_attribution_conflict'::text;
        return;
      end if;
      v_sale_id:=v_sale.id;
    end if;

    for v_item in select value from jsonb_array_elements(
      coalesce(p_normalized_event->'commissions','[]'::jsonb)
    )
    loop
      v_count:=v_count+1;
      if jsonb_typeof(v_item)<>'object'
         or (v_item - array['provider_commission_id','amount_minor','currency',
                           'minor_unit_scale','provider_state'])<>'{}'::jsonb
         or nullif(v_item->>'provider_commission_id','') is null
         or length(v_item->>'provider_commission_id')>180
         or (v_item->>'amount_minor') !~ '^[0-9]{1,18}$'
         or (v_item->>'minor_unit_scale') !~ '^[0-6]$'
         or (v_item->>'currency') !~ '^[A-Z]{3}$'
         or nullif(v_item->>'provider_state','') is null then
        raise exception 'rewardful_commission_invalid_normalized_fields';
      end if;

      insert into private.affiliate_provider_commissions(
        sale_id,provider_id,provider_commission_id,amount_minor,currency,
        minor_unit_scale,provider_state
      ) values (
        v_sale_id,v_provider,v_item->>'provider_commission_id',
        (v_item->>'amount_minor')::bigint,v_item->>'currency',
        (v_item->>'minor_unit_scale')::smallint,v_item->>'provider_state'
      ) on conflict(provider_id,provider_commission_id) do nothing
      returning id into v_commission_id;

      if v_commission_id is null then
        select * into v_commission from private.affiliate_provider_commissions c
        where c.provider_id=v_provider
          and c.provider_commission_id=v_item->>'provider_commission_id'
        for update;
        if v_commission.sale_id<>v_sale_id
           or v_commission.amount_minor<>(v_item->>'amount_minor')::bigint
           or v_commission.currency<>v_item->>'currency'
           or v_commission.minor_unit_scale<>(v_item->>'minor_unit_scale')::smallint then
          raise exception 'rewardful_commission_financial_basis_conflict';
        end if;
      end if;
    end loop;

  elsif v_kind='sale_adjustment' then
    if (p_normalized_event - array[
      'kind','provider_sale_id','provider_adjustment_id','adjustment_type',
      'amount_minor','currency','minor_unit_scale','effective_at'
    ]) <> '{}'::jsonb then
      raise exception 'rewardful_sale_adjustment_unknown_fields';
    end if;
    if nullif(p_normalized_event->>'provider_sale_id','') is null
       or nullif(p_normalized_event->>'provider_adjustment_id','') is null
       or p_normalized_event->>'adjustment_type' not in ('refund','reversal','correction')
       or (p_normalized_event->>'amount_minor') !~ '^[1-9][0-9]{0,17}$'
       or (p_normalized_event->>'currency') !~ '^[A-Z]{3}$'
       or (p_normalized_event->>'minor_unit_scale') !~ '^[0-6]$' then
      raise exception 'rewardful_sale_adjustment_invalid_fields';
    end if;

    select * into v_sale from private.affiliate_provider_sales s
    where s.provider_id=v_provider and s.provider_sale_id=p_normalized_event->>'provider_sale_id'
    for key share;
    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='sale_mapping_missing',processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,'sale_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_sale_adjustments(
      sale_id,provider_id,provider_adjustment_id,adjustment_type,amount_minor,
      currency,minor_unit_scale,source_event_id,effective_at
    ) values (
      v_sale.id,v_provider,p_normalized_event->>'provider_adjustment_id',
      p_normalized_event->>'adjustment_type',(p_normalized_event->>'amount_minor')::bigint,
      p_normalized_event->>'currency',(p_normalized_event->>'minor_unit_scale')::smallint,
      p_provider_event_id,nullif(p_normalized_event->>'effective_at','')::timestamptz
    ) on conflict(provider_id,provider_adjustment_id) do nothing
    returning id into v_adjustment_id;

    if v_adjustment_id is null then
      select * into v_existing_sale_adjustment
      from private.affiliate_sale_adjustments a
      where a.provider_id=v_provider
        and a.provider_adjustment_id=p_normalized_event->>'provider_adjustment_id'
      for key share;
      if v_existing_sale_adjustment.sale_id<>v_sale.id
         or v_existing_sale_adjustment.adjustment_type<>p_normalized_event->>'adjustment_type'
         or v_existing_sale_adjustment.amount_minor<>(p_normalized_event->>'amount_minor')::bigint
         or v_existing_sale_adjustment.currency<>p_normalized_event->>'currency'
         or v_existing_sale_adjustment.minor_unit_scale<>(p_normalized_event->>'minor_unit_scale')::smallint then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='sale_adjustment_identity_conflict',processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,'sale_adjustment_identity_conflict'::text;
        return;
      end if;
    end if;

  elsif v_kind='commission_adjustment' then
    if (p_normalized_event - array[
      'kind','provider_commission_id','provider_adjustment_id','adjustment_type',
      'amount_minor','currency','minor_unit_scale','provider_state','effective_at'
    ]) <> '{}'::jsonb then
      raise exception 'rewardful_commission_adjustment_unknown_fields';
    end if;
    if nullif(p_normalized_event->>'provider_commission_id','') is null
       or nullif(p_normalized_event->>'provider_adjustment_id','') is null
       or p_normalized_event->>'adjustment_type' not in ('refund','reversal','correction')
       or (p_normalized_event->>'amount_minor') !~ '^[1-9][0-9]{0,17}$'
       or (p_normalized_event->>'currency') !~ '^[A-Z]{3}$'
       or (p_normalized_event->>'minor_unit_scale') !~ '^[0-6]$' then
      raise exception 'rewardful_commission_adjustment_invalid_fields';
    end if;

    select * into v_commission from private.affiliate_provider_commissions c
    where c.provider_id=v_provider
      and c.provider_commission_id=p_normalized_event->>'provider_commission_id'
    for key share;
    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='commission_mapping_missing',processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,'commission_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_commission_adjustments(
      commission_id,provider_id,provider_adjustment_id,adjustment_type,amount_minor,
      currency,minor_unit_scale,provider_state,source_event_id,effective_at
    ) values (
      v_commission.id,v_provider,p_normalized_event->>'provider_adjustment_id',
      p_normalized_event->>'adjustment_type',(p_normalized_event->>'amount_minor')::bigint,
      p_normalized_event->>'currency',(p_normalized_event->>'minor_unit_scale')::smallint,
      p_normalized_event->>'provider_state',p_provider_event_id,
      nullif(p_normalized_event->>'effective_at','')::timestamptz
    ) on conflict(provider_id,provider_adjustment_id) do nothing
    returning id into v_adjustment_id;

    if v_adjustment_id is null then
      select * into v_existing_commission_adjustment
      from private.affiliate_commission_adjustments a
      where a.provider_id=v_provider
        and a.provider_adjustment_id=p_normalized_event->>'provider_adjustment_id'
      for key share;
      if v_existing_commission_adjustment.commission_id<>v_commission.id
         or v_existing_commission_adjustment.adjustment_type<>p_normalized_event->>'adjustment_type'
         or v_existing_commission_adjustment.amount_minor<>(p_normalized_event->>'amount_minor')::bigint
         or v_existing_commission_adjustment.currency<>p_normalized_event->>'currency'
         or v_existing_commission_adjustment.minor_unit_scale<>(p_normalized_event->>'minor_unit_scale')::smallint then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='commission_adjustment_identity_conflict',processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,'commission_adjustment_identity_conflict'::text;
        return;
      end if;
    end if;
  end if;

  update private.affiliate_provider_event_receipts_v2
  set processing_state='processed',outcome_code='applied',processed_at=now()
  where id=v_receipt_id;

  return query select 'processed'::text,v_receipt_id,'applied'::text;
end
$$;

revoke all on function private.ingest_rewardful_event_v1(text,text,text,bytea,jsonb)
  from public,anon,authenticated;
grant execute on function private.ingest_rewardful_event_v1(text,text,text,bytea,jsonb)
  to service_role;

         or v_item->>'currency' is null
         or (v_item->>'currency') !~ '^[A-Z]{3}
        raise exception 'rewardful_commission_invalid_normalized_fields';
      end if;

      insert into private.affiliate_provider_commissions(
        sale_id,provider_id,provider_commission_id,amount_minor,currency,
        minor_unit_scale,provider_state
      ) values (
        v_sale_id,v_provider,v_item->>'provider_commission_id',
        (v_item->>'amount_minor')::bigint,v_item->>'currency',
        (v_item->>'minor_unit_scale')::smallint,v_item->>'provider_state'
      ) on conflict(provider_id,provider_commission_id) do nothing
      returning id into v_commission_id;

      if v_commission_id is null then
        select * into v_commission from private.affiliate_provider_commissions c
        where c.provider_id=v_provider
          and c.provider_commission_id=v_item->>'provider_commission_id'
        for update;
        if v_commission.sale_id<>v_sale_id
           or v_commission.amount_minor<>(v_item->>'amount_minor')::bigint
           or v_commission.currency<>v_item->>'currency'
           or v_commission.minor_unit_scale<>(v_item->>'minor_unit_scale')::smallint then
          raise exception 'rewardful_commission_financial_basis_conflict';
        end if;
      end if;
    end loop;

  elsif v_kind='sale_adjustment' then
    if (p_normalized_event - array[
      'kind','provider_sale_id','provider_adjustment_id','adjustment_type',
      'amount_minor','currency','minor_unit_scale','effective_at'
    ]) <> '{}'::jsonb then
      raise exception 'rewardful_sale_adjustment_unknown_fields';
    end if;
    if nullif(p_normalized_event->>'provider_sale_id','') is null
       or nullif(p_normalized_event->>'provider_adjustment_id','') is null
       or p_normalized_event->>'adjustment_type' not in ('refund','reversal','correction')
       or (p_normalized_event->>'amount_minor') !~ '^[1-9][0-9]{0,17}$'
       or (p_normalized_event->>'currency') !~ '^[A-Z]{3}$'
       or (p_normalized_event->>'minor_unit_scale') !~ '^[0-6]$' then
      raise exception 'rewardful_sale_adjustment_invalid_fields';
    end if;

    select * into v_sale from private.affiliate_provider_sales s
    where s.provider_id=v_provider and s.provider_sale_id=p_normalized_event->>'provider_sale_id'
    for key share;
    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='sale_mapping_missing',processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,'sale_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_sale_adjustments(
      sale_id,provider_id,provider_adjustment_id,adjustment_type,amount_minor,
      currency,minor_unit_scale,source_event_id,effective_at
    ) values (
      v_sale.id,v_provider,p_normalized_event->>'provider_adjustment_id',
      p_normalized_event->>'adjustment_type',(p_normalized_event->>'amount_minor')::bigint,
      p_normalized_event->>'currency',(p_normalized_event->>'minor_unit_scale')::smallint,
      p_provider_event_id,nullif(p_normalized_event->>'effective_at','')::timestamptz
    ) on conflict(provider_id,provider_adjustment_id) do nothing
    returning id into v_adjustment_id;

    if v_adjustment_id is null then
      select * into v_existing_sale_adjustment
      from private.affiliate_sale_adjustments a
      where a.provider_id=v_provider
        and a.provider_adjustment_id=p_normalized_event->>'provider_adjustment_id'
      for key share;
      if v_existing_sale_adjustment.sale_id<>v_sale.id
         or v_existing_sale_adjustment.adjustment_type<>p_normalized_event->>'adjustment_type'
         or v_existing_sale_adjustment.amount_minor<>(p_normalized_event->>'amount_minor')::bigint
         or v_existing_sale_adjustment.currency<>p_normalized_event->>'currency'
         or v_existing_sale_adjustment.minor_unit_scale<>(p_normalized_event->>'minor_unit_scale')::smallint then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='sale_adjustment_identity_conflict',processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,'sale_adjustment_identity_conflict'::text;
        return;
      end if;
    end if;

  elsif v_kind='commission_adjustment' then
    if (p_normalized_event - array[
      'kind','provider_commission_id','provider_adjustment_id','adjustment_type',
      'amount_minor','currency','minor_unit_scale','provider_state','effective_at'
    ]) <> '{}'::jsonb then
      raise exception 'rewardful_commission_adjustment_unknown_fields';
    end if;
    if nullif(p_normalized_event->>'provider_commission_id','') is null
       or nullif(p_normalized_event->>'provider_adjustment_id','') is null
       or p_normalized_event->>'adjustment_type' not in ('refund','reversal','correction')
       or (p_normalized_event->>'amount_minor') !~ '^[1-9][0-9]{0,17}$'
       or (p_normalized_event->>'currency') !~ '^[A-Z]{3}$'
       or (p_normalized_event->>'minor_unit_scale') !~ '^[0-6]$' then
      raise exception 'rewardful_commission_adjustment_invalid_fields';
    end if;

    select * into v_commission from private.affiliate_provider_commissions c
    where c.provider_id=v_provider
      and c.provider_commission_id=p_normalized_event->>'provider_commission_id'
    for key share;
    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='commission_mapping_missing',processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,'commission_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_commission_adjustments(
      commission_id,provider_id,provider_adjustment_id,adjustment_type,amount_minor,
      currency,minor_unit_scale,provider_state,source_event_id,effective_at
    ) values (
      v_commission.id,v_provider,p_normalized_event->>'provider_adjustment_id',
      p_normalized_event->>'adjustment_type',(p_normalized_event->>'amount_minor')::bigint,
      p_normalized_event->>'currency',(p_normalized_event->>'minor_unit_scale')::smallint,
      p_normalized_event->>'provider_state',p_provider_event_id,
      nullif(p_normalized_event->>'effective_at','')::timestamptz
    ) on conflict(provider_id,provider_adjustment_id) do nothing
    returning id into v_adjustment_id;

    if v_adjustment_id is null then
      select * into v_existing_commission_adjustment
      from private.affiliate_commission_adjustments a
      where a.provider_id=v_provider
        and a.provider_adjustment_id=p_normalized_event->>'provider_adjustment_id'
      for key share;
      if v_existing_commission_adjustment.commission_id<>v_commission.id
         or v_existing_commission_adjustment.adjustment_type<>p_normalized_event->>'adjustment_type'
         or v_existing_commission_adjustment.amount_minor<>(p_normalized_event->>'amount_minor')::bigint
         or v_existing_commission_adjustment.currency<>p_normalized_event->>'currency'
         or v_existing_commission_adjustment.minor_unit_scale<>(p_normalized_event->>'minor_unit_scale')::smallint then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='commission_adjustment_identity_conflict',processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,'commission_adjustment_identity_conflict'::text;
        return;
      end if;
    end if;
  end if;

  update private.affiliate_provider_event_receipts_v2
  set processing_state='processed',outcome_code='applied',processed_at=now()
  where id=v_receipt_id;

  return query select 'processed'::text,v_receipt_id,'applied'::text;
end
$$;

revoke all on function private.ingest_rewardful_event_v1(text,text,text,bytea,jsonb)
  from public,anon,authenticated;
grant execute on function private.ingest_rewardful_event_v1(text,text,text,bytea,jsonb)
  to service_role;

       or p_normalized_event->>'minor_unit_scale' is null
       or (p_normalized_event->>'minor_unit_scale') !~ '^[0-6]
      raise exception 'rewardful_sale_invalid_financial_fields';
    end if;

    v_amount := (p_normalized_event->>'amount_minor')::bigint;
    v_currency := p_normalized_event->>'currency';
    v_scale := (p_normalized_event->>'minor_unit_scale')::smallint;

    select * into v_attribution
    from private.affiliate_provider_referral_attributions a
    where a.provider_id=v_provider
      and a.provider_referral_id=p_normalized_event->>'provider_referral_id'
      and a.verification_state='verified'
    for key share;

    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='verified_referral_mapping_missing',
          processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,
        'verified_referral_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_provider_sales(
      provider_id,provider_sale_id,referral_attribution_id,click_id,
      workspace_id,direction_id,amount_minor,currency,minor_unit_scale,
      provider_state,occurred_at,provider_updated_at
    ) values (
      v_provider,p_normalized_event->>'provider_sale_id',v_attribution.id,
      v_attribution.click_id,v_attribution.workspace_id,v_attribution.direction_id,
      v_amount,v_currency,v_scale,p_normalized_event->>'provider_state',
      nullif(p_normalized_event->>'occurred_at','')::timestamptz,
      nullif(p_normalized_event->>'provider_updated_at','')::timestamptz
    )
    on conflict(provider_id,provider_sale_id) do nothing
    returning id into v_sale_id;

    if v_sale_id is null then
      select * into v_sale from private.affiliate_provider_sales s
      where s.provider_id=v_provider
        and s.provider_sale_id=p_normalized_event->>'provider_sale_id'
      for update;
      if v_sale.amount_minor<>v_amount or v_sale.currency<>v_currency
         or v_sale.minor_unit_scale<>v_scale
         or v_sale.referral_attribution_id<>v_attribution.id then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='sale_financial_basis_or_attribution_conflict',
            processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,
          'sale_financial_basis_or_attribution_conflict'::text;
        return;
      end if;
      v_sale_id:=v_sale.id;
    end if;

    for v_item in select value from jsonb_array_elements(
      coalesce(p_normalized_event->'commissions','[]'::jsonb)
    )
    loop
      v_count:=v_count+1;
      if jsonb_typeof(v_item)<>'object'
         or (v_item - array['provider_commission_id','amount_minor','currency',
                           'minor_unit_scale','provider_state'])<>'{}'::jsonb
         or nullif(v_item->>'provider_commission_id','') is null
         or length(v_item->>'provider_commission_id')>180
         or (v_item->>'amount_minor') !~ '^[0-9]{1,18}$'
         or (v_item->>'minor_unit_scale') !~ '^[0-6]$'
         or (v_item->>'currency') !~ '^[A-Z]{3}$'
         or nullif(v_item->>'provider_state','') is null then
        raise exception 'rewardful_commission_invalid_normalized_fields';
      end if;

      insert into private.affiliate_provider_commissions(
        sale_id,provider_id,provider_commission_id,amount_minor,currency,
        minor_unit_scale,provider_state
      ) values (
        v_sale_id,v_provider,v_item->>'provider_commission_id',
        (v_item->>'amount_minor')::bigint,v_item->>'currency',
        (v_item->>'minor_unit_scale')::smallint,v_item->>'provider_state'
      ) on conflict(provider_id,provider_commission_id) do nothing
      returning id into v_commission_id;

      if v_commission_id is null then
        select * into v_commission from private.affiliate_provider_commissions c
        where c.provider_id=v_provider
          and c.provider_commission_id=v_item->>'provider_commission_id'
        for update;
        if v_commission.sale_id<>v_sale_id
           or v_commission.amount_minor<>(v_item->>'amount_minor')::bigint
           or v_commission.currency<>v_item->>'currency'
           or v_commission.minor_unit_scale<>(v_item->>'minor_unit_scale')::smallint then
          raise exception 'rewardful_commission_financial_basis_conflict';
        end if;
      end if;
    end loop;

  elsif v_kind='sale_adjustment' then
    if (p_normalized_event - array[
      'kind','provider_sale_id','provider_adjustment_id','adjustment_type',
      'amount_minor','currency','minor_unit_scale','effective_at'
    ]) <> '{}'::jsonb then
      raise exception 'rewardful_sale_adjustment_unknown_fields';
    end if;
    if nullif(p_normalized_event->>'provider_sale_id','') is null
       or nullif(p_normalized_event->>'provider_adjustment_id','') is null
       or p_normalized_event->>'adjustment_type' not in ('refund','reversal','correction')
       or (p_normalized_event->>'amount_minor') !~ '^[1-9][0-9]{0,17}$'
       or (p_normalized_event->>'currency') !~ '^[A-Z]{3}$'
       or (p_normalized_event->>'minor_unit_scale') !~ '^[0-6]$' then
      raise exception 'rewardful_sale_adjustment_invalid_fields';
    end if;

    select * into v_sale from private.affiliate_provider_sales s
    where s.provider_id=v_provider and s.provider_sale_id=p_normalized_event->>'provider_sale_id'
    for key share;
    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='sale_mapping_missing',processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,'sale_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_sale_adjustments(
      sale_id,provider_id,provider_adjustment_id,adjustment_type,amount_minor,
      currency,minor_unit_scale,source_event_id,effective_at
    ) values (
      v_sale.id,v_provider,p_normalized_event->>'provider_adjustment_id',
      p_normalized_event->>'adjustment_type',(p_normalized_event->>'amount_minor')::bigint,
      p_normalized_event->>'currency',(p_normalized_event->>'minor_unit_scale')::smallint,
      p_provider_event_id,nullif(p_normalized_event->>'effective_at','')::timestamptz
    ) on conflict(provider_id,provider_adjustment_id) do nothing
    returning id into v_adjustment_id;

    if v_adjustment_id is null then
      select * into v_existing_sale_adjustment
      from private.affiliate_sale_adjustments a
      where a.provider_id=v_provider
        and a.provider_adjustment_id=p_normalized_event->>'provider_adjustment_id'
      for key share;
      if v_existing_sale_adjustment.sale_id<>v_sale.id
         or v_existing_sale_adjustment.adjustment_type<>p_normalized_event->>'adjustment_type'
         or v_existing_sale_adjustment.amount_minor<>(p_normalized_event->>'amount_minor')::bigint
         or v_existing_sale_adjustment.currency<>p_normalized_event->>'currency'
         or v_existing_sale_adjustment.minor_unit_scale<>(p_normalized_event->>'minor_unit_scale')::smallint then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='sale_adjustment_identity_conflict',processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,'sale_adjustment_identity_conflict'::text;
        return;
      end if;
    end if;

  elsif v_kind='commission_adjustment' then
    if (p_normalized_event - array[
      'kind','provider_commission_id','provider_adjustment_id','adjustment_type',
      'amount_minor','currency','minor_unit_scale','provider_state','effective_at'
    ]) <> '{}'::jsonb then
      raise exception 'rewardful_commission_adjustment_unknown_fields';
    end if;
    if nullif(p_normalized_event->>'provider_commission_id','') is null
       or nullif(p_normalized_event->>'provider_adjustment_id','') is null
       or p_normalized_event->>'adjustment_type' not in ('refund','reversal','correction')
       or (p_normalized_event->>'amount_minor') !~ '^[1-9][0-9]{0,17}$'
       or (p_normalized_event->>'currency') !~ '^[A-Z]{3}$'
       or (p_normalized_event->>'minor_unit_scale') !~ '^[0-6]$' then
      raise exception 'rewardful_commission_adjustment_invalid_fields';
    end if;

    select * into v_commission from private.affiliate_provider_commissions c
    where c.provider_id=v_provider
      and c.provider_commission_id=p_normalized_event->>'provider_commission_id'
    for key share;
    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='commission_mapping_missing',processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,'commission_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_commission_adjustments(
      commission_id,provider_id,provider_adjustment_id,adjustment_type,amount_minor,
      currency,minor_unit_scale,provider_state,source_event_id,effective_at
    ) values (
      v_commission.id,v_provider,p_normalized_event->>'provider_adjustment_id',
      p_normalized_event->>'adjustment_type',(p_normalized_event->>'amount_minor')::bigint,
      p_normalized_event->>'currency',(p_normalized_event->>'minor_unit_scale')::smallint,
      p_normalized_event->>'provider_state',p_provider_event_id,
      nullif(p_normalized_event->>'effective_at','')::timestamptz
    ) on conflict(provider_id,provider_adjustment_id) do nothing
    returning id into v_adjustment_id;

    if v_adjustment_id is null then
      select * into v_existing_commission_adjustment
      from private.affiliate_commission_adjustments a
      where a.provider_id=v_provider
        and a.provider_adjustment_id=p_normalized_event->>'provider_adjustment_id'
      for key share;
      if v_existing_commission_adjustment.commission_id<>v_commission.id
         or v_existing_commission_adjustment.adjustment_type<>p_normalized_event->>'adjustment_type'
         or v_existing_commission_adjustment.amount_minor<>(p_normalized_event->>'amount_minor')::bigint
         or v_existing_commission_adjustment.currency<>p_normalized_event->>'currency'
         or v_existing_commission_adjustment.minor_unit_scale<>(p_normalized_event->>'minor_unit_scale')::smallint then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='commission_adjustment_identity_conflict',processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,'commission_adjustment_identity_conflict'::text;
        return;
      end if;
    end if;
  end if;

  update private.affiliate_provider_event_receipts_v2
  set processing_state='processed',outcome_code='applied',processed_at=now()
  where id=v_receipt_id;

  return query select 'processed'::text,v_receipt_id,'applied'::text;
end
$$;

revoke all on function private.ingest_rewardful_event_v1(text,text,text,bytea,jsonb)
  from public,anon,authenticated;
grant execute on function private.ingest_rewardful_event_v1(text,text,text,bytea,jsonb)
  to service_role;

       or p_normalized_event->>'currency' is null
       or (p_normalized_event->>'currency') !~ '^[A-Z]{3}
      raise exception 'rewardful_sale_invalid_financial_fields';
    end if;

    v_amount := (p_normalized_event->>'amount_minor')::bigint;
    v_currency := p_normalized_event->>'currency';
    v_scale := (p_normalized_event->>'minor_unit_scale')::smallint;

    select * into v_attribution
    from private.affiliate_provider_referral_attributions a
    where a.provider_id=v_provider
      and a.provider_referral_id=p_normalized_event->>'provider_referral_id'
      and a.verification_state='verified'
    for key share;

    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='verified_referral_mapping_missing',
          processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,
        'verified_referral_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_provider_sales(
      provider_id,provider_sale_id,referral_attribution_id,click_id,
      workspace_id,direction_id,amount_minor,currency,minor_unit_scale,
      provider_state,occurred_at,provider_updated_at
    ) values (
      v_provider,p_normalized_event->>'provider_sale_id',v_attribution.id,
      v_attribution.click_id,v_attribution.workspace_id,v_attribution.direction_id,
      v_amount,v_currency,v_scale,p_normalized_event->>'provider_state',
      nullif(p_normalized_event->>'occurred_at','')::timestamptz,
      nullif(p_normalized_event->>'provider_updated_at','')::timestamptz
    )
    on conflict(provider_id,provider_sale_id) do nothing
    returning id into v_sale_id;

    if v_sale_id is null then
      select * into v_sale from private.affiliate_provider_sales s
      where s.provider_id=v_provider
        and s.provider_sale_id=p_normalized_event->>'provider_sale_id'
      for update;
      if v_sale.amount_minor<>v_amount or v_sale.currency<>v_currency
         or v_sale.minor_unit_scale<>v_scale
         or v_sale.referral_attribution_id<>v_attribution.id then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='sale_financial_basis_or_attribution_conflict',
            processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,
          'sale_financial_basis_or_attribution_conflict'::text;
        return;
      end if;
      v_sale_id:=v_sale.id;
    end if;

    for v_item in select value from jsonb_array_elements(
      coalesce(p_normalized_event->'commissions','[]'::jsonb)
    )
    loop
      v_count:=v_count+1;
      if jsonb_typeof(v_item)<>'object'
         or (v_item - array['provider_commission_id','amount_minor','currency',
                           'minor_unit_scale','provider_state'])<>'{}'::jsonb
         or nullif(v_item->>'provider_commission_id','') is null
         or length(v_item->>'provider_commission_id')>180
         or (v_item->>'amount_minor') !~ '^[0-9]{1,18}$'
         or (v_item->>'minor_unit_scale') !~ '^[0-6]$'
         or (v_item->>'currency') !~ '^[A-Z]{3}$'
         or nullif(v_item->>'provider_state','') is null then
        raise exception 'rewardful_commission_invalid_normalized_fields';
      end if;

      insert into private.affiliate_provider_commissions(
        sale_id,provider_id,provider_commission_id,amount_minor,currency,
        minor_unit_scale,provider_state
      ) values (
        v_sale_id,v_provider,v_item->>'provider_commission_id',
        (v_item->>'amount_minor')::bigint,v_item->>'currency',
        (v_item->>'minor_unit_scale')::smallint,v_item->>'provider_state'
      ) on conflict(provider_id,provider_commission_id) do nothing
      returning id into v_commission_id;

      if v_commission_id is null then
        select * into v_commission from private.affiliate_provider_commissions c
        where c.provider_id=v_provider
          and c.provider_commission_id=v_item->>'provider_commission_id'
        for update;
        if v_commission.sale_id<>v_sale_id
           or v_commission.amount_minor<>(v_item->>'amount_minor')::bigint
           or v_commission.currency<>v_item->>'currency'
           or v_commission.minor_unit_scale<>(v_item->>'minor_unit_scale')::smallint then
          raise exception 'rewardful_commission_financial_basis_conflict';
        end if;
      end if;
    end loop;

  elsif v_kind='sale_adjustment' then
    if (p_normalized_event - array[
      'kind','provider_sale_id','provider_adjustment_id','adjustment_type',
      'amount_minor','currency','minor_unit_scale','effective_at'
    ]) <> '{}'::jsonb then
      raise exception 'rewardful_sale_adjustment_unknown_fields';
    end if;
    if nullif(p_normalized_event->>'provider_sale_id','') is null
       or nullif(p_normalized_event->>'provider_adjustment_id','') is null
       or p_normalized_event->>'adjustment_type' not in ('refund','reversal','correction')
       or (p_normalized_event->>'amount_minor') !~ '^[1-9][0-9]{0,17}$'
       or (p_normalized_event->>'currency') !~ '^[A-Z]{3}$'
       or (p_normalized_event->>'minor_unit_scale') !~ '^[0-6]$' then
      raise exception 'rewardful_sale_adjustment_invalid_fields';
    end if;

    select * into v_sale from private.affiliate_provider_sales s
    where s.provider_id=v_provider and s.provider_sale_id=p_normalized_event->>'provider_sale_id'
    for key share;
    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='sale_mapping_missing',processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,'sale_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_sale_adjustments(
      sale_id,provider_id,provider_adjustment_id,adjustment_type,amount_minor,
      currency,minor_unit_scale,source_event_id,effective_at
    ) values (
      v_sale.id,v_provider,p_normalized_event->>'provider_adjustment_id',
      p_normalized_event->>'adjustment_type',(p_normalized_event->>'amount_minor')::bigint,
      p_normalized_event->>'currency',(p_normalized_event->>'minor_unit_scale')::smallint,
      p_provider_event_id,nullif(p_normalized_event->>'effective_at','')::timestamptz
    ) on conflict(provider_id,provider_adjustment_id) do nothing
    returning id into v_adjustment_id;

    if v_adjustment_id is null then
      select * into v_existing_sale_adjustment
      from private.affiliate_sale_adjustments a
      where a.provider_id=v_provider
        and a.provider_adjustment_id=p_normalized_event->>'provider_adjustment_id'
      for key share;
      if v_existing_sale_adjustment.sale_id<>v_sale.id
         or v_existing_sale_adjustment.adjustment_type<>p_normalized_event->>'adjustment_type'
         or v_existing_sale_adjustment.amount_minor<>(p_normalized_event->>'amount_minor')::bigint
         or v_existing_sale_adjustment.currency<>p_normalized_event->>'currency'
         or v_existing_sale_adjustment.minor_unit_scale<>(p_normalized_event->>'minor_unit_scale')::smallint then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='sale_adjustment_identity_conflict',processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,'sale_adjustment_identity_conflict'::text;
        return;
      end if;
    end if;

  elsif v_kind='commission_adjustment' then
    if (p_normalized_event - array[
      'kind','provider_commission_id','provider_adjustment_id','adjustment_type',
      'amount_minor','currency','minor_unit_scale','provider_state','effective_at'
    ]) <> '{}'::jsonb then
      raise exception 'rewardful_commission_adjustment_unknown_fields';
    end if;
    if nullif(p_normalized_event->>'provider_commission_id','') is null
       or nullif(p_normalized_event->>'provider_adjustment_id','') is null
       or p_normalized_event->>'adjustment_type' not in ('refund','reversal','correction')
       or (p_normalized_event->>'amount_minor') !~ '^[1-9][0-9]{0,17}$'
       or (p_normalized_event->>'currency') !~ '^[A-Z]{3}$'
       or (p_normalized_event->>'minor_unit_scale') !~ '^[0-6]$' then
      raise exception 'rewardful_commission_adjustment_invalid_fields';
    end if;

    select * into v_commission from private.affiliate_provider_commissions c
    where c.provider_id=v_provider
      and c.provider_commission_id=p_normalized_event->>'provider_commission_id'
    for key share;
    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='commission_mapping_missing',processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,'commission_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_commission_adjustments(
      commission_id,provider_id,provider_adjustment_id,adjustment_type,amount_minor,
      currency,minor_unit_scale,provider_state,source_event_id,effective_at
    ) values (
      v_commission.id,v_provider,p_normalized_event->>'provider_adjustment_id',
      p_normalized_event->>'adjustment_type',(p_normalized_event->>'amount_minor')::bigint,
      p_normalized_event->>'currency',(p_normalized_event->>'minor_unit_scale')::smallint,
      p_normalized_event->>'provider_state',p_provider_event_id,
      nullif(p_normalized_event->>'effective_at','')::timestamptz
    ) on conflict(provider_id,provider_adjustment_id) do nothing
    returning id into v_adjustment_id;

    if v_adjustment_id is null then
      select * into v_existing_commission_adjustment
      from private.affiliate_commission_adjustments a
      where a.provider_id=v_provider
        and a.provider_adjustment_id=p_normalized_event->>'provider_adjustment_id'
      for key share;
      if v_existing_commission_adjustment.commission_id<>v_commission.id
         or v_existing_commission_adjustment.adjustment_type<>p_normalized_event->>'adjustment_type'
         or v_existing_commission_adjustment.amount_minor<>(p_normalized_event->>'amount_minor')::bigint
         or v_existing_commission_adjustment.currency<>p_normalized_event->>'currency'
         or v_existing_commission_adjustment.minor_unit_scale<>(p_normalized_event->>'minor_unit_scale')::smallint then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='commission_adjustment_identity_conflict',processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,'commission_adjustment_identity_conflict'::text;
        return;
      end if;
    end if;
  end if;

  update private.affiliate_provider_event_receipts_v2
  set processing_state='processed',outcome_code='applied',processed_at=now()
  where id=v_receipt_id;

  return query select 'processed'::text,v_receipt_id,'applied'::text;
end
$$;

revoke all on function private.ingest_rewardful_event_v1(text,text,text,bytea,jsonb)
  from public,anon,authenticated;
grant execute on function private.ingest_rewardful_event_v1(text,text,text,bytea,jsonb)
  to service_role;

       or nullif(p_normalized_event->>'provider_state','') is null then
      raise exception 'rewardful_sale_invalid_financial_fields';
    end if;

    v_amount := (p_normalized_event->>'amount_minor')::bigint;
    v_currency := p_normalized_event->>'currency';
    v_scale := (p_normalized_event->>'minor_unit_scale')::smallint;

    select * into v_attribution
    from private.affiliate_provider_referral_attributions a
    where a.provider_id=v_provider
      and a.provider_referral_id=p_normalized_event->>'provider_referral_id'
      and a.verification_state='verified'
    for key share;

    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='verified_referral_mapping_missing',
          processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,
        'verified_referral_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_provider_sales(
      provider_id,provider_sale_id,referral_attribution_id,click_id,
      workspace_id,direction_id,amount_minor,currency,minor_unit_scale,
      provider_state,occurred_at,provider_updated_at
    ) values (
      v_provider,p_normalized_event->>'provider_sale_id',v_attribution.id,
      v_attribution.click_id,v_attribution.workspace_id,v_attribution.direction_id,
      v_amount,v_currency,v_scale,p_normalized_event->>'provider_state',
      nullif(p_normalized_event->>'occurred_at','')::timestamptz,
      nullif(p_normalized_event->>'provider_updated_at','')::timestamptz
    )
    on conflict(provider_id,provider_sale_id) do nothing
    returning id into v_sale_id;

    if v_sale_id is null then
      select * into v_sale from private.affiliate_provider_sales s
      where s.provider_id=v_provider
        and s.provider_sale_id=p_normalized_event->>'provider_sale_id'
      for update;
      if v_sale.amount_minor<>v_amount or v_sale.currency<>v_currency
         or v_sale.minor_unit_scale<>v_scale
         or v_sale.referral_attribution_id<>v_attribution.id then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='sale_financial_basis_or_attribution_conflict',
            processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,
          'sale_financial_basis_or_attribution_conflict'::text;
        return;
      end if;
      v_sale_id:=v_sale.id;
    end if;

    for v_item in select value from jsonb_array_elements(
      coalesce(p_normalized_event->'commissions','[]'::jsonb)
    )
    loop
      v_count:=v_count+1;
      if jsonb_typeof(v_item)<>'object'
         or (v_item - array['provider_commission_id','amount_minor','currency',
                           'minor_unit_scale','provider_state'])<>'{}'::jsonb
         or nullif(v_item->>'provider_commission_id','') is null
         or length(v_item->>'provider_commission_id')>180
         or (v_item->>'amount_minor') !~ '^[0-9]{1,18}$'
         or (v_item->>'minor_unit_scale') !~ '^[0-6]$'
         or (v_item->>'currency') !~ '^[A-Z]{3}$'
         or nullif(v_item->>'provider_state','') is null then
        raise exception 'rewardful_commission_invalid_normalized_fields';
      end if;

      insert into private.affiliate_provider_commissions(
        sale_id,provider_id,provider_commission_id,amount_minor,currency,
        minor_unit_scale,provider_state
      ) values (
        v_sale_id,v_provider,v_item->>'provider_commission_id',
        (v_item->>'amount_minor')::bigint,v_item->>'currency',
        (v_item->>'minor_unit_scale')::smallint,v_item->>'provider_state'
      ) on conflict(provider_id,provider_commission_id) do nothing
      returning id into v_commission_id;

      if v_commission_id is null then
        select * into v_commission from private.affiliate_provider_commissions c
        where c.provider_id=v_provider
          and c.provider_commission_id=v_item->>'provider_commission_id'
        for update;
        if v_commission.sale_id<>v_sale_id
           or v_commission.amount_minor<>(v_item->>'amount_minor')::bigint
           or v_commission.currency<>v_item->>'currency'
           or v_commission.minor_unit_scale<>(v_item->>'minor_unit_scale')::smallint then
          raise exception 'rewardful_commission_financial_basis_conflict';
        end if;
      end if;
    end loop;

  elsif v_kind='sale_adjustment' then
    if (p_normalized_event - array[
      'kind','provider_sale_id','provider_adjustment_id','adjustment_type',
      'amount_minor','currency','minor_unit_scale','effective_at'
    ]) <> '{}'::jsonb then
      raise exception 'rewardful_sale_adjustment_unknown_fields';
    end if;
    if nullif(p_normalized_event->>'provider_sale_id','') is null
       or nullif(p_normalized_event->>'provider_adjustment_id','') is null
       or p_normalized_event->>'adjustment_type' not in ('refund','reversal','correction')
       or (p_normalized_event->>'amount_minor') !~ '^[1-9][0-9]{0,17}$'
       or (p_normalized_event->>'currency') !~ '^[A-Z]{3}$'
       or (p_normalized_event->>'minor_unit_scale') !~ '^[0-6]$' then
      raise exception 'rewardful_sale_adjustment_invalid_fields';
    end if;

    select * into v_sale from private.affiliate_provider_sales s
    where s.provider_id=v_provider and s.provider_sale_id=p_normalized_event->>'provider_sale_id'
    for key share;
    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='sale_mapping_missing',processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,'sale_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_sale_adjustments(
      sale_id,provider_id,provider_adjustment_id,adjustment_type,amount_minor,
      currency,minor_unit_scale,source_event_id,effective_at
    ) values (
      v_sale.id,v_provider,p_normalized_event->>'provider_adjustment_id',
      p_normalized_event->>'adjustment_type',(p_normalized_event->>'amount_minor')::bigint,
      p_normalized_event->>'currency',(p_normalized_event->>'minor_unit_scale')::smallint,
      p_provider_event_id,nullif(p_normalized_event->>'effective_at','')::timestamptz
    ) on conflict(provider_id,provider_adjustment_id) do nothing
    returning id into v_adjustment_id;

    if v_adjustment_id is null then
      select * into v_existing_sale_adjustment
      from private.affiliate_sale_adjustments a
      where a.provider_id=v_provider
        and a.provider_adjustment_id=p_normalized_event->>'provider_adjustment_id'
      for key share;
      if v_existing_sale_adjustment.sale_id<>v_sale.id
         or v_existing_sale_adjustment.adjustment_type<>p_normalized_event->>'adjustment_type'
         or v_existing_sale_adjustment.amount_minor<>(p_normalized_event->>'amount_minor')::bigint
         or v_existing_sale_adjustment.currency<>p_normalized_event->>'currency'
         or v_existing_sale_adjustment.minor_unit_scale<>(p_normalized_event->>'minor_unit_scale')::smallint then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='sale_adjustment_identity_conflict',processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,'sale_adjustment_identity_conflict'::text;
        return;
      end if;
    end if;

  elsif v_kind='commission_adjustment' then
    if (p_normalized_event - array[
      'kind','provider_commission_id','provider_adjustment_id','adjustment_type',
      'amount_minor','currency','minor_unit_scale','provider_state','effective_at'
    ]) <> '{}'::jsonb then
      raise exception 'rewardful_commission_adjustment_unknown_fields';
    end if;
    if nullif(p_normalized_event->>'provider_commission_id','') is null
       or nullif(p_normalized_event->>'provider_adjustment_id','') is null
       or p_normalized_event->>'adjustment_type' not in ('refund','reversal','correction')
       or (p_normalized_event->>'amount_minor') !~ '^[1-9][0-9]{0,17}$'
       or (p_normalized_event->>'currency') !~ '^[A-Z]{3}$'
       or (p_normalized_event->>'minor_unit_scale') !~ '^[0-6]$' then
      raise exception 'rewardful_commission_adjustment_invalid_fields';
    end if;

    select * into v_commission from private.affiliate_provider_commissions c
    where c.provider_id=v_provider
      and c.provider_commission_id=p_normalized_event->>'provider_commission_id'
    for key share;
    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='commission_mapping_missing',processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,'commission_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_commission_adjustments(
      commission_id,provider_id,provider_adjustment_id,adjustment_type,amount_minor,
      currency,minor_unit_scale,provider_state,source_event_id,effective_at
    ) values (
      v_commission.id,v_provider,p_normalized_event->>'provider_adjustment_id',
      p_normalized_event->>'adjustment_type',(p_normalized_event->>'amount_minor')::bigint,
      p_normalized_event->>'currency',(p_normalized_event->>'minor_unit_scale')::smallint,
      p_normalized_event->>'provider_state',p_provider_event_id,
      nullif(p_normalized_event->>'effective_at','')::timestamptz
    ) on conflict(provider_id,provider_adjustment_id) do nothing
    returning id into v_adjustment_id;

    if v_adjustment_id is null then
      select * into v_existing_commission_adjustment
      from private.affiliate_commission_adjustments a
      where a.provider_id=v_provider
        and a.provider_adjustment_id=p_normalized_event->>'provider_adjustment_id'
      for key share;
      if v_existing_commission_adjustment.commission_id<>v_commission.id
         or v_existing_commission_adjustment.adjustment_type<>p_normalized_event->>'adjustment_type'
         or v_existing_commission_adjustment.amount_minor<>(p_normalized_event->>'amount_minor')::bigint
         or v_existing_commission_adjustment.currency<>p_normalized_event->>'currency'
         or v_existing_commission_adjustment.minor_unit_scale<>(p_normalized_event->>'minor_unit_scale')::smallint then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='commission_adjustment_identity_conflict',processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,'commission_adjustment_identity_conflict'::text;
        return;
      end if;
    end if;
  end if;

  update private.affiliate_provider_event_receipts_v2
  set processing_state='processed',outcome_code='applied',processed_at=now()
  where id=v_receipt_id;

  return query select 'processed'::text,v_receipt_id,'applied'::text;
end
$$;

revoke all on function private.ingest_rewardful_event_v1(text,text,text,bytea,jsonb)
  from public,anon,authenticated;
grant execute on function private.ingest_rewardful_event_v1(text,text,text,bytea,jsonb)
  to service_role;

         or nullif(v_item->>'provider_state','') is null then
        raise exception 'rewardful_commission_invalid_normalized_fields';
      end if;

      insert into private.affiliate_provider_commissions(
        sale_id,provider_id,provider_commission_id,amount_minor,currency,
        minor_unit_scale,provider_state
      ) values (
        v_sale_id,v_provider,v_item->>'provider_commission_id',
        (v_item->>'amount_minor')::bigint,v_item->>'currency',
        (v_item->>'minor_unit_scale')::smallint,v_item->>'provider_state'
      ) on conflict(provider_id,provider_commission_id) do nothing
      returning id into v_commission_id;

      if v_commission_id is null then
        select * into v_commission from private.affiliate_provider_commissions c
        where c.provider_id=v_provider
          and c.provider_commission_id=v_item->>'provider_commission_id'
        for update;
        if v_commission.sale_id<>v_sale_id
           or v_commission.amount_minor<>(v_item->>'amount_minor')::bigint
           or v_commission.currency<>v_item->>'currency'
           or v_commission.minor_unit_scale<>(v_item->>'minor_unit_scale')::smallint then
          raise exception 'rewardful_commission_financial_basis_conflict';
        end if;
      end if;
    end loop;

  elsif v_kind='sale_adjustment' then
    if (p_normalized_event - array[
      'kind','provider_sale_id','provider_adjustment_id','adjustment_type',
      'amount_minor','currency','minor_unit_scale','effective_at'
    ]) <> '{}'::jsonb then
      raise exception 'rewardful_sale_adjustment_unknown_fields';
    end if;
    if nullif(p_normalized_event->>'provider_sale_id','') is null
       or nullif(p_normalized_event->>'provider_adjustment_id','') is null
       or p_normalized_event->>'adjustment_type' not in ('refund','reversal','correction')
       or (p_normalized_event->>'amount_minor') !~ '^[1-9][0-9]{0,17}$'
       or (p_normalized_event->>'currency') !~ '^[A-Z]{3}$'
       or (p_normalized_event->>'minor_unit_scale') !~ '^[0-6]$' then
      raise exception 'rewardful_sale_adjustment_invalid_fields';
    end if;

    select * into v_sale from private.affiliate_provider_sales s
    where s.provider_id=v_provider and s.provider_sale_id=p_normalized_event->>'provider_sale_id'
    for key share;
    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='sale_mapping_missing',processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,'sale_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_sale_adjustments(
      sale_id,provider_id,provider_adjustment_id,adjustment_type,amount_minor,
      currency,minor_unit_scale,source_event_id,effective_at
    ) values (
      v_sale.id,v_provider,p_normalized_event->>'provider_adjustment_id',
      p_normalized_event->>'adjustment_type',(p_normalized_event->>'amount_minor')::bigint,
      p_normalized_event->>'currency',(p_normalized_event->>'minor_unit_scale')::smallint,
      p_provider_event_id,nullif(p_normalized_event->>'effective_at','')::timestamptz
    ) on conflict(provider_id,provider_adjustment_id) do nothing
    returning id into v_adjustment_id;

    if v_adjustment_id is null then
      select * into v_existing_sale_adjustment
      from private.affiliate_sale_adjustments a
      where a.provider_id=v_provider
        and a.provider_adjustment_id=p_normalized_event->>'provider_adjustment_id'
      for key share;
      if v_existing_sale_adjustment.sale_id<>v_sale.id
         or v_existing_sale_adjustment.adjustment_type<>p_normalized_event->>'adjustment_type'
         or v_existing_sale_adjustment.amount_minor<>(p_normalized_event->>'amount_minor')::bigint
         or v_existing_sale_adjustment.currency<>p_normalized_event->>'currency'
         or v_existing_sale_adjustment.minor_unit_scale<>(p_normalized_event->>'minor_unit_scale')::smallint then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='sale_adjustment_identity_conflict',processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,'sale_adjustment_identity_conflict'::text;
        return;
      end if;
    end if;

  elsif v_kind='commission_adjustment' then
    if (p_normalized_event - array[
      'kind','provider_commission_id','provider_adjustment_id','adjustment_type',
      'amount_minor','currency','minor_unit_scale','provider_state','effective_at'
    ]) <> '{}'::jsonb then
      raise exception 'rewardful_commission_adjustment_unknown_fields';
    end if;
    if nullif(p_normalized_event->>'provider_commission_id','') is null
       or nullif(p_normalized_event->>'provider_adjustment_id','') is null
       or p_normalized_event->>'adjustment_type' not in ('refund','reversal','correction')
       or (p_normalized_event->>'amount_minor') !~ '^[1-9][0-9]{0,17}$'
       or (p_normalized_event->>'currency') !~ '^[A-Z]{3}$'
       or (p_normalized_event->>'minor_unit_scale') !~ '^[0-6]$' then
      raise exception 'rewardful_commission_adjustment_invalid_fields';
    end if;

    select * into v_commission from private.affiliate_provider_commissions c
    where c.provider_id=v_provider
      and c.provider_commission_id=p_normalized_event->>'provider_commission_id'
    for key share;
    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='commission_mapping_missing',processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,'commission_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_commission_adjustments(
      commission_id,provider_id,provider_adjustment_id,adjustment_type,amount_minor,
      currency,minor_unit_scale,provider_state,source_event_id,effective_at
    ) values (
      v_commission.id,v_provider,p_normalized_event->>'provider_adjustment_id',
      p_normalized_event->>'adjustment_type',(p_normalized_event->>'amount_minor')::bigint,
      p_normalized_event->>'currency',(p_normalized_event->>'minor_unit_scale')::smallint,
      p_normalized_event->>'provider_state',p_provider_event_id,
      nullif(p_normalized_event->>'effective_at','')::timestamptz
    ) on conflict(provider_id,provider_adjustment_id) do nothing
    returning id into v_adjustment_id;

    if v_adjustment_id is null then
      select * into v_existing_commission_adjustment
      from private.affiliate_commission_adjustments a
      where a.provider_id=v_provider
        and a.provider_adjustment_id=p_normalized_event->>'provider_adjustment_id'
      for key share;
      if v_existing_commission_adjustment.commission_id<>v_commission.id
         or v_existing_commission_adjustment.adjustment_type<>p_normalized_event->>'adjustment_type'
         or v_existing_commission_adjustment.amount_minor<>(p_normalized_event->>'amount_minor')::bigint
         or v_existing_commission_adjustment.currency<>p_normalized_event->>'currency'
         or v_existing_commission_adjustment.minor_unit_scale<>(p_normalized_event->>'minor_unit_scale')::smallint then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='commission_adjustment_identity_conflict',processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,'commission_adjustment_identity_conflict'::text;
        return;
      end if;
    end if;
  end if;

  update private.affiliate_provider_event_receipts_v2
  set processing_state='processed',outcome_code='applied',processed_at=now()
  where id=v_receipt_id;

  return query select 'processed'::text,v_receipt_id,'applied'::text;
end
$$;

revoke all on function private.ingest_rewardful_event_v1(text,text,text,bytea,jsonb)
  from public,anon,authenticated;
grant execute on function private.ingest_rewardful_event_v1(text,text,text,bytea,jsonb)
  to service_role;

       or p_normalized_event->>'minor_unit_scale' is null
       or (p_normalized_event->>'minor_unit_scale') !~ '^[0-6]
      raise exception 'rewardful_sale_invalid_financial_fields';
    end if;

    v_amount := (p_normalized_event->>'amount_minor')::bigint;
    v_currency := p_normalized_event->>'currency';
    v_scale := (p_normalized_event->>'minor_unit_scale')::smallint;

    select * into v_attribution
    from private.affiliate_provider_referral_attributions a
    where a.provider_id=v_provider
      and a.provider_referral_id=p_normalized_event->>'provider_referral_id'
      and a.verification_state='verified'
    for key share;

    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='verified_referral_mapping_missing',
          processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,
        'verified_referral_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_provider_sales(
      provider_id,provider_sale_id,referral_attribution_id,click_id,
      workspace_id,direction_id,amount_minor,currency,minor_unit_scale,
      provider_state,occurred_at,provider_updated_at
    ) values (
      v_provider,p_normalized_event->>'provider_sale_id',v_attribution.id,
      v_attribution.click_id,v_attribution.workspace_id,v_attribution.direction_id,
      v_amount,v_currency,v_scale,p_normalized_event->>'provider_state',
      nullif(p_normalized_event->>'occurred_at','')::timestamptz,
      nullif(p_normalized_event->>'provider_updated_at','')::timestamptz
    )
    on conflict(provider_id,provider_sale_id) do nothing
    returning id into v_sale_id;

    if v_sale_id is null then
      select * into v_sale from private.affiliate_provider_sales s
      where s.provider_id=v_provider
        and s.provider_sale_id=p_normalized_event->>'provider_sale_id'
      for update;
      if v_sale.amount_minor<>v_amount or v_sale.currency<>v_currency
         or v_sale.minor_unit_scale<>v_scale
         or v_sale.referral_attribution_id<>v_attribution.id then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='sale_financial_basis_or_attribution_conflict',
            processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,
          'sale_financial_basis_or_attribution_conflict'::text;
        return;
      end if;
      v_sale_id:=v_sale.id;
    end if;

    for v_item in select value from jsonb_array_elements(
      coalesce(p_normalized_event->'commissions','[]'::jsonb)
    )
    loop
      v_count:=v_count+1;
      if jsonb_typeof(v_item)<>'object'
         or (v_item - array['provider_commission_id','amount_minor','currency',
                           'minor_unit_scale','provider_state'])<>'{}'::jsonb
         or nullif(v_item->>'provider_commission_id','') is null
         or length(v_item->>'provider_commission_id')>180
         or (v_item->>'amount_minor') !~ '^[0-9]{1,18}$'
         or (v_item->>'minor_unit_scale') !~ '^[0-6]$'
         or (v_item->>'currency') !~ '^[A-Z]{3}$'
         or nullif(v_item->>'provider_state','') is null then
        raise exception 'rewardful_commission_invalid_normalized_fields';
      end if;

      insert into private.affiliate_provider_commissions(
        sale_id,provider_id,provider_commission_id,amount_minor,currency,
        minor_unit_scale,provider_state
      ) values (
        v_sale_id,v_provider,v_item->>'provider_commission_id',
        (v_item->>'amount_minor')::bigint,v_item->>'currency',
        (v_item->>'minor_unit_scale')::smallint,v_item->>'provider_state'
      ) on conflict(provider_id,provider_commission_id) do nothing
      returning id into v_commission_id;

      if v_commission_id is null then
        select * into v_commission from private.affiliate_provider_commissions c
        where c.provider_id=v_provider
          and c.provider_commission_id=v_item->>'provider_commission_id'
        for update;
        if v_commission.sale_id<>v_sale_id
           or v_commission.amount_minor<>(v_item->>'amount_minor')::bigint
           or v_commission.currency<>v_item->>'currency'
           or v_commission.minor_unit_scale<>(v_item->>'minor_unit_scale')::smallint then
          raise exception 'rewardful_commission_financial_basis_conflict';
        end if;
      end if;
    end loop;

  elsif v_kind='sale_adjustment' then
    if (p_normalized_event - array[
      'kind','provider_sale_id','provider_adjustment_id','adjustment_type',
      'amount_minor','currency','minor_unit_scale','effective_at'
    ]) <> '{}'::jsonb then
      raise exception 'rewardful_sale_adjustment_unknown_fields';
    end if;
    if nullif(p_normalized_event->>'provider_sale_id','') is null
       or nullif(p_normalized_event->>'provider_adjustment_id','') is null
       or p_normalized_event->>'adjustment_type' not in ('refund','reversal','correction')
       or (p_normalized_event->>'amount_minor') !~ '^[1-9][0-9]{0,17}$'
       or (p_normalized_event->>'currency') !~ '^[A-Z]{3}$'
       or (p_normalized_event->>'minor_unit_scale') !~ '^[0-6]$' then
      raise exception 'rewardful_sale_adjustment_invalid_fields';
    end if;

    select * into v_sale from private.affiliate_provider_sales s
    where s.provider_id=v_provider and s.provider_sale_id=p_normalized_event->>'provider_sale_id'
    for key share;
    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='sale_mapping_missing',processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,'sale_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_sale_adjustments(
      sale_id,provider_id,provider_adjustment_id,adjustment_type,amount_minor,
      currency,minor_unit_scale,source_event_id,effective_at
    ) values (
      v_sale.id,v_provider,p_normalized_event->>'provider_adjustment_id',
      p_normalized_event->>'adjustment_type',(p_normalized_event->>'amount_minor')::bigint,
      p_normalized_event->>'currency',(p_normalized_event->>'minor_unit_scale')::smallint,
      p_provider_event_id,nullif(p_normalized_event->>'effective_at','')::timestamptz
    ) on conflict(provider_id,provider_adjustment_id) do nothing
    returning id into v_adjustment_id;

    if v_adjustment_id is null then
      select * into v_existing_sale_adjustment
      from private.affiliate_sale_adjustments a
      where a.provider_id=v_provider
        and a.provider_adjustment_id=p_normalized_event->>'provider_adjustment_id'
      for key share;
      if v_existing_sale_adjustment.sale_id<>v_sale.id
         or v_existing_sale_adjustment.adjustment_type<>p_normalized_event->>'adjustment_type'
         or v_existing_sale_adjustment.amount_minor<>(p_normalized_event->>'amount_minor')::bigint
         or v_existing_sale_adjustment.currency<>p_normalized_event->>'currency'
         or v_existing_sale_adjustment.minor_unit_scale<>(p_normalized_event->>'minor_unit_scale')::smallint then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='sale_adjustment_identity_conflict',processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,'sale_adjustment_identity_conflict'::text;
        return;
      end if;
    end if;

  elsif v_kind='commission_adjustment' then
    if (p_normalized_event - array[
      'kind','provider_commission_id','provider_adjustment_id','adjustment_type',
      'amount_minor','currency','minor_unit_scale','provider_state','effective_at'
    ]) <> '{}'::jsonb then
      raise exception 'rewardful_commission_adjustment_unknown_fields';
    end if;
    if nullif(p_normalized_event->>'provider_commission_id','') is null
       or nullif(p_normalized_event->>'provider_adjustment_id','') is null
       or p_normalized_event->>'adjustment_type' not in ('refund','reversal','correction')
       or (p_normalized_event->>'amount_minor') !~ '^[1-9][0-9]{0,17}$'
       or (p_normalized_event->>'currency') !~ '^[A-Z]{3}$'
       or (p_normalized_event->>'minor_unit_scale') !~ '^[0-6]$' then
      raise exception 'rewardful_commission_adjustment_invalid_fields';
    end if;

    select * into v_commission from private.affiliate_provider_commissions c
    where c.provider_id=v_provider
      and c.provider_commission_id=p_normalized_event->>'provider_commission_id'
    for key share;
    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='commission_mapping_missing',processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,'commission_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_commission_adjustments(
      commission_id,provider_id,provider_adjustment_id,adjustment_type,amount_minor,
      currency,minor_unit_scale,provider_state,source_event_id,effective_at
    ) values (
      v_commission.id,v_provider,p_normalized_event->>'provider_adjustment_id',
      p_normalized_event->>'adjustment_type',(p_normalized_event->>'amount_minor')::bigint,
      p_normalized_event->>'currency',(p_normalized_event->>'minor_unit_scale')::smallint,
      p_normalized_event->>'provider_state',p_provider_event_id,
      nullif(p_normalized_event->>'effective_at','')::timestamptz
    ) on conflict(provider_id,provider_adjustment_id) do nothing
    returning id into v_adjustment_id;

    if v_adjustment_id is null then
      select * into v_existing_commission_adjustment
      from private.affiliate_commission_adjustments a
      where a.provider_id=v_provider
        and a.provider_adjustment_id=p_normalized_event->>'provider_adjustment_id'
      for key share;
      if v_existing_commission_adjustment.commission_id<>v_commission.id
         or v_existing_commission_adjustment.adjustment_type<>p_normalized_event->>'adjustment_type'
         or v_existing_commission_adjustment.amount_minor<>(p_normalized_event->>'amount_minor')::bigint
         or v_existing_commission_adjustment.currency<>p_normalized_event->>'currency'
         or v_existing_commission_adjustment.minor_unit_scale<>(p_normalized_event->>'minor_unit_scale')::smallint then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='commission_adjustment_identity_conflict',processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,'commission_adjustment_identity_conflict'::text;
        return;
      end if;
    end if;
  end if;

  update private.affiliate_provider_event_receipts_v2
  set processing_state='processed',outcome_code='applied',processed_at=now()
  where id=v_receipt_id;

  return query select 'processed'::text,v_receipt_id,'applied'::text;
end
$$;

revoke all on function private.ingest_rewardful_event_v1(text,text,text,bytea,jsonb)
  from public,anon,authenticated;
grant execute on function private.ingest_rewardful_event_v1(text,text,text,bytea,jsonb)
  to service_role;

       or p_normalized_event->>'currency' is null
       or (p_normalized_event->>'currency') !~ '^[A-Z]{3}
      raise exception 'rewardful_sale_invalid_financial_fields';
    end if;

    v_amount := (p_normalized_event->>'amount_minor')::bigint;
    v_currency := p_normalized_event->>'currency';
    v_scale := (p_normalized_event->>'minor_unit_scale')::smallint;

    select * into v_attribution
    from private.affiliate_provider_referral_attributions a
    where a.provider_id=v_provider
      and a.provider_referral_id=p_normalized_event->>'provider_referral_id'
      and a.verification_state='verified'
    for key share;

    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='verified_referral_mapping_missing',
          processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,
        'verified_referral_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_provider_sales(
      provider_id,provider_sale_id,referral_attribution_id,click_id,
      workspace_id,direction_id,amount_minor,currency,minor_unit_scale,
      provider_state,occurred_at,provider_updated_at
    ) values (
      v_provider,p_normalized_event->>'provider_sale_id',v_attribution.id,
      v_attribution.click_id,v_attribution.workspace_id,v_attribution.direction_id,
      v_amount,v_currency,v_scale,p_normalized_event->>'provider_state',
      nullif(p_normalized_event->>'occurred_at','')::timestamptz,
      nullif(p_normalized_event->>'provider_updated_at','')::timestamptz
    )
    on conflict(provider_id,provider_sale_id) do nothing
    returning id into v_sale_id;

    if v_sale_id is null then
      select * into v_sale from private.affiliate_provider_sales s
      where s.provider_id=v_provider
        and s.provider_sale_id=p_normalized_event->>'provider_sale_id'
      for update;
      if v_sale.amount_minor<>v_amount or v_sale.currency<>v_currency
         or v_sale.minor_unit_scale<>v_scale
         or v_sale.referral_attribution_id<>v_attribution.id then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='sale_financial_basis_or_attribution_conflict',
            processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,
          'sale_financial_basis_or_attribution_conflict'::text;
        return;
      end if;
      v_sale_id:=v_sale.id;
    end if;

    for v_item in select value from jsonb_array_elements(
      coalesce(p_normalized_event->'commissions','[]'::jsonb)
    )
    loop
      v_count:=v_count+1;
      if jsonb_typeof(v_item)<>'object'
         or (v_item - array['provider_commission_id','amount_minor','currency',
                           'minor_unit_scale','provider_state'])<>'{}'::jsonb
         or nullif(v_item->>'provider_commission_id','') is null
         or length(v_item->>'provider_commission_id')>180
         or (v_item->>'amount_minor') !~ '^[0-9]{1,18}$'
         or (v_item->>'minor_unit_scale') !~ '^[0-6]$'
         or (v_item->>'currency') !~ '^[A-Z]{3}$'
         or nullif(v_item->>'provider_state','') is null then
        raise exception 'rewardful_commission_invalid_normalized_fields';
      end if;

      insert into private.affiliate_provider_commissions(
        sale_id,provider_id,provider_commission_id,amount_minor,currency,
        minor_unit_scale,provider_state
      ) values (
        v_sale_id,v_provider,v_item->>'provider_commission_id',
        (v_item->>'amount_minor')::bigint,v_item->>'currency',
        (v_item->>'minor_unit_scale')::smallint,v_item->>'provider_state'
      ) on conflict(provider_id,provider_commission_id) do nothing
      returning id into v_commission_id;

      if v_commission_id is null then
        select * into v_commission from private.affiliate_provider_commissions c
        where c.provider_id=v_provider
          and c.provider_commission_id=v_item->>'provider_commission_id'
        for update;
        if v_commission.sale_id<>v_sale_id
           or v_commission.amount_minor<>(v_item->>'amount_minor')::bigint
           or v_commission.currency<>v_item->>'currency'
           or v_commission.minor_unit_scale<>(v_item->>'minor_unit_scale')::smallint then
          raise exception 'rewardful_commission_financial_basis_conflict';
        end if;
      end if;
    end loop;

  elsif v_kind='sale_adjustment' then
    if (p_normalized_event - array[
      'kind','provider_sale_id','provider_adjustment_id','adjustment_type',
      'amount_minor','currency','minor_unit_scale','effective_at'
    ]) <> '{}'::jsonb then
      raise exception 'rewardful_sale_adjustment_unknown_fields';
    end if;
    if nullif(p_normalized_event->>'provider_sale_id','') is null
       or nullif(p_normalized_event->>'provider_adjustment_id','') is null
       or p_normalized_event->>'adjustment_type' not in ('refund','reversal','correction')
       or (p_normalized_event->>'amount_minor') !~ '^[1-9][0-9]{0,17}$'
       or (p_normalized_event->>'currency') !~ '^[A-Z]{3}$'
       or (p_normalized_event->>'minor_unit_scale') !~ '^[0-6]$' then
      raise exception 'rewardful_sale_adjustment_invalid_fields';
    end if;

    select * into v_sale from private.affiliate_provider_sales s
    where s.provider_id=v_provider and s.provider_sale_id=p_normalized_event->>'provider_sale_id'
    for key share;
    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='sale_mapping_missing',processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,'sale_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_sale_adjustments(
      sale_id,provider_id,provider_adjustment_id,adjustment_type,amount_minor,
      currency,minor_unit_scale,source_event_id,effective_at
    ) values (
      v_sale.id,v_provider,p_normalized_event->>'provider_adjustment_id',
      p_normalized_event->>'adjustment_type',(p_normalized_event->>'amount_minor')::bigint,
      p_normalized_event->>'currency',(p_normalized_event->>'minor_unit_scale')::smallint,
      p_provider_event_id,nullif(p_normalized_event->>'effective_at','')::timestamptz
    ) on conflict(provider_id,provider_adjustment_id) do nothing
    returning id into v_adjustment_id;

    if v_adjustment_id is null then
      select * into v_existing_sale_adjustment
      from private.affiliate_sale_adjustments a
      where a.provider_id=v_provider
        and a.provider_adjustment_id=p_normalized_event->>'provider_adjustment_id'
      for key share;
      if v_existing_sale_adjustment.sale_id<>v_sale.id
         or v_existing_sale_adjustment.adjustment_type<>p_normalized_event->>'adjustment_type'
         or v_existing_sale_adjustment.amount_minor<>(p_normalized_event->>'amount_minor')::bigint
         or v_existing_sale_adjustment.currency<>p_normalized_event->>'currency'
         or v_existing_sale_adjustment.minor_unit_scale<>(p_normalized_event->>'minor_unit_scale')::smallint then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='sale_adjustment_identity_conflict',processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,'sale_adjustment_identity_conflict'::text;
        return;
      end if;
    end if;

  elsif v_kind='commission_adjustment' then
    if (p_normalized_event - array[
      'kind','provider_commission_id','provider_adjustment_id','adjustment_type',
      'amount_minor','currency','minor_unit_scale','provider_state','effective_at'
    ]) <> '{}'::jsonb then
      raise exception 'rewardful_commission_adjustment_unknown_fields';
    end if;
    if nullif(p_normalized_event->>'provider_commission_id','') is null
       or nullif(p_normalized_event->>'provider_adjustment_id','') is null
       or p_normalized_event->>'adjustment_type' not in ('refund','reversal','correction')
       or (p_normalized_event->>'amount_minor') !~ '^[1-9][0-9]{0,17}$'
       or (p_normalized_event->>'currency') !~ '^[A-Z]{3}$'
       or (p_normalized_event->>'minor_unit_scale') !~ '^[0-6]$' then
      raise exception 'rewardful_commission_adjustment_invalid_fields';
    end if;

    select * into v_commission from private.affiliate_provider_commissions c
    where c.provider_id=v_provider
      and c.provider_commission_id=p_normalized_event->>'provider_commission_id'
    for key share;
    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='commission_mapping_missing',processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,'commission_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_commission_adjustments(
      commission_id,provider_id,provider_adjustment_id,adjustment_type,amount_minor,
      currency,minor_unit_scale,provider_state,source_event_id,effective_at
    ) values (
      v_commission.id,v_provider,p_normalized_event->>'provider_adjustment_id',
      p_normalized_event->>'adjustment_type',(p_normalized_event->>'amount_minor')::bigint,
      p_normalized_event->>'currency',(p_normalized_event->>'minor_unit_scale')::smallint,
      p_normalized_event->>'provider_state',p_provider_event_id,
      nullif(p_normalized_event->>'effective_at','')::timestamptz
    ) on conflict(provider_id,provider_adjustment_id) do nothing
    returning id into v_adjustment_id;

    if v_adjustment_id is null then
      select * into v_existing_commission_adjustment
      from private.affiliate_commission_adjustments a
      where a.provider_id=v_provider
        and a.provider_adjustment_id=p_normalized_event->>'provider_adjustment_id'
      for key share;
      if v_existing_commission_adjustment.commission_id<>v_commission.id
         or v_existing_commission_adjustment.adjustment_type<>p_normalized_event->>'adjustment_type'
         or v_existing_commission_adjustment.amount_minor<>(p_normalized_event->>'amount_minor')::bigint
         or v_existing_commission_adjustment.currency<>p_normalized_event->>'currency'
         or v_existing_commission_adjustment.minor_unit_scale<>(p_normalized_event->>'minor_unit_scale')::smallint then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='commission_adjustment_identity_conflict',processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,'commission_adjustment_identity_conflict'::text;
        return;
      end if;
    end if;
  end if;

  update private.affiliate_provider_event_receipts_v2
  set processing_state='processed',outcome_code='applied',processed_at=now()
  where id=v_receipt_id;

  return query select 'processed'::text,v_receipt_id,'applied'::text;
end
$$;

revoke all on function private.ingest_rewardful_event_v1(text,text,text,bytea,jsonb)
  from public,anon,authenticated;
grant execute on function private.ingest_rewardful_event_v1(text,text,text,bytea,jsonb)
  to service_role;

       or nullif(p_normalized_event->>'provider_state','') is null then
      raise exception 'rewardful_sale_invalid_financial_fields';
    end if;

    v_amount := (p_normalized_event->>'amount_minor')::bigint;
    v_currency := p_normalized_event->>'currency';
    v_scale := (p_normalized_event->>'minor_unit_scale')::smallint;

    select * into v_attribution
    from private.affiliate_provider_referral_attributions a
    where a.provider_id=v_provider
      and a.provider_referral_id=p_normalized_event->>'provider_referral_id'
      and a.verification_state='verified'
    for key share;

    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='verified_referral_mapping_missing',
          processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,
        'verified_referral_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_provider_sales(
      provider_id,provider_sale_id,referral_attribution_id,click_id,
      workspace_id,direction_id,amount_minor,currency,minor_unit_scale,
      provider_state,occurred_at,provider_updated_at
    ) values (
      v_provider,p_normalized_event->>'provider_sale_id',v_attribution.id,
      v_attribution.click_id,v_attribution.workspace_id,v_attribution.direction_id,
      v_amount,v_currency,v_scale,p_normalized_event->>'provider_state',
      nullif(p_normalized_event->>'occurred_at','')::timestamptz,
      nullif(p_normalized_event->>'provider_updated_at','')::timestamptz
    )
    on conflict(provider_id,provider_sale_id) do nothing
    returning id into v_sale_id;

    if v_sale_id is null then
      select * into v_sale from private.affiliate_provider_sales s
      where s.provider_id=v_provider
        and s.provider_sale_id=p_normalized_event->>'provider_sale_id'
      for update;
      if v_sale.amount_minor<>v_amount or v_sale.currency<>v_currency
         or v_sale.minor_unit_scale<>v_scale
         or v_sale.referral_attribution_id<>v_attribution.id then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='sale_financial_basis_or_attribution_conflict',
            processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,
          'sale_financial_basis_or_attribution_conflict'::text;
        return;
      end if;
      v_sale_id:=v_sale.id;
    end if;

    for v_item in select value from jsonb_array_elements(
      coalesce(p_normalized_event->'commissions','[]'::jsonb)
    )
    loop
      v_count:=v_count+1;
      if jsonb_typeof(v_item)<>'object'
         or (v_item - array['provider_commission_id','amount_minor','currency',
                           'minor_unit_scale','provider_state'])<>'{}'::jsonb
         or nullif(v_item->>'provider_commission_id','') is null
         or length(v_item->>'provider_commission_id')>180
         or (v_item->>'amount_minor') !~ '^[0-9]{1,18}$'
         or (v_item->>'minor_unit_scale') !~ '^[0-6]$'
         or (v_item->>'currency') !~ '^[A-Z]{3}$'
         or nullif(v_item->>'provider_state','') is null then
        raise exception 'rewardful_commission_invalid_normalized_fields';
      end if;

      insert into private.affiliate_provider_commissions(
        sale_id,provider_id,provider_commission_id,amount_minor,currency,
        minor_unit_scale,provider_state
      ) values (
        v_sale_id,v_provider,v_item->>'provider_commission_id',
        (v_item->>'amount_minor')::bigint,v_item->>'currency',
        (v_item->>'minor_unit_scale')::smallint,v_item->>'provider_state'
      ) on conflict(provider_id,provider_commission_id) do nothing
      returning id into v_commission_id;

      if v_commission_id is null then
        select * into v_commission from private.affiliate_provider_commissions c
        where c.provider_id=v_provider
          and c.provider_commission_id=v_item->>'provider_commission_id'
        for update;
        if v_commission.sale_id<>v_sale_id
           or v_commission.amount_minor<>(v_item->>'amount_minor')::bigint
           or v_commission.currency<>v_item->>'currency'
           or v_commission.minor_unit_scale<>(v_item->>'minor_unit_scale')::smallint then
          raise exception 'rewardful_commission_financial_basis_conflict';
        end if;
      end if;
    end loop;

  elsif v_kind='sale_adjustment' then
    if (p_normalized_event - array[
      'kind','provider_sale_id','provider_adjustment_id','adjustment_type',
      'amount_minor','currency','minor_unit_scale','effective_at'
    ]) <> '{}'::jsonb then
      raise exception 'rewardful_sale_adjustment_unknown_fields';
    end if;
    if nullif(p_normalized_event->>'provider_sale_id','') is null
       or nullif(p_normalized_event->>'provider_adjustment_id','') is null
       or p_normalized_event->>'adjustment_type' not in ('refund','reversal','correction')
       or (p_normalized_event->>'amount_minor') !~ '^[1-9][0-9]{0,17}$'
       or (p_normalized_event->>'currency') !~ '^[A-Z]{3}$'
       or (p_normalized_event->>'minor_unit_scale') !~ '^[0-6]$' then
      raise exception 'rewardful_sale_adjustment_invalid_fields';
    end if;

    select * into v_sale from private.affiliate_provider_sales s
    where s.provider_id=v_provider and s.provider_sale_id=p_normalized_event->>'provider_sale_id'
    for key share;
    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='sale_mapping_missing',processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,'sale_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_sale_adjustments(
      sale_id,provider_id,provider_adjustment_id,adjustment_type,amount_minor,
      currency,minor_unit_scale,source_event_id,effective_at
    ) values (
      v_sale.id,v_provider,p_normalized_event->>'provider_adjustment_id',
      p_normalized_event->>'adjustment_type',(p_normalized_event->>'amount_minor')::bigint,
      p_normalized_event->>'currency',(p_normalized_event->>'minor_unit_scale')::smallint,
      p_provider_event_id,nullif(p_normalized_event->>'effective_at','')::timestamptz
    ) on conflict(provider_id,provider_adjustment_id) do nothing
    returning id into v_adjustment_id;

    if v_adjustment_id is null then
      select * into v_existing_sale_adjustment
      from private.affiliate_sale_adjustments a
      where a.provider_id=v_provider
        and a.provider_adjustment_id=p_normalized_event->>'provider_adjustment_id'
      for key share;
      if v_existing_sale_adjustment.sale_id<>v_sale.id
         or v_existing_sale_adjustment.adjustment_type<>p_normalized_event->>'adjustment_type'
         or v_existing_sale_adjustment.amount_minor<>(p_normalized_event->>'amount_minor')::bigint
         or v_existing_sale_adjustment.currency<>p_normalized_event->>'currency'
         or v_existing_sale_adjustment.minor_unit_scale<>(p_normalized_event->>'minor_unit_scale')::smallint then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='sale_adjustment_identity_conflict',processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,'sale_adjustment_identity_conflict'::text;
        return;
      end if;
    end if;

  elsif v_kind='commission_adjustment' then
    if (p_normalized_event - array[
      'kind','provider_commission_id','provider_adjustment_id','adjustment_type',
      'amount_minor','currency','minor_unit_scale','provider_state','effective_at'
    ]) <> '{}'::jsonb then
      raise exception 'rewardful_commission_adjustment_unknown_fields';
    end if;
    if nullif(p_normalized_event->>'provider_commission_id','') is null
       or nullif(p_normalized_event->>'provider_adjustment_id','') is null
       or p_normalized_event->>'adjustment_type' not in ('refund','reversal','correction')
       or (p_normalized_event->>'amount_minor') !~ '^[1-9][0-9]{0,17}$'
       or (p_normalized_event->>'currency') !~ '^[A-Z]{3}$'
       or (p_normalized_event->>'minor_unit_scale') !~ '^[0-6]$' then
      raise exception 'rewardful_commission_adjustment_invalid_fields';
    end if;

    select * into v_commission from private.affiliate_provider_commissions c
    where c.provider_id=v_provider
      and c.provider_commission_id=p_normalized_event->>'provider_commission_id'
    for key share;
    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='commission_mapping_missing',processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,'commission_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_commission_adjustments(
      commission_id,provider_id,provider_adjustment_id,adjustment_type,amount_minor,
      currency,minor_unit_scale,provider_state,source_event_id,effective_at
    ) values (
      v_commission.id,v_provider,p_normalized_event->>'provider_adjustment_id',
      p_normalized_event->>'adjustment_type',(p_normalized_event->>'amount_minor')::bigint,
      p_normalized_event->>'currency',(p_normalized_event->>'minor_unit_scale')::smallint,
      p_normalized_event->>'provider_state',p_provider_event_id,
      nullif(p_normalized_event->>'effective_at','')::timestamptz
    ) on conflict(provider_id,provider_adjustment_id) do nothing
    returning id into v_adjustment_id;

    if v_adjustment_id is null then
      select * into v_existing_commission_adjustment
      from private.affiliate_commission_adjustments a
      where a.provider_id=v_provider
        and a.provider_adjustment_id=p_normalized_event->>'provider_adjustment_id'
      for key share;
      if v_existing_commission_adjustment.commission_id<>v_commission.id
         or v_existing_commission_adjustment.adjustment_type<>p_normalized_event->>'adjustment_type'
         or v_existing_commission_adjustment.amount_minor<>(p_normalized_event->>'amount_minor')::bigint
         or v_existing_commission_adjustment.currency<>p_normalized_event->>'currency'
         or v_existing_commission_adjustment.minor_unit_scale<>(p_normalized_event->>'minor_unit_scale')::smallint then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='commission_adjustment_identity_conflict',processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,'commission_adjustment_identity_conflict'::text;
        return;
      end if;
    end if;
  end if;

  update private.affiliate_provider_event_receipts_v2
  set processing_state='processed',outcome_code='applied',processed_at=now()
  where id=v_receipt_id;

  return query select 'processed'::text,v_receipt_id,'applied'::text;
end
$$;

revoke all on function private.ingest_rewardful_event_v1(text,text,text,bytea,jsonb)
  from public,anon,authenticated;
grant execute on function private.ingest_rewardful_event_v1(text,text,text,bytea,jsonb)
  to service_role;

       or p_normalized_event->>'currency' is null
       or (p_normalized_event->>'currency') !~ '^[A-Z]{3}
      raise exception 'rewardful_sale_adjustment_invalid_fields';
    end if;

    select * into v_sale from private.affiliate_provider_sales s
    where s.provider_id=v_provider and s.provider_sale_id=p_normalized_event->>'provider_sale_id'
    for key share;
    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='sale_mapping_missing',processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,'sale_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_sale_adjustments(
      sale_id,provider_id,provider_adjustment_id,adjustment_type,amount_minor,
      currency,minor_unit_scale,source_event_id,effective_at
    ) values (
      v_sale.id,v_provider,p_normalized_event->>'provider_adjustment_id',
      p_normalized_event->>'adjustment_type',(p_normalized_event->>'amount_minor')::bigint,
      p_normalized_event->>'currency',(p_normalized_event->>'minor_unit_scale')::smallint,
      p_provider_event_id,nullif(p_normalized_event->>'effective_at','')::timestamptz
    ) on conflict(provider_id,provider_adjustment_id) do nothing
    returning id into v_adjustment_id;

    if v_adjustment_id is null then
      select * into v_existing_sale_adjustment
      from private.affiliate_sale_adjustments a
      where a.provider_id=v_provider
        and a.provider_adjustment_id=p_normalized_event->>'provider_adjustment_id'
      for key share;
      if v_existing_sale_adjustment.sale_id<>v_sale.id
         or v_existing_sale_adjustment.adjustment_type<>p_normalized_event->>'adjustment_type'
         or v_existing_sale_adjustment.amount_minor<>(p_normalized_event->>'amount_minor')::bigint
         or v_existing_sale_adjustment.currency<>p_normalized_event->>'currency'
         or v_existing_sale_adjustment.minor_unit_scale<>(p_normalized_event->>'minor_unit_scale')::smallint then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='sale_adjustment_identity_conflict',processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,'sale_adjustment_identity_conflict'::text;
        return;
      end if;
    end if;

  elsif v_kind='commission_adjustment' then
    if (p_normalized_event - array[
      'kind','provider_commission_id','provider_adjustment_id','adjustment_type',
      'amount_minor','currency','minor_unit_scale','provider_state','effective_at'
    ]) <> '{}'::jsonb then
      raise exception 'rewardful_commission_adjustment_unknown_fields';
    end if;
    if nullif(p_normalized_event->>'provider_commission_id','') is null
       or nullif(p_normalized_event->>'provider_adjustment_id','') is null
       or p_normalized_event->>'adjustment_type' not in ('refund','reversal','correction')
       or (p_normalized_event->>'amount_minor') !~ '^[1-9][0-9]{0,17}$'
       or (p_normalized_event->>'currency') !~ '^[A-Z]{3}$'
       or (p_normalized_event->>'minor_unit_scale') !~ '^[0-6]$' then
      raise exception 'rewardful_commission_adjustment_invalid_fields';
    end if;

    select * into v_commission from private.affiliate_provider_commissions c
    where c.provider_id=v_provider
      and c.provider_commission_id=p_normalized_event->>'provider_commission_id'
    for key share;
    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='commission_mapping_missing',processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,'commission_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_commission_adjustments(
      commission_id,provider_id,provider_adjustment_id,adjustment_type,amount_minor,
      currency,minor_unit_scale,provider_state,source_event_id,effective_at
    ) values (
      v_commission.id,v_provider,p_normalized_event->>'provider_adjustment_id',
      p_normalized_event->>'adjustment_type',(p_normalized_event->>'amount_minor')::bigint,
      p_normalized_event->>'currency',(p_normalized_event->>'minor_unit_scale')::smallint,
      p_normalized_event->>'provider_state',p_provider_event_id,
      nullif(p_normalized_event->>'effective_at','')::timestamptz
    ) on conflict(provider_id,provider_adjustment_id) do nothing
    returning id into v_adjustment_id;

    if v_adjustment_id is null then
      select * into v_existing_commission_adjustment
      from private.affiliate_commission_adjustments a
      where a.provider_id=v_provider
        and a.provider_adjustment_id=p_normalized_event->>'provider_adjustment_id'
      for key share;
      if v_existing_commission_adjustment.commission_id<>v_commission.id
         or v_existing_commission_adjustment.adjustment_type<>p_normalized_event->>'adjustment_type'
         or v_existing_commission_adjustment.amount_minor<>(p_normalized_event->>'amount_minor')::bigint
         or v_existing_commission_adjustment.currency<>p_normalized_event->>'currency'
         or v_existing_commission_adjustment.minor_unit_scale<>(p_normalized_event->>'minor_unit_scale')::smallint then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='commission_adjustment_identity_conflict',processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,'commission_adjustment_identity_conflict'::text;
        return;
      end if;
    end if;
  end if;

  update private.affiliate_provider_event_receipts_v2
  set processing_state='processed',outcome_code='applied',processed_at=now()
  where id=v_receipt_id;

  return query select 'processed'::text,v_receipt_id,'applied'::text;
end
$$;

revoke all on function private.ingest_rewardful_event_v1(text,text,text,bytea,jsonb)
  from public,anon,authenticated;
grant execute on function private.ingest_rewardful_event_v1(text,text,text,bytea,jsonb)
  to service_role;

       or p_normalized_event->>'minor_unit_scale' is null
       or (p_normalized_event->>'minor_unit_scale') !~ '^[0-6]
      raise exception 'rewardful_sale_invalid_financial_fields';
    end if;

    v_amount := (p_normalized_event->>'amount_minor')::bigint;
    v_currency := p_normalized_event->>'currency';
    v_scale := (p_normalized_event->>'minor_unit_scale')::smallint;

    select * into v_attribution
    from private.affiliate_provider_referral_attributions a
    where a.provider_id=v_provider
      and a.provider_referral_id=p_normalized_event->>'provider_referral_id'
      and a.verification_state='verified'
    for key share;

    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='verified_referral_mapping_missing',
          processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,
        'verified_referral_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_provider_sales(
      provider_id,provider_sale_id,referral_attribution_id,click_id,
      workspace_id,direction_id,amount_minor,currency,minor_unit_scale,
      provider_state,occurred_at,provider_updated_at
    ) values (
      v_provider,p_normalized_event->>'provider_sale_id',v_attribution.id,
      v_attribution.click_id,v_attribution.workspace_id,v_attribution.direction_id,
      v_amount,v_currency,v_scale,p_normalized_event->>'provider_state',
      nullif(p_normalized_event->>'occurred_at','')::timestamptz,
      nullif(p_normalized_event->>'provider_updated_at','')::timestamptz
    )
    on conflict(provider_id,provider_sale_id) do nothing
    returning id into v_sale_id;

    if v_sale_id is null then
      select * into v_sale from private.affiliate_provider_sales s
      where s.provider_id=v_provider
        and s.provider_sale_id=p_normalized_event->>'provider_sale_id'
      for update;
      if v_sale.amount_minor<>v_amount or v_sale.currency<>v_currency
         or v_sale.minor_unit_scale<>v_scale
         or v_sale.referral_attribution_id<>v_attribution.id then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='sale_financial_basis_or_attribution_conflict',
            processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,
          'sale_financial_basis_or_attribution_conflict'::text;
        return;
      end if;
      v_sale_id:=v_sale.id;
    end if;

    for v_item in select value from jsonb_array_elements(
      coalesce(p_normalized_event->'commissions','[]'::jsonb)
    )
    loop
      v_count:=v_count+1;
      if jsonb_typeof(v_item)<>'object'
         or (v_item - array['provider_commission_id','amount_minor','currency',
                           'minor_unit_scale','provider_state'])<>'{}'::jsonb
         or nullif(v_item->>'provider_commission_id','') is null
         or length(v_item->>'provider_commission_id')>180
         or (v_item->>'amount_minor') !~ '^[0-9]{1,18}$'
         or (v_item->>'minor_unit_scale') !~ '^[0-6]$'
         or (v_item->>'currency') !~ '^[A-Z]{3}$'
         or nullif(v_item->>'provider_state','') is null then
        raise exception 'rewardful_commission_invalid_normalized_fields';
      end if;

      insert into private.affiliate_provider_commissions(
        sale_id,provider_id,provider_commission_id,amount_minor,currency,
        minor_unit_scale,provider_state
      ) values (
        v_sale_id,v_provider,v_item->>'provider_commission_id',
        (v_item->>'amount_minor')::bigint,v_item->>'currency',
        (v_item->>'minor_unit_scale')::smallint,v_item->>'provider_state'
      ) on conflict(provider_id,provider_commission_id) do nothing
      returning id into v_commission_id;

      if v_commission_id is null then
        select * into v_commission from private.affiliate_provider_commissions c
        where c.provider_id=v_provider
          and c.provider_commission_id=v_item->>'provider_commission_id'
        for update;
        if v_commission.sale_id<>v_sale_id
           or v_commission.amount_minor<>(v_item->>'amount_minor')::bigint
           or v_commission.currency<>v_item->>'currency'
           or v_commission.minor_unit_scale<>(v_item->>'minor_unit_scale')::smallint then
          raise exception 'rewardful_commission_financial_basis_conflict';
        end if;
      end if;
    end loop;

  elsif v_kind='sale_adjustment' then
    if (p_normalized_event - array[
      'kind','provider_sale_id','provider_adjustment_id','adjustment_type',
      'amount_minor','currency','minor_unit_scale','effective_at'
    ]) <> '{}'::jsonb then
      raise exception 'rewardful_sale_adjustment_unknown_fields';
    end if;
    if nullif(p_normalized_event->>'provider_sale_id','') is null
       or nullif(p_normalized_event->>'provider_adjustment_id','') is null
       or p_normalized_event->>'adjustment_type' not in ('refund','reversal','correction')
       or (p_normalized_event->>'amount_minor') !~ '^[1-9][0-9]{0,17}$'
       or (p_normalized_event->>'currency') !~ '^[A-Z]{3}$'
       or (p_normalized_event->>'minor_unit_scale') !~ '^[0-6]$' then
      raise exception 'rewardful_sale_adjustment_invalid_fields';
    end if;

    select * into v_sale from private.affiliate_provider_sales s
    where s.provider_id=v_provider and s.provider_sale_id=p_normalized_event->>'provider_sale_id'
    for key share;
    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='sale_mapping_missing',processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,'sale_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_sale_adjustments(
      sale_id,provider_id,provider_adjustment_id,adjustment_type,amount_minor,
      currency,minor_unit_scale,source_event_id,effective_at
    ) values (
      v_sale.id,v_provider,p_normalized_event->>'provider_adjustment_id',
      p_normalized_event->>'adjustment_type',(p_normalized_event->>'amount_minor')::bigint,
      p_normalized_event->>'currency',(p_normalized_event->>'minor_unit_scale')::smallint,
      p_provider_event_id,nullif(p_normalized_event->>'effective_at','')::timestamptz
    ) on conflict(provider_id,provider_adjustment_id) do nothing
    returning id into v_adjustment_id;

    if v_adjustment_id is null then
      select * into v_existing_sale_adjustment
      from private.affiliate_sale_adjustments a
      where a.provider_id=v_provider
        and a.provider_adjustment_id=p_normalized_event->>'provider_adjustment_id'
      for key share;
      if v_existing_sale_adjustment.sale_id<>v_sale.id
         or v_existing_sale_adjustment.adjustment_type<>p_normalized_event->>'adjustment_type'
         or v_existing_sale_adjustment.amount_minor<>(p_normalized_event->>'amount_minor')::bigint
         or v_existing_sale_adjustment.currency<>p_normalized_event->>'currency'
         or v_existing_sale_adjustment.minor_unit_scale<>(p_normalized_event->>'minor_unit_scale')::smallint then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='sale_adjustment_identity_conflict',processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,'sale_adjustment_identity_conflict'::text;
        return;
      end if;
    end if;

  elsif v_kind='commission_adjustment' then
    if (p_normalized_event - array[
      'kind','provider_commission_id','provider_adjustment_id','adjustment_type',
      'amount_minor','currency','minor_unit_scale','provider_state','effective_at'
    ]) <> '{}'::jsonb then
      raise exception 'rewardful_commission_adjustment_unknown_fields';
    end if;
    if nullif(p_normalized_event->>'provider_commission_id','') is null
       or nullif(p_normalized_event->>'provider_adjustment_id','') is null
       or p_normalized_event->>'adjustment_type' not in ('refund','reversal','correction')
       or (p_normalized_event->>'amount_minor') !~ '^[1-9][0-9]{0,17}$'
       or (p_normalized_event->>'currency') !~ '^[A-Z]{3}$'
       or (p_normalized_event->>'minor_unit_scale') !~ '^[0-6]$' then
      raise exception 'rewardful_commission_adjustment_invalid_fields';
    end if;

    select * into v_commission from private.affiliate_provider_commissions c
    where c.provider_id=v_provider
      and c.provider_commission_id=p_normalized_event->>'provider_commission_id'
    for key share;
    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='commission_mapping_missing',processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,'commission_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_commission_adjustments(
      commission_id,provider_id,provider_adjustment_id,adjustment_type,amount_minor,
      currency,minor_unit_scale,provider_state,source_event_id,effective_at
    ) values (
      v_commission.id,v_provider,p_normalized_event->>'provider_adjustment_id',
      p_normalized_event->>'adjustment_type',(p_normalized_event->>'amount_minor')::bigint,
      p_normalized_event->>'currency',(p_normalized_event->>'minor_unit_scale')::smallint,
      p_normalized_event->>'provider_state',p_provider_event_id,
      nullif(p_normalized_event->>'effective_at','')::timestamptz
    ) on conflict(provider_id,provider_adjustment_id) do nothing
    returning id into v_adjustment_id;

    if v_adjustment_id is null then
      select * into v_existing_commission_adjustment
      from private.affiliate_commission_adjustments a
      where a.provider_id=v_provider
        and a.provider_adjustment_id=p_normalized_event->>'provider_adjustment_id'
      for key share;
      if v_existing_commission_adjustment.commission_id<>v_commission.id
         or v_existing_commission_adjustment.adjustment_type<>p_normalized_event->>'adjustment_type'
         or v_existing_commission_adjustment.amount_minor<>(p_normalized_event->>'amount_minor')::bigint
         or v_existing_commission_adjustment.currency<>p_normalized_event->>'currency'
         or v_existing_commission_adjustment.minor_unit_scale<>(p_normalized_event->>'minor_unit_scale')::smallint then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='commission_adjustment_identity_conflict',processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,'commission_adjustment_identity_conflict'::text;
        return;
      end if;
    end if;
  end if;

  update private.affiliate_provider_event_receipts_v2
  set processing_state='processed',outcome_code='applied',processed_at=now()
  where id=v_receipt_id;

  return query select 'processed'::text,v_receipt_id,'applied'::text;
end
$$;

revoke all on function private.ingest_rewardful_event_v1(text,text,text,bytea,jsonb)
  from public,anon,authenticated;
grant execute on function private.ingest_rewardful_event_v1(text,text,text,bytea,jsonb)
  to service_role;

       or p_normalized_event->>'currency' is null
       or (p_normalized_event->>'currency') !~ '^[A-Z]{3}
      raise exception 'rewardful_sale_invalid_financial_fields';
    end if;

    v_amount := (p_normalized_event->>'amount_minor')::bigint;
    v_currency := p_normalized_event->>'currency';
    v_scale := (p_normalized_event->>'minor_unit_scale')::smallint;

    select * into v_attribution
    from private.affiliate_provider_referral_attributions a
    where a.provider_id=v_provider
      and a.provider_referral_id=p_normalized_event->>'provider_referral_id'
      and a.verification_state='verified'
    for key share;

    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='verified_referral_mapping_missing',
          processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,
        'verified_referral_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_provider_sales(
      provider_id,provider_sale_id,referral_attribution_id,click_id,
      workspace_id,direction_id,amount_minor,currency,minor_unit_scale,
      provider_state,occurred_at,provider_updated_at
    ) values (
      v_provider,p_normalized_event->>'provider_sale_id',v_attribution.id,
      v_attribution.click_id,v_attribution.workspace_id,v_attribution.direction_id,
      v_amount,v_currency,v_scale,p_normalized_event->>'provider_state',
      nullif(p_normalized_event->>'occurred_at','')::timestamptz,
      nullif(p_normalized_event->>'provider_updated_at','')::timestamptz
    )
    on conflict(provider_id,provider_sale_id) do nothing
    returning id into v_sale_id;

    if v_sale_id is null then
      select * into v_sale from private.affiliate_provider_sales s
      where s.provider_id=v_provider
        and s.provider_sale_id=p_normalized_event->>'provider_sale_id'
      for update;
      if v_sale.amount_minor<>v_amount or v_sale.currency<>v_currency
         or v_sale.minor_unit_scale<>v_scale
         or v_sale.referral_attribution_id<>v_attribution.id then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='sale_financial_basis_or_attribution_conflict',
            processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,
          'sale_financial_basis_or_attribution_conflict'::text;
        return;
      end if;
      v_sale_id:=v_sale.id;
    end if;

    for v_item in select value from jsonb_array_elements(
      coalesce(p_normalized_event->'commissions','[]'::jsonb)
    )
    loop
      v_count:=v_count+1;
      if jsonb_typeof(v_item)<>'object'
         or (v_item - array['provider_commission_id','amount_minor','currency',
                           'minor_unit_scale','provider_state'])<>'{}'::jsonb
         or nullif(v_item->>'provider_commission_id','') is null
         or length(v_item->>'provider_commission_id')>180
         or (v_item->>'amount_minor') !~ '^[0-9]{1,18}$'
         or (v_item->>'minor_unit_scale') !~ '^[0-6]$'
         or (v_item->>'currency') !~ '^[A-Z]{3}$'
         or nullif(v_item->>'provider_state','') is null then
        raise exception 'rewardful_commission_invalid_normalized_fields';
      end if;

      insert into private.affiliate_provider_commissions(
        sale_id,provider_id,provider_commission_id,amount_minor,currency,
        minor_unit_scale,provider_state
      ) values (
        v_sale_id,v_provider,v_item->>'provider_commission_id',
        (v_item->>'amount_minor')::bigint,v_item->>'currency',
        (v_item->>'minor_unit_scale')::smallint,v_item->>'provider_state'
      ) on conflict(provider_id,provider_commission_id) do nothing
      returning id into v_commission_id;

      if v_commission_id is null then
        select * into v_commission from private.affiliate_provider_commissions c
        where c.provider_id=v_provider
          and c.provider_commission_id=v_item->>'provider_commission_id'
        for update;
        if v_commission.sale_id<>v_sale_id
           or v_commission.amount_minor<>(v_item->>'amount_minor')::bigint
           or v_commission.currency<>v_item->>'currency'
           or v_commission.minor_unit_scale<>(v_item->>'minor_unit_scale')::smallint then
          raise exception 'rewardful_commission_financial_basis_conflict';
        end if;
      end if;
    end loop;

  elsif v_kind='sale_adjustment' then
    if (p_normalized_event - array[
      'kind','provider_sale_id','provider_adjustment_id','adjustment_type',
      'amount_minor','currency','minor_unit_scale','effective_at'
    ]) <> '{}'::jsonb then
      raise exception 'rewardful_sale_adjustment_unknown_fields';
    end if;
    if nullif(p_normalized_event->>'provider_sale_id','') is null
       or nullif(p_normalized_event->>'provider_adjustment_id','') is null
       or p_normalized_event->>'adjustment_type' not in ('refund','reversal','correction')
       or (p_normalized_event->>'amount_minor') !~ '^[1-9][0-9]{0,17}$'
       or (p_normalized_event->>'currency') !~ '^[A-Z]{3}$'
       or (p_normalized_event->>'minor_unit_scale') !~ '^[0-6]$' then
      raise exception 'rewardful_sale_adjustment_invalid_fields';
    end if;

    select * into v_sale from private.affiliate_provider_sales s
    where s.provider_id=v_provider and s.provider_sale_id=p_normalized_event->>'provider_sale_id'
    for key share;
    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='sale_mapping_missing',processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,'sale_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_sale_adjustments(
      sale_id,provider_id,provider_adjustment_id,adjustment_type,amount_minor,
      currency,minor_unit_scale,source_event_id,effective_at
    ) values (
      v_sale.id,v_provider,p_normalized_event->>'provider_adjustment_id',
      p_normalized_event->>'adjustment_type',(p_normalized_event->>'amount_minor')::bigint,
      p_normalized_event->>'currency',(p_normalized_event->>'minor_unit_scale')::smallint,
      p_provider_event_id,nullif(p_normalized_event->>'effective_at','')::timestamptz
    ) on conflict(provider_id,provider_adjustment_id) do nothing
    returning id into v_adjustment_id;

    if v_adjustment_id is null then
      select * into v_existing_sale_adjustment
      from private.affiliate_sale_adjustments a
      where a.provider_id=v_provider
        and a.provider_adjustment_id=p_normalized_event->>'provider_adjustment_id'
      for key share;
      if v_existing_sale_adjustment.sale_id<>v_sale.id
         or v_existing_sale_adjustment.adjustment_type<>p_normalized_event->>'adjustment_type'
         or v_existing_sale_adjustment.amount_minor<>(p_normalized_event->>'amount_minor')::bigint
         or v_existing_sale_adjustment.currency<>p_normalized_event->>'currency'
         or v_existing_sale_adjustment.minor_unit_scale<>(p_normalized_event->>'minor_unit_scale')::smallint then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='sale_adjustment_identity_conflict',processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,'sale_adjustment_identity_conflict'::text;
        return;
      end if;
    end if;

  elsif v_kind='commission_adjustment' then
    if (p_normalized_event - array[
      'kind','provider_commission_id','provider_adjustment_id','adjustment_type',
      'amount_minor','currency','minor_unit_scale','provider_state','effective_at'
    ]) <> '{}'::jsonb then
      raise exception 'rewardful_commission_adjustment_unknown_fields';
    end if;
    if nullif(p_normalized_event->>'provider_commission_id','') is null
       or nullif(p_normalized_event->>'provider_adjustment_id','') is null
       or p_normalized_event->>'adjustment_type' not in ('refund','reversal','correction')
       or (p_normalized_event->>'amount_minor') !~ '^[1-9][0-9]{0,17}$'
       or (p_normalized_event->>'currency') !~ '^[A-Z]{3}$'
       or (p_normalized_event->>'minor_unit_scale') !~ '^[0-6]$' then
      raise exception 'rewardful_commission_adjustment_invalid_fields';
    end if;

    select * into v_commission from private.affiliate_provider_commissions c
    where c.provider_id=v_provider
      and c.provider_commission_id=p_normalized_event->>'provider_commission_id'
    for key share;
    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='commission_mapping_missing',processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,'commission_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_commission_adjustments(
      commission_id,provider_id,provider_adjustment_id,adjustment_type,amount_minor,
      currency,minor_unit_scale,provider_state,source_event_id,effective_at
    ) values (
      v_commission.id,v_provider,p_normalized_event->>'provider_adjustment_id',
      p_normalized_event->>'adjustment_type',(p_normalized_event->>'amount_minor')::bigint,
      p_normalized_event->>'currency',(p_normalized_event->>'minor_unit_scale')::smallint,
      p_normalized_event->>'provider_state',p_provider_event_id,
      nullif(p_normalized_event->>'effective_at','')::timestamptz
    ) on conflict(provider_id,provider_adjustment_id) do nothing
    returning id into v_adjustment_id;

    if v_adjustment_id is null then
      select * into v_existing_commission_adjustment
      from private.affiliate_commission_adjustments a
      where a.provider_id=v_provider
        and a.provider_adjustment_id=p_normalized_event->>'provider_adjustment_id'
      for key share;
      if v_existing_commission_adjustment.commission_id<>v_commission.id
         or v_existing_commission_adjustment.adjustment_type<>p_normalized_event->>'adjustment_type'
         or v_existing_commission_adjustment.amount_minor<>(p_normalized_event->>'amount_minor')::bigint
         or v_existing_commission_adjustment.currency<>p_normalized_event->>'currency'
         or v_existing_commission_adjustment.minor_unit_scale<>(p_normalized_event->>'minor_unit_scale')::smallint then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='commission_adjustment_identity_conflict',processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,'commission_adjustment_identity_conflict'::text;
        return;
      end if;
    end if;
  end if;

  update private.affiliate_provider_event_receipts_v2
  set processing_state='processed',outcome_code='applied',processed_at=now()
  where id=v_receipt_id;

  return query select 'processed'::text,v_receipt_id,'applied'::text;
end
$$;

revoke all on function private.ingest_rewardful_event_v1(text,text,text,bytea,jsonb)
  from public,anon,authenticated;
grant execute on function private.ingest_rewardful_event_v1(text,text,text,bytea,jsonb)
  to service_role;

       or nullif(p_normalized_event->>'provider_state','') is null then
      raise exception 'rewardful_sale_invalid_financial_fields';
    end if;

    v_amount := (p_normalized_event->>'amount_minor')::bigint;
    v_currency := p_normalized_event->>'currency';
    v_scale := (p_normalized_event->>'minor_unit_scale')::smallint;

    select * into v_attribution
    from private.affiliate_provider_referral_attributions a
    where a.provider_id=v_provider
      and a.provider_referral_id=p_normalized_event->>'provider_referral_id'
      and a.verification_state='verified'
    for key share;

    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='verified_referral_mapping_missing',
          processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,
        'verified_referral_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_provider_sales(
      provider_id,provider_sale_id,referral_attribution_id,click_id,
      workspace_id,direction_id,amount_minor,currency,minor_unit_scale,
      provider_state,occurred_at,provider_updated_at
    ) values (
      v_provider,p_normalized_event->>'provider_sale_id',v_attribution.id,
      v_attribution.click_id,v_attribution.workspace_id,v_attribution.direction_id,
      v_amount,v_currency,v_scale,p_normalized_event->>'provider_state',
      nullif(p_normalized_event->>'occurred_at','')::timestamptz,
      nullif(p_normalized_event->>'provider_updated_at','')::timestamptz
    )
    on conflict(provider_id,provider_sale_id) do nothing
    returning id into v_sale_id;

    if v_sale_id is null then
      select * into v_sale from private.affiliate_provider_sales s
      where s.provider_id=v_provider
        and s.provider_sale_id=p_normalized_event->>'provider_sale_id'
      for update;
      if v_sale.amount_minor<>v_amount or v_sale.currency<>v_currency
         or v_sale.minor_unit_scale<>v_scale
         or v_sale.referral_attribution_id<>v_attribution.id then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='sale_financial_basis_or_attribution_conflict',
            processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,
          'sale_financial_basis_or_attribution_conflict'::text;
        return;
      end if;
      v_sale_id:=v_sale.id;
    end if;

    for v_item in select value from jsonb_array_elements(
      coalesce(p_normalized_event->'commissions','[]'::jsonb)
    )
    loop
      v_count:=v_count+1;
      if jsonb_typeof(v_item)<>'object'
         or (v_item - array['provider_commission_id','amount_minor','currency',
                           'minor_unit_scale','provider_state'])<>'{}'::jsonb
         or nullif(v_item->>'provider_commission_id','') is null
         or length(v_item->>'provider_commission_id')>180
         or (v_item->>'amount_minor') !~ '^[0-9]{1,18}$'
         or (v_item->>'minor_unit_scale') !~ '^[0-6]$'
         or (v_item->>'currency') !~ '^[A-Z]{3}$'
         or nullif(v_item->>'provider_state','') is null then
        raise exception 'rewardful_commission_invalid_normalized_fields';
      end if;

      insert into private.affiliate_provider_commissions(
        sale_id,provider_id,provider_commission_id,amount_minor,currency,
        minor_unit_scale,provider_state
      ) values (
        v_sale_id,v_provider,v_item->>'provider_commission_id',
        (v_item->>'amount_minor')::bigint,v_item->>'currency',
        (v_item->>'minor_unit_scale')::smallint,v_item->>'provider_state'
      ) on conflict(provider_id,provider_commission_id) do nothing
      returning id into v_commission_id;

      if v_commission_id is null then
        select * into v_commission from private.affiliate_provider_commissions c
        where c.provider_id=v_provider
          and c.provider_commission_id=v_item->>'provider_commission_id'
        for update;
        if v_commission.sale_id<>v_sale_id
           or v_commission.amount_minor<>(v_item->>'amount_minor')::bigint
           or v_commission.currency<>v_item->>'currency'
           or v_commission.minor_unit_scale<>(v_item->>'minor_unit_scale')::smallint then
          raise exception 'rewardful_commission_financial_basis_conflict';
        end if;
      end if;
    end loop;

  elsif v_kind='sale_adjustment' then
    if (p_normalized_event - array[
      'kind','provider_sale_id','provider_adjustment_id','adjustment_type',
      'amount_minor','currency','minor_unit_scale','effective_at'
    ]) <> '{}'::jsonb then
      raise exception 'rewardful_sale_adjustment_unknown_fields';
    end if;
    if nullif(p_normalized_event->>'provider_sale_id','') is null
       or nullif(p_normalized_event->>'provider_adjustment_id','') is null
       or p_normalized_event->>'adjustment_type' not in ('refund','reversal','correction')
       or (p_normalized_event->>'amount_minor') !~ '^[1-9][0-9]{0,17}$'
       or (p_normalized_event->>'currency') !~ '^[A-Z]{3}$'
       or (p_normalized_event->>'minor_unit_scale') !~ '^[0-6]$' then
      raise exception 'rewardful_sale_adjustment_invalid_fields';
    end if;

    select * into v_sale from private.affiliate_provider_sales s
    where s.provider_id=v_provider and s.provider_sale_id=p_normalized_event->>'provider_sale_id'
    for key share;
    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='sale_mapping_missing',processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,'sale_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_sale_adjustments(
      sale_id,provider_id,provider_adjustment_id,adjustment_type,amount_minor,
      currency,minor_unit_scale,source_event_id,effective_at
    ) values (
      v_sale.id,v_provider,p_normalized_event->>'provider_adjustment_id',
      p_normalized_event->>'adjustment_type',(p_normalized_event->>'amount_minor')::bigint,
      p_normalized_event->>'currency',(p_normalized_event->>'minor_unit_scale')::smallint,
      p_provider_event_id,nullif(p_normalized_event->>'effective_at','')::timestamptz
    ) on conflict(provider_id,provider_adjustment_id) do nothing
    returning id into v_adjustment_id;

    if v_adjustment_id is null then
      select * into v_existing_sale_adjustment
      from private.affiliate_sale_adjustments a
      where a.provider_id=v_provider
        and a.provider_adjustment_id=p_normalized_event->>'provider_adjustment_id'
      for key share;
      if v_existing_sale_adjustment.sale_id<>v_sale.id
         or v_existing_sale_adjustment.adjustment_type<>p_normalized_event->>'adjustment_type'
         or v_existing_sale_adjustment.amount_minor<>(p_normalized_event->>'amount_minor')::bigint
         or v_existing_sale_adjustment.currency<>p_normalized_event->>'currency'
         or v_existing_sale_adjustment.minor_unit_scale<>(p_normalized_event->>'minor_unit_scale')::smallint then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='sale_adjustment_identity_conflict',processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,'sale_adjustment_identity_conflict'::text;
        return;
      end if;
    end if;

  elsif v_kind='commission_adjustment' then
    if (p_normalized_event - array[
      'kind','provider_commission_id','provider_adjustment_id','adjustment_type',
      'amount_minor','currency','minor_unit_scale','provider_state','effective_at'
    ]) <> '{}'::jsonb then
      raise exception 'rewardful_commission_adjustment_unknown_fields';
    end if;
    if nullif(p_normalized_event->>'provider_commission_id','') is null
       or nullif(p_normalized_event->>'provider_adjustment_id','') is null
       or p_normalized_event->>'adjustment_type' not in ('refund','reversal','correction')
       or (p_normalized_event->>'amount_minor') !~ '^[1-9][0-9]{0,17}$'
       or (p_normalized_event->>'currency') !~ '^[A-Z]{3}$'
       or (p_normalized_event->>'minor_unit_scale') !~ '^[0-6]$' then
      raise exception 'rewardful_commission_adjustment_invalid_fields';
    end if;

    select * into v_commission from private.affiliate_provider_commissions c
    where c.provider_id=v_provider
      and c.provider_commission_id=p_normalized_event->>'provider_commission_id'
    for key share;
    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='commission_mapping_missing',processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,'commission_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_commission_adjustments(
      commission_id,provider_id,provider_adjustment_id,adjustment_type,amount_minor,
      currency,minor_unit_scale,provider_state,source_event_id,effective_at
    ) values (
      v_commission.id,v_provider,p_normalized_event->>'provider_adjustment_id',
      p_normalized_event->>'adjustment_type',(p_normalized_event->>'amount_minor')::bigint,
      p_normalized_event->>'currency',(p_normalized_event->>'minor_unit_scale')::smallint,
      p_normalized_event->>'provider_state',p_provider_event_id,
      nullif(p_normalized_event->>'effective_at','')::timestamptz
    ) on conflict(provider_id,provider_adjustment_id) do nothing
    returning id into v_adjustment_id;

    if v_adjustment_id is null then
      select * into v_existing_commission_adjustment
      from private.affiliate_commission_adjustments a
      where a.provider_id=v_provider
        and a.provider_adjustment_id=p_normalized_event->>'provider_adjustment_id'
      for key share;
      if v_existing_commission_adjustment.commission_id<>v_commission.id
         or v_existing_commission_adjustment.adjustment_type<>p_normalized_event->>'adjustment_type'
         or v_existing_commission_adjustment.amount_minor<>(p_normalized_event->>'amount_minor')::bigint
         or v_existing_commission_adjustment.currency<>p_normalized_event->>'currency'
         or v_existing_commission_adjustment.minor_unit_scale<>(p_normalized_event->>'minor_unit_scale')::smallint then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='commission_adjustment_identity_conflict',processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,'commission_adjustment_identity_conflict'::text;
        return;
      end if;
    end if;
  end if;

  update private.affiliate_provider_event_receipts_v2
  set processing_state='processed',outcome_code='applied',processed_at=now()
  where id=v_receipt_id;

  return query select 'processed'::text,v_receipt_id,'applied'::text;
end
$$;

revoke all on function private.ingest_rewardful_event_v1(text,text,text,bytea,jsonb)
  from public,anon,authenticated;
grant execute on function private.ingest_rewardful_event_v1(text,text,text,bytea,jsonb)
  to service_role;

         or v_item->>'minor_unit_scale' is null
         or (v_item->>'minor_unit_scale') !~ '^[0-6]
        raise exception 'rewardful_commission_invalid_normalized_fields';
      end if;

      insert into private.affiliate_provider_commissions(
        sale_id,provider_id,provider_commission_id,amount_minor,currency,
        minor_unit_scale,provider_state
      ) values (
        v_sale_id,v_provider,v_item->>'provider_commission_id',
        (v_item->>'amount_minor')::bigint,v_item->>'currency',
        (v_item->>'minor_unit_scale')::smallint,v_item->>'provider_state'
      ) on conflict(provider_id,provider_commission_id) do nothing
      returning id into v_commission_id;

      if v_commission_id is null then
        select * into v_commission from private.affiliate_provider_commissions c
        where c.provider_id=v_provider
          and c.provider_commission_id=v_item->>'provider_commission_id'
        for update;
        if v_commission.sale_id<>v_sale_id
           or v_commission.amount_minor<>(v_item->>'amount_minor')::bigint
           or v_commission.currency<>v_item->>'currency'
           or v_commission.minor_unit_scale<>(v_item->>'minor_unit_scale')::smallint then
          raise exception 'rewardful_commission_financial_basis_conflict';
        end if;
      end if;
    end loop;

  elsif v_kind='sale_adjustment' then
    if (p_normalized_event - array[
      'kind','provider_sale_id','provider_adjustment_id','adjustment_type',
      'amount_minor','currency','minor_unit_scale','effective_at'
    ]) <> '{}'::jsonb then
      raise exception 'rewardful_sale_adjustment_unknown_fields';
    end if;
    if nullif(p_normalized_event->>'provider_sale_id','') is null
       or nullif(p_normalized_event->>'provider_adjustment_id','') is null
       or p_normalized_event->>'adjustment_type' not in ('refund','reversal','correction')
       or (p_normalized_event->>'amount_minor') !~ '^[1-9][0-9]{0,17}$'
       or (p_normalized_event->>'currency') !~ '^[A-Z]{3}$'
       or (p_normalized_event->>'minor_unit_scale') !~ '^[0-6]$' then
      raise exception 'rewardful_sale_adjustment_invalid_fields';
    end if;

    select * into v_sale from private.affiliate_provider_sales s
    where s.provider_id=v_provider and s.provider_sale_id=p_normalized_event->>'provider_sale_id'
    for key share;
    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='sale_mapping_missing',processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,'sale_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_sale_adjustments(
      sale_id,provider_id,provider_adjustment_id,adjustment_type,amount_minor,
      currency,minor_unit_scale,source_event_id,effective_at
    ) values (
      v_sale.id,v_provider,p_normalized_event->>'provider_adjustment_id',
      p_normalized_event->>'adjustment_type',(p_normalized_event->>'amount_minor')::bigint,
      p_normalized_event->>'currency',(p_normalized_event->>'minor_unit_scale')::smallint,
      p_provider_event_id,nullif(p_normalized_event->>'effective_at','')::timestamptz
    ) on conflict(provider_id,provider_adjustment_id) do nothing
    returning id into v_adjustment_id;

    if v_adjustment_id is null then
      select * into v_existing_sale_adjustment
      from private.affiliate_sale_adjustments a
      where a.provider_id=v_provider
        and a.provider_adjustment_id=p_normalized_event->>'provider_adjustment_id'
      for key share;
      if v_existing_sale_adjustment.sale_id<>v_sale.id
         or v_existing_sale_adjustment.adjustment_type<>p_normalized_event->>'adjustment_type'
         or v_existing_sale_adjustment.amount_minor<>(p_normalized_event->>'amount_minor')::bigint
         or v_existing_sale_adjustment.currency<>p_normalized_event->>'currency'
         or v_existing_sale_adjustment.minor_unit_scale<>(p_normalized_event->>'minor_unit_scale')::smallint then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='sale_adjustment_identity_conflict',processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,'sale_adjustment_identity_conflict'::text;
        return;
      end if;
    end if;

  elsif v_kind='commission_adjustment' then
    if (p_normalized_event - array[
      'kind','provider_commission_id','provider_adjustment_id','adjustment_type',
      'amount_minor','currency','minor_unit_scale','provider_state','effective_at'
    ]) <> '{}'::jsonb then
      raise exception 'rewardful_commission_adjustment_unknown_fields';
    end if;
    if nullif(p_normalized_event->>'provider_commission_id','') is null
       or nullif(p_normalized_event->>'provider_adjustment_id','') is null
       or p_normalized_event->>'adjustment_type' not in ('refund','reversal','correction')
       or (p_normalized_event->>'amount_minor') !~ '^[1-9][0-9]{0,17}$'
       or (p_normalized_event->>'currency') !~ '^[A-Z]{3}$'
       or (p_normalized_event->>'minor_unit_scale') !~ '^[0-6]$' then
      raise exception 'rewardful_commission_adjustment_invalid_fields';
    end if;

    select * into v_commission from private.affiliate_provider_commissions c
    where c.provider_id=v_provider
      and c.provider_commission_id=p_normalized_event->>'provider_commission_id'
    for key share;
    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='commission_mapping_missing',processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,'commission_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_commission_adjustments(
      commission_id,provider_id,provider_adjustment_id,adjustment_type,amount_minor,
      currency,minor_unit_scale,provider_state,source_event_id,effective_at
    ) values (
      v_commission.id,v_provider,p_normalized_event->>'provider_adjustment_id',
      p_normalized_event->>'adjustment_type',(p_normalized_event->>'amount_minor')::bigint,
      p_normalized_event->>'currency',(p_normalized_event->>'minor_unit_scale')::smallint,
      p_normalized_event->>'provider_state',p_provider_event_id,
      nullif(p_normalized_event->>'effective_at','')::timestamptz
    ) on conflict(provider_id,provider_adjustment_id) do nothing
    returning id into v_adjustment_id;

    if v_adjustment_id is null then
      select * into v_existing_commission_adjustment
      from private.affiliate_commission_adjustments a
      where a.provider_id=v_provider
        and a.provider_adjustment_id=p_normalized_event->>'provider_adjustment_id'
      for key share;
      if v_existing_commission_adjustment.commission_id<>v_commission.id
         or v_existing_commission_adjustment.adjustment_type<>p_normalized_event->>'adjustment_type'
         or v_existing_commission_adjustment.amount_minor<>(p_normalized_event->>'amount_minor')::bigint
         or v_existing_commission_adjustment.currency<>p_normalized_event->>'currency'
         or v_existing_commission_adjustment.minor_unit_scale<>(p_normalized_event->>'minor_unit_scale')::smallint then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='commission_adjustment_identity_conflict',processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,'commission_adjustment_identity_conflict'::text;
        return;
      end if;
    end if;
  end if;

  update private.affiliate_provider_event_receipts_v2
  set processing_state='processed',outcome_code='applied',processed_at=now()
  where id=v_receipt_id;

  return query select 'processed'::text,v_receipt_id,'applied'::text;
end
$$;

revoke all on function private.ingest_rewardful_event_v1(text,text,text,bytea,jsonb)
  from public,anon,authenticated;
grant execute on function private.ingest_rewardful_event_v1(text,text,text,bytea,jsonb)
  to service_role;

       or p_normalized_event->>'minor_unit_scale' is null
       or (p_normalized_event->>'minor_unit_scale') !~ '^[0-6]
      raise exception 'rewardful_sale_invalid_financial_fields';
    end if;

    v_amount := (p_normalized_event->>'amount_minor')::bigint;
    v_currency := p_normalized_event->>'currency';
    v_scale := (p_normalized_event->>'minor_unit_scale')::smallint;

    select * into v_attribution
    from private.affiliate_provider_referral_attributions a
    where a.provider_id=v_provider
      and a.provider_referral_id=p_normalized_event->>'provider_referral_id'
      and a.verification_state='verified'
    for key share;

    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='verified_referral_mapping_missing',
          processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,
        'verified_referral_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_provider_sales(
      provider_id,provider_sale_id,referral_attribution_id,click_id,
      workspace_id,direction_id,amount_minor,currency,minor_unit_scale,
      provider_state,occurred_at,provider_updated_at
    ) values (
      v_provider,p_normalized_event->>'provider_sale_id',v_attribution.id,
      v_attribution.click_id,v_attribution.workspace_id,v_attribution.direction_id,
      v_amount,v_currency,v_scale,p_normalized_event->>'provider_state',
      nullif(p_normalized_event->>'occurred_at','')::timestamptz,
      nullif(p_normalized_event->>'provider_updated_at','')::timestamptz
    )
    on conflict(provider_id,provider_sale_id) do nothing
    returning id into v_sale_id;

    if v_sale_id is null then
      select * into v_sale from private.affiliate_provider_sales s
      where s.provider_id=v_provider
        and s.provider_sale_id=p_normalized_event->>'provider_sale_id'
      for update;
      if v_sale.amount_minor<>v_amount or v_sale.currency<>v_currency
         or v_sale.minor_unit_scale<>v_scale
         or v_sale.referral_attribution_id<>v_attribution.id then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='sale_financial_basis_or_attribution_conflict',
            processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,
          'sale_financial_basis_or_attribution_conflict'::text;
        return;
      end if;
      v_sale_id:=v_sale.id;
    end if;

    for v_item in select value from jsonb_array_elements(
      coalesce(p_normalized_event->'commissions','[]'::jsonb)
    )
    loop
      v_count:=v_count+1;
      if jsonb_typeof(v_item)<>'object'
         or (v_item - array['provider_commission_id','amount_minor','currency',
                           'minor_unit_scale','provider_state'])<>'{}'::jsonb
         or nullif(v_item->>'provider_commission_id','') is null
         or length(v_item->>'provider_commission_id')>180
         or (v_item->>'amount_minor') !~ '^[0-9]{1,18}$'
         or (v_item->>'minor_unit_scale') !~ '^[0-6]$'
         or (v_item->>'currency') !~ '^[A-Z]{3}$'
         or nullif(v_item->>'provider_state','') is null then
        raise exception 'rewardful_commission_invalid_normalized_fields';
      end if;

      insert into private.affiliate_provider_commissions(
        sale_id,provider_id,provider_commission_id,amount_minor,currency,
        minor_unit_scale,provider_state
      ) values (
        v_sale_id,v_provider,v_item->>'provider_commission_id',
        (v_item->>'amount_minor')::bigint,v_item->>'currency',
        (v_item->>'minor_unit_scale')::smallint,v_item->>'provider_state'
      ) on conflict(provider_id,provider_commission_id) do nothing
      returning id into v_commission_id;

      if v_commission_id is null then
        select * into v_commission from private.affiliate_provider_commissions c
        where c.provider_id=v_provider
          and c.provider_commission_id=v_item->>'provider_commission_id'
        for update;
        if v_commission.sale_id<>v_sale_id
           or v_commission.amount_minor<>(v_item->>'amount_minor')::bigint
           or v_commission.currency<>v_item->>'currency'
           or v_commission.minor_unit_scale<>(v_item->>'minor_unit_scale')::smallint then
          raise exception 'rewardful_commission_financial_basis_conflict';
        end if;
      end if;
    end loop;

  elsif v_kind='sale_adjustment' then
    if (p_normalized_event - array[
      'kind','provider_sale_id','provider_adjustment_id','adjustment_type',
      'amount_minor','currency','minor_unit_scale','effective_at'
    ]) <> '{}'::jsonb then
      raise exception 'rewardful_sale_adjustment_unknown_fields';
    end if;
    if nullif(p_normalized_event->>'provider_sale_id','') is null
       or nullif(p_normalized_event->>'provider_adjustment_id','') is null
       or p_normalized_event->>'adjustment_type' not in ('refund','reversal','correction')
       or (p_normalized_event->>'amount_minor') !~ '^[1-9][0-9]{0,17}$'
       or (p_normalized_event->>'currency') !~ '^[A-Z]{3}$'
       or (p_normalized_event->>'minor_unit_scale') !~ '^[0-6]$' then
      raise exception 'rewardful_sale_adjustment_invalid_fields';
    end if;

    select * into v_sale from private.affiliate_provider_sales s
    where s.provider_id=v_provider and s.provider_sale_id=p_normalized_event->>'provider_sale_id'
    for key share;
    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='sale_mapping_missing',processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,'sale_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_sale_adjustments(
      sale_id,provider_id,provider_adjustment_id,adjustment_type,amount_minor,
      currency,minor_unit_scale,source_event_id,effective_at
    ) values (
      v_sale.id,v_provider,p_normalized_event->>'provider_adjustment_id',
      p_normalized_event->>'adjustment_type',(p_normalized_event->>'amount_minor')::bigint,
      p_normalized_event->>'currency',(p_normalized_event->>'minor_unit_scale')::smallint,
      p_provider_event_id,nullif(p_normalized_event->>'effective_at','')::timestamptz
    ) on conflict(provider_id,provider_adjustment_id) do nothing
    returning id into v_adjustment_id;

    if v_adjustment_id is null then
      select * into v_existing_sale_adjustment
      from private.affiliate_sale_adjustments a
      where a.provider_id=v_provider
        and a.provider_adjustment_id=p_normalized_event->>'provider_adjustment_id'
      for key share;
      if v_existing_sale_adjustment.sale_id<>v_sale.id
         or v_existing_sale_adjustment.adjustment_type<>p_normalized_event->>'adjustment_type'
         or v_existing_sale_adjustment.amount_minor<>(p_normalized_event->>'amount_minor')::bigint
         or v_existing_sale_adjustment.currency<>p_normalized_event->>'currency'
         or v_existing_sale_adjustment.minor_unit_scale<>(p_normalized_event->>'minor_unit_scale')::smallint then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='sale_adjustment_identity_conflict',processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,'sale_adjustment_identity_conflict'::text;
        return;
      end if;
    end if;

  elsif v_kind='commission_adjustment' then
    if (p_normalized_event - array[
      'kind','provider_commission_id','provider_adjustment_id','adjustment_type',
      'amount_minor','currency','minor_unit_scale','provider_state','effective_at'
    ]) <> '{}'::jsonb then
      raise exception 'rewardful_commission_adjustment_unknown_fields';
    end if;
    if nullif(p_normalized_event->>'provider_commission_id','') is null
       or nullif(p_normalized_event->>'provider_adjustment_id','') is null
       or p_normalized_event->>'adjustment_type' not in ('refund','reversal','correction')
       or (p_normalized_event->>'amount_minor') !~ '^[1-9][0-9]{0,17}$'
       or (p_normalized_event->>'currency') !~ '^[A-Z]{3}$'
       or (p_normalized_event->>'minor_unit_scale') !~ '^[0-6]$' then
      raise exception 'rewardful_commission_adjustment_invalid_fields';
    end if;

    select * into v_commission from private.affiliate_provider_commissions c
    where c.provider_id=v_provider
      and c.provider_commission_id=p_normalized_event->>'provider_commission_id'
    for key share;
    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='commission_mapping_missing',processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,'commission_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_commission_adjustments(
      commission_id,provider_id,provider_adjustment_id,adjustment_type,amount_minor,
      currency,minor_unit_scale,provider_state,source_event_id,effective_at
    ) values (
      v_commission.id,v_provider,p_normalized_event->>'provider_adjustment_id',
      p_normalized_event->>'adjustment_type',(p_normalized_event->>'amount_minor')::bigint,
      p_normalized_event->>'currency',(p_normalized_event->>'minor_unit_scale')::smallint,
      p_normalized_event->>'provider_state',p_provider_event_id,
      nullif(p_normalized_event->>'effective_at','')::timestamptz
    ) on conflict(provider_id,provider_adjustment_id) do nothing
    returning id into v_adjustment_id;

    if v_adjustment_id is null then
      select * into v_existing_commission_adjustment
      from private.affiliate_commission_adjustments a
      where a.provider_id=v_provider
        and a.provider_adjustment_id=p_normalized_event->>'provider_adjustment_id'
      for key share;
      if v_existing_commission_adjustment.commission_id<>v_commission.id
         or v_existing_commission_adjustment.adjustment_type<>p_normalized_event->>'adjustment_type'
         or v_existing_commission_adjustment.amount_minor<>(p_normalized_event->>'amount_minor')::bigint
         or v_existing_commission_adjustment.currency<>p_normalized_event->>'currency'
         or v_existing_commission_adjustment.minor_unit_scale<>(p_normalized_event->>'minor_unit_scale')::smallint then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='commission_adjustment_identity_conflict',processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,'commission_adjustment_identity_conflict'::text;
        return;
      end if;
    end if;
  end if;

  update private.affiliate_provider_event_receipts_v2
  set processing_state='processed',outcome_code='applied',processed_at=now()
  where id=v_receipt_id;

  return query select 'processed'::text,v_receipt_id,'applied'::text;
end
$$;

revoke all on function private.ingest_rewardful_event_v1(text,text,text,bytea,jsonb)
  from public,anon,authenticated;
grant execute on function private.ingest_rewardful_event_v1(text,text,text,bytea,jsonb)
  to service_role;

       or p_normalized_event->>'currency' is null
       or (p_normalized_event->>'currency') !~ '^[A-Z]{3}
      raise exception 'rewardful_sale_invalid_financial_fields';
    end if;

    v_amount := (p_normalized_event->>'amount_minor')::bigint;
    v_currency := p_normalized_event->>'currency';
    v_scale := (p_normalized_event->>'minor_unit_scale')::smallint;

    select * into v_attribution
    from private.affiliate_provider_referral_attributions a
    where a.provider_id=v_provider
      and a.provider_referral_id=p_normalized_event->>'provider_referral_id'
      and a.verification_state='verified'
    for key share;

    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='verified_referral_mapping_missing',
          processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,
        'verified_referral_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_provider_sales(
      provider_id,provider_sale_id,referral_attribution_id,click_id,
      workspace_id,direction_id,amount_minor,currency,minor_unit_scale,
      provider_state,occurred_at,provider_updated_at
    ) values (
      v_provider,p_normalized_event->>'provider_sale_id',v_attribution.id,
      v_attribution.click_id,v_attribution.workspace_id,v_attribution.direction_id,
      v_amount,v_currency,v_scale,p_normalized_event->>'provider_state',
      nullif(p_normalized_event->>'occurred_at','')::timestamptz,
      nullif(p_normalized_event->>'provider_updated_at','')::timestamptz
    )
    on conflict(provider_id,provider_sale_id) do nothing
    returning id into v_sale_id;

    if v_sale_id is null then
      select * into v_sale from private.affiliate_provider_sales s
      where s.provider_id=v_provider
        and s.provider_sale_id=p_normalized_event->>'provider_sale_id'
      for update;
      if v_sale.amount_minor<>v_amount or v_sale.currency<>v_currency
         or v_sale.minor_unit_scale<>v_scale
         or v_sale.referral_attribution_id<>v_attribution.id then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='sale_financial_basis_or_attribution_conflict',
            processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,
          'sale_financial_basis_or_attribution_conflict'::text;
        return;
      end if;
      v_sale_id:=v_sale.id;
    end if;

    for v_item in select value from jsonb_array_elements(
      coalesce(p_normalized_event->'commissions','[]'::jsonb)
    )
    loop
      v_count:=v_count+1;
      if jsonb_typeof(v_item)<>'object'
         or (v_item - array['provider_commission_id','amount_minor','currency',
                           'minor_unit_scale','provider_state'])<>'{}'::jsonb
         or nullif(v_item->>'provider_commission_id','') is null
         or length(v_item->>'provider_commission_id')>180
         or (v_item->>'amount_minor') !~ '^[0-9]{1,18}$'
         or (v_item->>'minor_unit_scale') !~ '^[0-6]$'
         or (v_item->>'currency') !~ '^[A-Z]{3}$'
         or nullif(v_item->>'provider_state','') is null then
        raise exception 'rewardful_commission_invalid_normalized_fields';
      end if;

      insert into private.affiliate_provider_commissions(
        sale_id,provider_id,provider_commission_id,amount_minor,currency,
        minor_unit_scale,provider_state
      ) values (
        v_sale_id,v_provider,v_item->>'provider_commission_id',
        (v_item->>'amount_minor')::bigint,v_item->>'currency',
        (v_item->>'minor_unit_scale')::smallint,v_item->>'provider_state'
      ) on conflict(provider_id,provider_commission_id) do nothing
      returning id into v_commission_id;

      if v_commission_id is null then
        select * into v_commission from private.affiliate_provider_commissions c
        where c.provider_id=v_provider
          and c.provider_commission_id=v_item->>'provider_commission_id'
        for update;
        if v_commission.sale_id<>v_sale_id
           or v_commission.amount_minor<>(v_item->>'amount_minor')::bigint
           or v_commission.currency<>v_item->>'currency'
           or v_commission.minor_unit_scale<>(v_item->>'minor_unit_scale')::smallint then
          raise exception 'rewardful_commission_financial_basis_conflict';
        end if;
      end if;
    end loop;

  elsif v_kind='sale_adjustment' then
    if (p_normalized_event - array[
      'kind','provider_sale_id','provider_adjustment_id','adjustment_type',
      'amount_minor','currency','minor_unit_scale','effective_at'
    ]) <> '{}'::jsonb then
      raise exception 'rewardful_sale_adjustment_unknown_fields';
    end if;
    if nullif(p_normalized_event->>'provider_sale_id','') is null
       or nullif(p_normalized_event->>'provider_adjustment_id','') is null
       or p_normalized_event->>'adjustment_type' not in ('refund','reversal','correction')
       or (p_normalized_event->>'amount_minor') !~ '^[1-9][0-9]{0,17}$'
       or (p_normalized_event->>'currency') !~ '^[A-Z]{3}$'
       or (p_normalized_event->>'minor_unit_scale') !~ '^[0-6]$' then
      raise exception 'rewardful_sale_adjustment_invalid_fields';
    end if;

    select * into v_sale from private.affiliate_provider_sales s
    where s.provider_id=v_provider and s.provider_sale_id=p_normalized_event->>'provider_sale_id'
    for key share;
    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='sale_mapping_missing',processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,'sale_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_sale_adjustments(
      sale_id,provider_id,provider_adjustment_id,adjustment_type,amount_minor,
      currency,minor_unit_scale,source_event_id,effective_at
    ) values (
      v_sale.id,v_provider,p_normalized_event->>'provider_adjustment_id',
      p_normalized_event->>'adjustment_type',(p_normalized_event->>'amount_minor')::bigint,
      p_normalized_event->>'currency',(p_normalized_event->>'minor_unit_scale')::smallint,
      p_provider_event_id,nullif(p_normalized_event->>'effective_at','')::timestamptz
    ) on conflict(provider_id,provider_adjustment_id) do nothing
    returning id into v_adjustment_id;

    if v_adjustment_id is null then
      select * into v_existing_sale_adjustment
      from private.affiliate_sale_adjustments a
      where a.provider_id=v_provider
        and a.provider_adjustment_id=p_normalized_event->>'provider_adjustment_id'
      for key share;
      if v_existing_sale_adjustment.sale_id<>v_sale.id
         or v_existing_sale_adjustment.adjustment_type<>p_normalized_event->>'adjustment_type'
         or v_existing_sale_adjustment.amount_minor<>(p_normalized_event->>'amount_minor')::bigint
         or v_existing_sale_adjustment.currency<>p_normalized_event->>'currency'
         or v_existing_sale_adjustment.minor_unit_scale<>(p_normalized_event->>'minor_unit_scale')::smallint then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='sale_adjustment_identity_conflict',processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,'sale_adjustment_identity_conflict'::text;
        return;
      end if;
    end if;

  elsif v_kind='commission_adjustment' then
    if (p_normalized_event - array[
      'kind','provider_commission_id','provider_adjustment_id','adjustment_type',
      'amount_minor','currency','minor_unit_scale','provider_state','effective_at'
    ]) <> '{}'::jsonb then
      raise exception 'rewardful_commission_adjustment_unknown_fields';
    end if;
    if nullif(p_normalized_event->>'provider_commission_id','') is null
       or nullif(p_normalized_event->>'provider_adjustment_id','') is null
       or p_normalized_event->>'adjustment_type' not in ('refund','reversal','correction')
       or (p_normalized_event->>'amount_minor') !~ '^[1-9][0-9]{0,17}$'
       or (p_normalized_event->>'currency') !~ '^[A-Z]{3}$'
       or (p_normalized_event->>'minor_unit_scale') !~ '^[0-6]$' then
      raise exception 'rewardful_commission_adjustment_invalid_fields';
    end if;

    select * into v_commission from private.affiliate_provider_commissions c
    where c.provider_id=v_provider
      and c.provider_commission_id=p_normalized_event->>'provider_commission_id'
    for key share;
    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='commission_mapping_missing',processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,'commission_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_commission_adjustments(
      commission_id,provider_id,provider_adjustment_id,adjustment_type,amount_minor,
      currency,minor_unit_scale,provider_state,source_event_id,effective_at
    ) values (
      v_commission.id,v_provider,p_normalized_event->>'provider_adjustment_id',
      p_normalized_event->>'adjustment_type',(p_normalized_event->>'amount_minor')::bigint,
      p_normalized_event->>'currency',(p_normalized_event->>'minor_unit_scale')::smallint,
      p_normalized_event->>'provider_state',p_provider_event_id,
      nullif(p_normalized_event->>'effective_at','')::timestamptz
    ) on conflict(provider_id,provider_adjustment_id) do nothing
    returning id into v_adjustment_id;

    if v_adjustment_id is null then
      select * into v_existing_commission_adjustment
      from private.affiliate_commission_adjustments a
      where a.provider_id=v_provider
        and a.provider_adjustment_id=p_normalized_event->>'provider_adjustment_id'
      for key share;
      if v_existing_commission_adjustment.commission_id<>v_commission.id
         or v_existing_commission_adjustment.adjustment_type<>p_normalized_event->>'adjustment_type'
         or v_existing_commission_adjustment.amount_minor<>(p_normalized_event->>'amount_minor')::bigint
         or v_existing_commission_adjustment.currency<>p_normalized_event->>'currency'
         or v_existing_commission_adjustment.minor_unit_scale<>(p_normalized_event->>'minor_unit_scale')::smallint then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='commission_adjustment_identity_conflict',processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,'commission_adjustment_identity_conflict'::text;
        return;
      end if;
    end if;
  end if;

  update private.affiliate_provider_event_receipts_v2
  set processing_state='processed',outcome_code='applied',processed_at=now()
  where id=v_receipt_id;

  return query select 'processed'::text,v_receipt_id,'applied'::text;
end
$$;

revoke all on function private.ingest_rewardful_event_v1(text,text,text,bytea,jsonb)
  from public,anon,authenticated;
grant execute on function private.ingest_rewardful_event_v1(text,text,text,bytea,jsonb)
  to service_role;

       or nullif(p_normalized_event->>'provider_state','') is null then
      raise exception 'rewardful_sale_invalid_financial_fields';
    end if;

    v_amount := (p_normalized_event->>'amount_minor')::bigint;
    v_currency := p_normalized_event->>'currency';
    v_scale := (p_normalized_event->>'minor_unit_scale')::smallint;

    select * into v_attribution
    from private.affiliate_provider_referral_attributions a
    where a.provider_id=v_provider
      and a.provider_referral_id=p_normalized_event->>'provider_referral_id'
      and a.verification_state='verified'
    for key share;

    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='verified_referral_mapping_missing',
          processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,
        'verified_referral_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_provider_sales(
      provider_id,provider_sale_id,referral_attribution_id,click_id,
      workspace_id,direction_id,amount_minor,currency,minor_unit_scale,
      provider_state,occurred_at,provider_updated_at
    ) values (
      v_provider,p_normalized_event->>'provider_sale_id',v_attribution.id,
      v_attribution.click_id,v_attribution.workspace_id,v_attribution.direction_id,
      v_amount,v_currency,v_scale,p_normalized_event->>'provider_state',
      nullif(p_normalized_event->>'occurred_at','')::timestamptz,
      nullif(p_normalized_event->>'provider_updated_at','')::timestamptz
    )
    on conflict(provider_id,provider_sale_id) do nothing
    returning id into v_sale_id;

    if v_sale_id is null then
      select * into v_sale from private.affiliate_provider_sales s
      where s.provider_id=v_provider
        and s.provider_sale_id=p_normalized_event->>'provider_sale_id'
      for update;
      if v_sale.amount_minor<>v_amount or v_sale.currency<>v_currency
         or v_sale.minor_unit_scale<>v_scale
         or v_sale.referral_attribution_id<>v_attribution.id then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='sale_financial_basis_or_attribution_conflict',
            processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,
          'sale_financial_basis_or_attribution_conflict'::text;
        return;
      end if;
      v_sale_id:=v_sale.id;
    end if;

    for v_item in select value from jsonb_array_elements(
      coalesce(p_normalized_event->'commissions','[]'::jsonb)
    )
    loop
      v_count:=v_count+1;
      if jsonb_typeof(v_item)<>'object'
         or (v_item - array['provider_commission_id','amount_minor','currency',
                           'minor_unit_scale','provider_state'])<>'{}'::jsonb
         or nullif(v_item->>'provider_commission_id','') is null
         or length(v_item->>'provider_commission_id')>180
         or (v_item->>'amount_minor') !~ '^[0-9]{1,18}$'
         or (v_item->>'minor_unit_scale') !~ '^[0-6]$'
         or (v_item->>'currency') !~ '^[A-Z]{3}$'
         or nullif(v_item->>'provider_state','') is null then
        raise exception 'rewardful_commission_invalid_normalized_fields';
      end if;

      insert into private.affiliate_provider_commissions(
        sale_id,provider_id,provider_commission_id,amount_minor,currency,
        minor_unit_scale,provider_state
      ) values (
        v_sale_id,v_provider,v_item->>'provider_commission_id',
        (v_item->>'amount_minor')::bigint,v_item->>'currency',
        (v_item->>'minor_unit_scale')::smallint,v_item->>'provider_state'
      ) on conflict(provider_id,provider_commission_id) do nothing
      returning id into v_commission_id;

      if v_commission_id is null then
        select * into v_commission from private.affiliate_provider_commissions c
        where c.provider_id=v_provider
          and c.provider_commission_id=v_item->>'provider_commission_id'
        for update;
        if v_commission.sale_id<>v_sale_id
           or v_commission.amount_minor<>(v_item->>'amount_minor')::bigint
           or v_commission.currency<>v_item->>'currency'
           or v_commission.minor_unit_scale<>(v_item->>'minor_unit_scale')::smallint then
          raise exception 'rewardful_commission_financial_basis_conflict';
        end if;
      end if;
    end loop;

  elsif v_kind='sale_adjustment' then
    if (p_normalized_event - array[
      'kind','provider_sale_id','provider_adjustment_id','adjustment_type',
      'amount_minor','currency','minor_unit_scale','effective_at'
    ]) <> '{}'::jsonb then
      raise exception 'rewardful_sale_adjustment_unknown_fields';
    end if;
    if nullif(p_normalized_event->>'provider_sale_id','') is null
       or nullif(p_normalized_event->>'provider_adjustment_id','') is null
       or p_normalized_event->>'adjustment_type' not in ('refund','reversal','correction')
       or (p_normalized_event->>'amount_minor') !~ '^[1-9][0-9]{0,17}$'
       or (p_normalized_event->>'currency') !~ '^[A-Z]{3}$'
       or (p_normalized_event->>'minor_unit_scale') !~ '^[0-6]$' then
      raise exception 'rewardful_sale_adjustment_invalid_fields';
    end if;

    select * into v_sale from private.affiliate_provider_sales s
    where s.provider_id=v_provider and s.provider_sale_id=p_normalized_event->>'provider_sale_id'
    for key share;
    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='sale_mapping_missing',processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,'sale_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_sale_adjustments(
      sale_id,provider_id,provider_adjustment_id,adjustment_type,amount_minor,
      currency,minor_unit_scale,source_event_id,effective_at
    ) values (
      v_sale.id,v_provider,p_normalized_event->>'provider_adjustment_id',
      p_normalized_event->>'adjustment_type',(p_normalized_event->>'amount_minor')::bigint,
      p_normalized_event->>'currency',(p_normalized_event->>'minor_unit_scale')::smallint,
      p_provider_event_id,nullif(p_normalized_event->>'effective_at','')::timestamptz
    ) on conflict(provider_id,provider_adjustment_id) do nothing
    returning id into v_adjustment_id;

    if v_adjustment_id is null then
      select * into v_existing_sale_adjustment
      from private.affiliate_sale_adjustments a
      where a.provider_id=v_provider
        and a.provider_adjustment_id=p_normalized_event->>'provider_adjustment_id'
      for key share;
      if v_existing_sale_adjustment.sale_id<>v_sale.id
         or v_existing_sale_adjustment.adjustment_type<>p_normalized_event->>'adjustment_type'
         or v_existing_sale_adjustment.amount_minor<>(p_normalized_event->>'amount_minor')::bigint
         or v_existing_sale_adjustment.currency<>p_normalized_event->>'currency'
         or v_existing_sale_adjustment.minor_unit_scale<>(p_normalized_event->>'minor_unit_scale')::smallint then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='sale_adjustment_identity_conflict',processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,'sale_adjustment_identity_conflict'::text;
        return;
      end if;
    end if;

  elsif v_kind='commission_adjustment' then
    if (p_normalized_event - array[
      'kind','provider_commission_id','provider_adjustment_id','adjustment_type',
      'amount_minor','currency','minor_unit_scale','provider_state','effective_at'
    ]) <> '{}'::jsonb then
      raise exception 'rewardful_commission_adjustment_unknown_fields';
    end if;
    if nullif(p_normalized_event->>'provider_commission_id','') is null
       or nullif(p_normalized_event->>'provider_adjustment_id','') is null
       or p_normalized_event->>'adjustment_type' not in ('refund','reversal','correction')
       or (p_normalized_event->>'amount_minor') !~ '^[1-9][0-9]{0,17}$'
       or (p_normalized_event->>'currency') !~ '^[A-Z]{3}$'
       or (p_normalized_event->>'minor_unit_scale') !~ '^[0-6]$' then
      raise exception 'rewardful_commission_adjustment_invalid_fields';
    end if;

    select * into v_commission from private.affiliate_provider_commissions c
    where c.provider_id=v_provider
      and c.provider_commission_id=p_normalized_event->>'provider_commission_id'
    for key share;
    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='commission_mapping_missing',processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,'commission_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_commission_adjustments(
      commission_id,provider_id,provider_adjustment_id,adjustment_type,amount_minor,
      currency,minor_unit_scale,provider_state,source_event_id,effective_at
    ) values (
      v_commission.id,v_provider,p_normalized_event->>'provider_adjustment_id',
      p_normalized_event->>'adjustment_type',(p_normalized_event->>'amount_minor')::bigint,
      p_normalized_event->>'currency',(p_normalized_event->>'minor_unit_scale')::smallint,
      p_normalized_event->>'provider_state',p_provider_event_id,
      nullif(p_normalized_event->>'effective_at','')::timestamptz
    ) on conflict(provider_id,provider_adjustment_id) do nothing
    returning id into v_adjustment_id;

    if v_adjustment_id is null then
      select * into v_existing_commission_adjustment
      from private.affiliate_commission_adjustments a
      where a.provider_id=v_provider
        and a.provider_adjustment_id=p_normalized_event->>'provider_adjustment_id'
      for key share;
      if v_existing_commission_adjustment.commission_id<>v_commission.id
         or v_existing_commission_adjustment.adjustment_type<>p_normalized_event->>'adjustment_type'
         or v_existing_commission_adjustment.amount_minor<>(p_normalized_event->>'amount_minor')::bigint
         or v_existing_commission_adjustment.currency<>p_normalized_event->>'currency'
         or v_existing_commission_adjustment.minor_unit_scale<>(p_normalized_event->>'minor_unit_scale')::smallint then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='commission_adjustment_identity_conflict',processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,'commission_adjustment_identity_conflict'::text;
        return;
      end if;
    end if;
  end if;

  update private.affiliate_provider_event_receipts_v2
  set processing_state='processed',outcome_code='applied',processed_at=now()
  where id=v_receipt_id;

  return query select 'processed'::text,v_receipt_id,'applied'::text;
end
$$;

revoke all on function private.ingest_rewardful_event_v1(text,text,text,bytea,jsonb)
  from public,anon,authenticated;
grant execute on function private.ingest_rewardful_event_v1(text,text,text,bytea,jsonb)
  to service_role;

         or v_item->>'currency' is null
         or (v_item->>'currency') !~ '^[A-Z]{3}
        raise exception 'rewardful_commission_invalid_normalized_fields';
      end if;

      insert into private.affiliate_provider_commissions(
        sale_id,provider_id,provider_commission_id,amount_minor,currency,
        minor_unit_scale,provider_state
      ) values (
        v_sale_id,v_provider,v_item->>'provider_commission_id',
        (v_item->>'amount_minor')::bigint,v_item->>'currency',
        (v_item->>'minor_unit_scale')::smallint,v_item->>'provider_state'
      ) on conflict(provider_id,provider_commission_id) do nothing
      returning id into v_commission_id;

      if v_commission_id is null then
        select * into v_commission from private.affiliate_provider_commissions c
        where c.provider_id=v_provider
          and c.provider_commission_id=v_item->>'provider_commission_id'
        for update;
        if v_commission.sale_id<>v_sale_id
           or v_commission.amount_minor<>(v_item->>'amount_minor')::bigint
           or v_commission.currency<>v_item->>'currency'
           or v_commission.minor_unit_scale<>(v_item->>'minor_unit_scale')::smallint then
          raise exception 'rewardful_commission_financial_basis_conflict';
        end if;
      end if;
    end loop;

  elsif v_kind='sale_adjustment' then
    if (p_normalized_event - array[
      'kind','provider_sale_id','provider_adjustment_id','adjustment_type',
      'amount_minor','currency','minor_unit_scale','effective_at'
    ]) <> '{}'::jsonb then
      raise exception 'rewardful_sale_adjustment_unknown_fields';
    end if;
    if nullif(p_normalized_event->>'provider_sale_id','') is null
       or nullif(p_normalized_event->>'provider_adjustment_id','') is null
       or p_normalized_event->>'adjustment_type' not in ('refund','reversal','correction')
       or (p_normalized_event->>'amount_minor') !~ '^[1-9][0-9]{0,17}$'
       or (p_normalized_event->>'currency') !~ '^[A-Z]{3}$'
       or (p_normalized_event->>'minor_unit_scale') !~ '^[0-6]$' then
      raise exception 'rewardful_sale_adjustment_invalid_fields';
    end if;

    select * into v_sale from private.affiliate_provider_sales s
    where s.provider_id=v_provider and s.provider_sale_id=p_normalized_event->>'provider_sale_id'
    for key share;
    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='sale_mapping_missing',processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,'sale_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_sale_adjustments(
      sale_id,provider_id,provider_adjustment_id,adjustment_type,amount_minor,
      currency,minor_unit_scale,source_event_id,effective_at
    ) values (
      v_sale.id,v_provider,p_normalized_event->>'provider_adjustment_id',
      p_normalized_event->>'adjustment_type',(p_normalized_event->>'amount_minor')::bigint,
      p_normalized_event->>'currency',(p_normalized_event->>'minor_unit_scale')::smallint,
      p_provider_event_id,nullif(p_normalized_event->>'effective_at','')::timestamptz
    ) on conflict(provider_id,provider_adjustment_id) do nothing
    returning id into v_adjustment_id;

    if v_adjustment_id is null then
      select * into v_existing_sale_adjustment
      from private.affiliate_sale_adjustments a
      where a.provider_id=v_provider
        and a.provider_adjustment_id=p_normalized_event->>'provider_adjustment_id'
      for key share;
      if v_existing_sale_adjustment.sale_id<>v_sale.id
         or v_existing_sale_adjustment.adjustment_type<>p_normalized_event->>'adjustment_type'
         or v_existing_sale_adjustment.amount_minor<>(p_normalized_event->>'amount_minor')::bigint
         or v_existing_sale_adjustment.currency<>p_normalized_event->>'currency'
         or v_existing_sale_adjustment.minor_unit_scale<>(p_normalized_event->>'minor_unit_scale')::smallint then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='sale_adjustment_identity_conflict',processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,'sale_adjustment_identity_conflict'::text;
        return;
      end if;
    end if;

  elsif v_kind='commission_adjustment' then
    if (p_normalized_event - array[
      'kind','provider_commission_id','provider_adjustment_id','adjustment_type',
      'amount_minor','currency','minor_unit_scale','provider_state','effective_at'
    ]) <> '{}'::jsonb then
      raise exception 'rewardful_commission_adjustment_unknown_fields';
    end if;
    if nullif(p_normalized_event->>'provider_commission_id','') is null
       or nullif(p_normalized_event->>'provider_adjustment_id','') is null
       or p_normalized_event->>'adjustment_type' not in ('refund','reversal','correction')
       or (p_normalized_event->>'amount_minor') !~ '^[1-9][0-9]{0,17}$'
       or (p_normalized_event->>'currency') !~ '^[A-Z]{3}$'
       or (p_normalized_event->>'minor_unit_scale') !~ '^[0-6]$' then
      raise exception 'rewardful_commission_adjustment_invalid_fields';
    end if;

    select * into v_commission from private.affiliate_provider_commissions c
    where c.provider_id=v_provider
      and c.provider_commission_id=p_normalized_event->>'provider_commission_id'
    for key share;
    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='commission_mapping_missing',processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,'commission_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_commission_adjustments(
      commission_id,provider_id,provider_adjustment_id,adjustment_type,amount_minor,
      currency,minor_unit_scale,provider_state,source_event_id,effective_at
    ) values (
      v_commission.id,v_provider,p_normalized_event->>'provider_adjustment_id',
      p_normalized_event->>'adjustment_type',(p_normalized_event->>'amount_minor')::bigint,
      p_normalized_event->>'currency',(p_normalized_event->>'minor_unit_scale')::smallint,
      p_normalized_event->>'provider_state',p_provider_event_id,
      nullif(p_normalized_event->>'effective_at','')::timestamptz
    ) on conflict(provider_id,provider_adjustment_id) do nothing
    returning id into v_adjustment_id;

    if v_adjustment_id is null then
      select * into v_existing_commission_adjustment
      from private.affiliate_commission_adjustments a
      where a.provider_id=v_provider
        and a.provider_adjustment_id=p_normalized_event->>'provider_adjustment_id'
      for key share;
      if v_existing_commission_adjustment.commission_id<>v_commission.id
         or v_existing_commission_adjustment.adjustment_type<>p_normalized_event->>'adjustment_type'
         or v_existing_commission_adjustment.amount_minor<>(p_normalized_event->>'amount_minor')::bigint
         or v_existing_commission_adjustment.currency<>p_normalized_event->>'currency'
         or v_existing_commission_adjustment.minor_unit_scale<>(p_normalized_event->>'minor_unit_scale')::smallint then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='commission_adjustment_identity_conflict',processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,'commission_adjustment_identity_conflict'::text;
        return;
      end if;
    end if;
  end if;

  update private.affiliate_provider_event_receipts_v2
  set processing_state='processed',outcome_code='applied',processed_at=now()
  where id=v_receipt_id;

  return query select 'processed'::text,v_receipt_id,'applied'::text;
end
$$;

revoke all on function private.ingest_rewardful_event_v1(text,text,text,bytea,jsonb)
  from public,anon,authenticated;
grant execute on function private.ingest_rewardful_event_v1(text,text,text,bytea,jsonb)
  to service_role;

       or p_normalized_event->>'minor_unit_scale' is null
       or (p_normalized_event->>'minor_unit_scale') !~ '^[0-6]
      raise exception 'rewardful_sale_invalid_financial_fields';
    end if;

    v_amount := (p_normalized_event->>'amount_minor')::bigint;
    v_currency := p_normalized_event->>'currency';
    v_scale := (p_normalized_event->>'minor_unit_scale')::smallint;

    select * into v_attribution
    from private.affiliate_provider_referral_attributions a
    where a.provider_id=v_provider
      and a.provider_referral_id=p_normalized_event->>'provider_referral_id'
      and a.verification_state='verified'
    for key share;

    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='verified_referral_mapping_missing',
          processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,
        'verified_referral_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_provider_sales(
      provider_id,provider_sale_id,referral_attribution_id,click_id,
      workspace_id,direction_id,amount_minor,currency,minor_unit_scale,
      provider_state,occurred_at,provider_updated_at
    ) values (
      v_provider,p_normalized_event->>'provider_sale_id',v_attribution.id,
      v_attribution.click_id,v_attribution.workspace_id,v_attribution.direction_id,
      v_amount,v_currency,v_scale,p_normalized_event->>'provider_state',
      nullif(p_normalized_event->>'occurred_at','')::timestamptz,
      nullif(p_normalized_event->>'provider_updated_at','')::timestamptz
    )
    on conflict(provider_id,provider_sale_id) do nothing
    returning id into v_sale_id;

    if v_sale_id is null then
      select * into v_sale from private.affiliate_provider_sales s
      where s.provider_id=v_provider
        and s.provider_sale_id=p_normalized_event->>'provider_sale_id'
      for update;
      if v_sale.amount_minor<>v_amount or v_sale.currency<>v_currency
         or v_sale.minor_unit_scale<>v_scale
         or v_sale.referral_attribution_id<>v_attribution.id then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='sale_financial_basis_or_attribution_conflict',
            processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,
          'sale_financial_basis_or_attribution_conflict'::text;
        return;
      end if;
      v_sale_id:=v_sale.id;
    end if;

    for v_item in select value from jsonb_array_elements(
      coalesce(p_normalized_event->'commissions','[]'::jsonb)
    )
    loop
      v_count:=v_count+1;
      if jsonb_typeof(v_item)<>'object'
         or (v_item - array['provider_commission_id','amount_minor','currency',
                           'minor_unit_scale','provider_state'])<>'{}'::jsonb
         or nullif(v_item->>'provider_commission_id','') is null
         or length(v_item->>'provider_commission_id')>180
         or (v_item->>'amount_minor') !~ '^[0-9]{1,18}$'
         or (v_item->>'minor_unit_scale') !~ '^[0-6]$'
         or (v_item->>'currency') !~ '^[A-Z]{3}$'
         or nullif(v_item->>'provider_state','') is null then
        raise exception 'rewardful_commission_invalid_normalized_fields';
      end if;

      insert into private.affiliate_provider_commissions(
        sale_id,provider_id,provider_commission_id,amount_minor,currency,
        minor_unit_scale,provider_state
      ) values (
        v_sale_id,v_provider,v_item->>'provider_commission_id',
        (v_item->>'amount_minor')::bigint,v_item->>'currency',
        (v_item->>'minor_unit_scale')::smallint,v_item->>'provider_state'
      ) on conflict(provider_id,provider_commission_id) do nothing
      returning id into v_commission_id;

      if v_commission_id is null then
        select * into v_commission from private.affiliate_provider_commissions c
        where c.provider_id=v_provider
          and c.provider_commission_id=v_item->>'provider_commission_id'
        for update;
        if v_commission.sale_id<>v_sale_id
           or v_commission.amount_minor<>(v_item->>'amount_minor')::bigint
           or v_commission.currency<>v_item->>'currency'
           or v_commission.minor_unit_scale<>(v_item->>'minor_unit_scale')::smallint then
          raise exception 'rewardful_commission_financial_basis_conflict';
        end if;
      end if;
    end loop;

  elsif v_kind='sale_adjustment' then
    if (p_normalized_event - array[
      'kind','provider_sale_id','provider_adjustment_id','adjustment_type',
      'amount_minor','currency','minor_unit_scale','effective_at'
    ]) <> '{}'::jsonb then
      raise exception 'rewardful_sale_adjustment_unknown_fields';
    end if;
    if nullif(p_normalized_event->>'provider_sale_id','') is null
       or nullif(p_normalized_event->>'provider_adjustment_id','') is null
       or p_normalized_event->>'adjustment_type' not in ('refund','reversal','correction')
       or (p_normalized_event->>'amount_minor') !~ '^[1-9][0-9]{0,17}$'
       or (p_normalized_event->>'currency') !~ '^[A-Z]{3}$'
       or (p_normalized_event->>'minor_unit_scale') !~ '^[0-6]$' then
      raise exception 'rewardful_sale_adjustment_invalid_fields';
    end if;

    select * into v_sale from private.affiliate_provider_sales s
    where s.provider_id=v_provider and s.provider_sale_id=p_normalized_event->>'provider_sale_id'
    for key share;
    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='sale_mapping_missing',processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,'sale_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_sale_adjustments(
      sale_id,provider_id,provider_adjustment_id,adjustment_type,amount_minor,
      currency,minor_unit_scale,source_event_id,effective_at
    ) values (
      v_sale.id,v_provider,p_normalized_event->>'provider_adjustment_id',
      p_normalized_event->>'adjustment_type',(p_normalized_event->>'amount_minor')::bigint,
      p_normalized_event->>'currency',(p_normalized_event->>'minor_unit_scale')::smallint,
      p_provider_event_id,nullif(p_normalized_event->>'effective_at','')::timestamptz
    ) on conflict(provider_id,provider_adjustment_id) do nothing
    returning id into v_adjustment_id;

    if v_adjustment_id is null then
      select * into v_existing_sale_adjustment
      from private.affiliate_sale_adjustments a
      where a.provider_id=v_provider
        and a.provider_adjustment_id=p_normalized_event->>'provider_adjustment_id'
      for key share;
      if v_existing_sale_adjustment.sale_id<>v_sale.id
         or v_existing_sale_adjustment.adjustment_type<>p_normalized_event->>'adjustment_type'
         or v_existing_sale_adjustment.amount_minor<>(p_normalized_event->>'amount_minor')::bigint
         or v_existing_sale_adjustment.currency<>p_normalized_event->>'currency'
         or v_existing_sale_adjustment.minor_unit_scale<>(p_normalized_event->>'minor_unit_scale')::smallint then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='sale_adjustment_identity_conflict',processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,'sale_adjustment_identity_conflict'::text;
        return;
      end if;
    end if;

  elsif v_kind='commission_adjustment' then
    if (p_normalized_event - array[
      'kind','provider_commission_id','provider_adjustment_id','adjustment_type',
      'amount_minor','currency','minor_unit_scale','provider_state','effective_at'
    ]) <> '{}'::jsonb then
      raise exception 'rewardful_commission_adjustment_unknown_fields';
    end if;
    if nullif(p_normalized_event->>'provider_commission_id','') is null
       or nullif(p_normalized_event->>'provider_adjustment_id','') is null
       or p_normalized_event->>'adjustment_type' not in ('refund','reversal','correction')
       or (p_normalized_event->>'amount_minor') !~ '^[1-9][0-9]{0,17}$'
       or (p_normalized_event->>'currency') !~ '^[A-Z]{3}$'
       or (p_normalized_event->>'minor_unit_scale') !~ '^[0-6]$' then
      raise exception 'rewardful_commission_adjustment_invalid_fields';
    end if;

    select * into v_commission from private.affiliate_provider_commissions c
    where c.provider_id=v_provider
      and c.provider_commission_id=p_normalized_event->>'provider_commission_id'
    for key share;
    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='commission_mapping_missing',processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,'commission_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_commission_adjustments(
      commission_id,provider_id,provider_adjustment_id,adjustment_type,amount_minor,
      currency,minor_unit_scale,provider_state,source_event_id,effective_at
    ) values (
      v_commission.id,v_provider,p_normalized_event->>'provider_adjustment_id',
      p_normalized_event->>'adjustment_type',(p_normalized_event->>'amount_minor')::bigint,
      p_normalized_event->>'currency',(p_normalized_event->>'minor_unit_scale')::smallint,
      p_normalized_event->>'provider_state',p_provider_event_id,
      nullif(p_normalized_event->>'effective_at','')::timestamptz
    ) on conflict(provider_id,provider_adjustment_id) do nothing
    returning id into v_adjustment_id;

    if v_adjustment_id is null then
      select * into v_existing_commission_adjustment
      from private.affiliate_commission_adjustments a
      where a.provider_id=v_provider
        and a.provider_adjustment_id=p_normalized_event->>'provider_adjustment_id'
      for key share;
      if v_existing_commission_adjustment.commission_id<>v_commission.id
         or v_existing_commission_adjustment.adjustment_type<>p_normalized_event->>'adjustment_type'
         or v_existing_commission_adjustment.amount_minor<>(p_normalized_event->>'amount_minor')::bigint
         or v_existing_commission_adjustment.currency<>p_normalized_event->>'currency'
         or v_existing_commission_adjustment.minor_unit_scale<>(p_normalized_event->>'minor_unit_scale')::smallint then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='commission_adjustment_identity_conflict',processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,'commission_adjustment_identity_conflict'::text;
        return;
      end if;
    end if;
  end if;

  update private.affiliate_provider_event_receipts_v2
  set processing_state='processed',outcome_code='applied',processed_at=now()
  where id=v_receipt_id;

  return query select 'processed'::text,v_receipt_id,'applied'::text;
end
$$;

revoke all on function private.ingest_rewardful_event_v1(text,text,text,bytea,jsonb)
  from public,anon,authenticated;
grant execute on function private.ingest_rewardful_event_v1(text,text,text,bytea,jsonb)
  to service_role;

       or p_normalized_event->>'currency' is null
       or (p_normalized_event->>'currency') !~ '^[A-Z]{3}
      raise exception 'rewardful_sale_invalid_financial_fields';
    end if;

    v_amount := (p_normalized_event->>'amount_minor')::bigint;
    v_currency := p_normalized_event->>'currency';
    v_scale := (p_normalized_event->>'minor_unit_scale')::smallint;

    select * into v_attribution
    from private.affiliate_provider_referral_attributions a
    where a.provider_id=v_provider
      and a.provider_referral_id=p_normalized_event->>'provider_referral_id'
      and a.verification_state='verified'
    for key share;

    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='verified_referral_mapping_missing',
          processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,
        'verified_referral_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_provider_sales(
      provider_id,provider_sale_id,referral_attribution_id,click_id,
      workspace_id,direction_id,amount_minor,currency,minor_unit_scale,
      provider_state,occurred_at,provider_updated_at
    ) values (
      v_provider,p_normalized_event->>'provider_sale_id',v_attribution.id,
      v_attribution.click_id,v_attribution.workspace_id,v_attribution.direction_id,
      v_amount,v_currency,v_scale,p_normalized_event->>'provider_state',
      nullif(p_normalized_event->>'occurred_at','')::timestamptz,
      nullif(p_normalized_event->>'provider_updated_at','')::timestamptz
    )
    on conflict(provider_id,provider_sale_id) do nothing
    returning id into v_sale_id;

    if v_sale_id is null then
      select * into v_sale from private.affiliate_provider_sales s
      where s.provider_id=v_provider
        and s.provider_sale_id=p_normalized_event->>'provider_sale_id'
      for update;
      if v_sale.amount_minor<>v_amount or v_sale.currency<>v_currency
         or v_sale.minor_unit_scale<>v_scale
         or v_sale.referral_attribution_id<>v_attribution.id then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='sale_financial_basis_or_attribution_conflict',
            processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,
          'sale_financial_basis_or_attribution_conflict'::text;
        return;
      end if;
      v_sale_id:=v_sale.id;
    end if;

    for v_item in select value from jsonb_array_elements(
      coalesce(p_normalized_event->'commissions','[]'::jsonb)
    )
    loop
      v_count:=v_count+1;
      if jsonb_typeof(v_item)<>'object'
         or (v_item - array['provider_commission_id','amount_minor','currency',
                           'minor_unit_scale','provider_state'])<>'{}'::jsonb
         or nullif(v_item->>'provider_commission_id','') is null
         or length(v_item->>'provider_commission_id')>180
         or (v_item->>'amount_minor') !~ '^[0-9]{1,18}$'
         or (v_item->>'minor_unit_scale') !~ '^[0-6]$'
         or (v_item->>'currency') !~ '^[A-Z]{3}$'
         or nullif(v_item->>'provider_state','') is null then
        raise exception 'rewardful_commission_invalid_normalized_fields';
      end if;

      insert into private.affiliate_provider_commissions(
        sale_id,provider_id,provider_commission_id,amount_minor,currency,
        minor_unit_scale,provider_state
      ) values (
        v_sale_id,v_provider,v_item->>'provider_commission_id',
        (v_item->>'amount_minor')::bigint,v_item->>'currency',
        (v_item->>'minor_unit_scale')::smallint,v_item->>'provider_state'
      ) on conflict(provider_id,provider_commission_id) do nothing
      returning id into v_commission_id;

      if v_commission_id is null then
        select * into v_commission from private.affiliate_provider_commissions c
        where c.provider_id=v_provider
          and c.provider_commission_id=v_item->>'provider_commission_id'
        for update;
        if v_commission.sale_id<>v_sale_id
           or v_commission.amount_minor<>(v_item->>'amount_minor')::bigint
           or v_commission.currency<>v_item->>'currency'
           or v_commission.minor_unit_scale<>(v_item->>'minor_unit_scale')::smallint then
          raise exception 'rewardful_commission_financial_basis_conflict';
        end if;
      end if;
    end loop;

  elsif v_kind='sale_adjustment' then
    if (p_normalized_event - array[
      'kind','provider_sale_id','provider_adjustment_id','adjustment_type',
      'amount_minor','currency','minor_unit_scale','effective_at'
    ]) <> '{}'::jsonb then
      raise exception 'rewardful_sale_adjustment_unknown_fields';
    end if;
    if nullif(p_normalized_event->>'provider_sale_id','') is null
       or nullif(p_normalized_event->>'provider_adjustment_id','') is null
       or p_normalized_event->>'adjustment_type' not in ('refund','reversal','correction')
       or (p_normalized_event->>'amount_minor') !~ '^[1-9][0-9]{0,17}$'
       or (p_normalized_event->>'currency') !~ '^[A-Z]{3}$'
       or (p_normalized_event->>'minor_unit_scale') !~ '^[0-6]$' then
      raise exception 'rewardful_sale_adjustment_invalid_fields';
    end if;

    select * into v_sale from private.affiliate_provider_sales s
    where s.provider_id=v_provider and s.provider_sale_id=p_normalized_event->>'provider_sale_id'
    for key share;
    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='sale_mapping_missing',processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,'sale_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_sale_adjustments(
      sale_id,provider_id,provider_adjustment_id,adjustment_type,amount_minor,
      currency,minor_unit_scale,source_event_id,effective_at
    ) values (
      v_sale.id,v_provider,p_normalized_event->>'provider_adjustment_id',
      p_normalized_event->>'adjustment_type',(p_normalized_event->>'amount_minor')::bigint,
      p_normalized_event->>'currency',(p_normalized_event->>'minor_unit_scale')::smallint,
      p_provider_event_id,nullif(p_normalized_event->>'effective_at','')::timestamptz
    ) on conflict(provider_id,provider_adjustment_id) do nothing
    returning id into v_adjustment_id;

    if v_adjustment_id is null then
      select * into v_existing_sale_adjustment
      from private.affiliate_sale_adjustments a
      where a.provider_id=v_provider
        and a.provider_adjustment_id=p_normalized_event->>'provider_adjustment_id'
      for key share;
      if v_existing_sale_adjustment.sale_id<>v_sale.id
         or v_existing_sale_adjustment.adjustment_type<>p_normalized_event->>'adjustment_type'
         or v_existing_sale_adjustment.amount_minor<>(p_normalized_event->>'amount_minor')::bigint
         or v_existing_sale_adjustment.currency<>p_normalized_event->>'currency'
         or v_existing_sale_adjustment.minor_unit_scale<>(p_normalized_event->>'minor_unit_scale')::smallint then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='sale_adjustment_identity_conflict',processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,'sale_adjustment_identity_conflict'::text;
        return;
      end if;
    end if;

  elsif v_kind='commission_adjustment' then
    if (p_normalized_event - array[
      'kind','provider_commission_id','provider_adjustment_id','adjustment_type',
      'amount_minor','currency','minor_unit_scale','provider_state','effective_at'
    ]) <> '{}'::jsonb then
      raise exception 'rewardful_commission_adjustment_unknown_fields';
    end if;
    if nullif(p_normalized_event->>'provider_commission_id','') is null
       or nullif(p_normalized_event->>'provider_adjustment_id','') is null
       or p_normalized_event->>'adjustment_type' not in ('refund','reversal','correction')
       or (p_normalized_event->>'amount_minor') !~ '^[1-9][0-9]{0,17}$'
       or (p_normalized_event->>'currency') !~ '^[A-Z]{3}$'
       or (p_normalized_event->>'minor_unit_scale') !~ '^[0-6]$' then
      raise exception 'rewardful_commission_adjustment_invalid_fields';
    end if;

    select * into v_commission from private.affiliate_provider_commissions c
    where c.provider_id=v_provider
      and c.provider_commission_id=p_normalized_event->>'provider_commission_id'
    for key share;
    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='commission_mapping_missing',processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,'commission_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_commission_adjustments(
      commission_id,provider_id,provider_adjustment_id,adjustment_type,amount_minor,
      currency,minor_unit_scale,provider_state,source_event_id,effective_at
    ) values (
      v_commission.id,v_provider,p_normalized_event->>'provider_adjustment_id',
      p_normalized_event->>'adjustment_type',(p_normalized_event->>'amount_minor')::bigint,
      p_normalized_event->>'currency',(p_normalized_event->>'minor_unit_scale')::smallint,
      p_normalized_event->>'provider_state',p_provider_event_id,
      nullif(p_normalized_event->>'effective_at','')::timestamptz
    ) on conflict(provider_id,provider_adjustment_id) do nothing
    returning id into v_adjustment_id;

    if v_adjustment_id is null then
      select * into v_existing_commission_adjustment
      from private.affiliate_commission_adjustments a
      where a.provider_id=v_provider
        and a.provider_adjustment_id=p_normalized_event->>'provider_adjustment_id'
      for key share;
      if v_existing_commission_adjustment.commission_id<>v_commission.id
         or v_existing_commission_adjustment.adjustment_type<>p_normalized_event->>'adjustment_type'
         or v_existing_commission_adjustment.amount_minor<>(p_normalized_event->>'amount_minor')::bigint
         or v_existing_commission_adjustment.currency<>p_normalized_event->>'currency'
         or v_existing_commission_adjustment.minor_unit_scale<>(p_normalized_event->>'minor_unit_scale')::smallint then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='commission_adjustment_identity_conflict',processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,'commission_adjustment_identity_conflict'::text;
        return;
      end if;
    end if;
  end if;

  update private.affiliate_provider_event_receipts_v2
  set processing_state='processed',outcome_code='applied',processed_at=now()
  where id=v_receipt_id;

  return query select 'processed'::text,v_receipt_id,'applied'::text;
end
$$;

revoke all on function private.ingest_rewardful_event_v1(text,text,text,bytea,jsonb)
  from public,anon,authenticated;
grant execute on function private.ingest_rewardful_event_v1(text,text,text,bytea,jsonb)
  to service_role;

       or nullif(p_normalized_event->>'provider_state','') is null then
      raise exception 'rewardful_sale_invalid_financial_fields';
    end if;

    v_amount := (p_normalized_event->>'amount_minor')::bigint;
    v_currency := p_normalized_event->>'currency';
    v_scale := (p_normalized_event->>'minor_unit_scale')::smallint;

    select * into v_attribution
    from private.affiliate_provider_referral_attributions a
    where a.provider_id=v_provider
      and a.provider_referral_id=p_normalized_event->>'provider_referral_id'
      and a.verification_state='verified'
    for key share;

    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='verified_referral_mapping_missing',
          processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,
        'verified_referral_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_provider_sales(
      provider_id,provider_sale_id,referral_attribution_id,click_id,
      workspace_id,direction_id,amount_minor,currency,minor_unit_scale,
      provider_state,occurred_at,provider_updated_at
    ) values (
      v_provider,p_normalized_event->>'provider_sale_id',v_attribution.id,
      v_attribution.click_id,v_attribution.workspace_id,v_attribution.direction_id,
      v_amount,v_currency,v_scale,p_normalized_event->>'provider_state',
      nullif(p_normalized_event->>'occurred_at','')::timestamptz,
      nullif(p_normalized_event->>'provider_updated_at','')::timestamptz
    )
    on conflict(provider_id,provider_sale_id) do nothing
    returning id into v_sale_id;

    if v_sale_id is null then
      select * into v_sale from private.affiliate_provider_sales s
      where s.provider_id=v_provider
        and s.provider_sale_id=p_normalized_event->>'provider_sale_id'
      for update;
      if v_sale.amount_minor<>v_amount or v_sale.currency<>v_currency
         or v_sale.minor_unit_scale<>v_scale
         or v_sale.referral_attribution_id<>v_attribution.id then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='sale_financial_basis_or_attribution_conflict',
            processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,
          'sale_financial_basis_or_attribution_conflict'::text;
        return;
      end if;
      v_sale_id:=v_sale.id;
    end if;

    for v_item in select value from jsonb_array_elements(
      coalesce(p_normalized_event->'commissions','[]'::jsonb)
    )
    loop
      v_count:=v_count+1;
      if jsonb_typeof(v_item)<>'object'
         or (v_item - array['provider_commission_id','amount_minor','currency',
                           'minor_unit_scale','provider_state'])<>'{}'::jsonb
         or nullif(v_item->>'provider_commission_id','') is null
         or length(v_item->>'provider_commission_id')>180
         or (v_item->>'amount_minor') !~ '^[0-9]{1,18}$'
         or (v_item->>'minor_unit_scale') !~ '^[0-6]$'
         or (v_item->>'currency') !~ '^[A-Z]{3}$'
         or nullif(v_item->>'provider_state','') is null then
        raise exception 'rewardful_commission_invalid_normalized_fields';
      end if;

      insert into private.affiliate_provider_commissions(
        sale_id,provider_id,provider_commission_id,amount_minor,currency,
        minor_unit_scale,provider_state
      ) values (
        v_sale_id,v_provider,v_item->>'provider_commission_id',
        (v_item->>'amount_minor')::bigint,v_item->>'currency',
        (v_item->>'minor_unit_scale')::smallint,v_item->>'provider_state'
      ) on conflict(provider_id,provider_commission_id) do nothing
      returning id into v_commission_id;

      if v_commission_id is null then
        select * into v_commission from private.affiliate_provider_commissions c
        where c.provider_id=v_provider
          and c.provider_commission_id=v_item->>'provider_commission_id'
        for update;
        if v_commission.sale_id<>v_sale_id
           or v_commission.amount_minor<>(v_item->>'amount_minor')::bigint
           or v_commission.currency<>v_item->>'currency'
           or v_commission.minor_unit_scale<>(v_item->>'minor_unit_scale')::smallint then
          raise exception 'rewardful_commission_financial_basis_conflict';
        end if;
      end if;
    end loop;

  elsif v_kind='sale_adjustment' then
    if (p_normalized_event - array[
      'kind','provider_sale_id','provider_adjustment_id','adjustment_type',
      'amount_minor','currency','minor_unit_scale','effective_at'
    ]) <> '{}'::jsonb then
      raise exception 'rewardful_sale_adjustment_unknown_fields';
    end if;
    if nullif(p_normalized_event->>'provider_sale_id','') is null
       or nullif(p_normalized_event->>'provider_adjustment_id','') is null
       or p_normalized_event->>'adjustment_type' not in ('refund','reversal','correction')
       or (p_normalized_event->>'amount_minor') !~ '^[1-9][0-9]{0,17}$'
       or (p_normalized_event->>'currency') !~ '^[A-Z]{3}$'
       or (p_normalized_event->>'minor_unit_scale') !~ '^[0-6]$' then
      raise exception 'rewardful_sale_adjustment_invalid_fields';
    end if;

    select * into v_sale from private.affiliate_provider_sales s
    where s.provider_id=v_provider and s.provider_sale_id=p_normalized_event->>'provider_sale_id'
    for key share;
    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='sale_mapping_missing',processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,'sale_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_sale_adjustments(
      sale_id,provider_id,provider_adjustment_id,adjustment_type,amount_minor,
      currency,minor_unit_scale,source_event_id,effective_at
    ) values (
      v_sale.id,v_provider,p_normalized_event->>'provider_adjustment_id',
      p_normalized_event->>'adjustment_type',(p_normalized_event->>'amount_minor')::bigint,
      p_normalized_event->>'currency',(p_normalized_event->>'minor_unit_scale')::smallint,
      p_provider_event_id,nullif(p_normalized_event->>'effective_at','')::timestamptz
    ) on conflict(provider_id,provider_adjustment_id) do nothing
    returning id into v_adjustment_id;

    if v_adjustment_id is null then
      select * into v_existing_sale_adjustment
      from private.affiliate_sale_adjustments a
      where a.provider_id=v_provider
        and a.provider_adjustment_id=p_normalized_event->>'provider_adjustment_id'
      for key share;
      if v_existing_sale_adjustment.sale_id<>v_sale.id
         or v_existing_sale_adjustment.adjustment_type<>p_normalized_event->>'adjustment_type'
         or v_existing_sale_adjustment.amount_minor<>(p_normalized_event->>'amount_minor')::bigint
         or v_existing_sale_adjustment.currency<>p_normalized_event->>'currency'
         or v_existing_sale_adjustment.minor_unit_scale<>(p_normalized_event->>'minor_unit_scale')::smallint then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='sale_adjustment_identity_conflict',processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,'sale_adjustment_identity_conflict'::text;
        return;
      end if;
    end if;

  elsif v_kind='commission_adjustment' then
    if (p_normalized_event - array[
      'kind','provider_commission_id','provider_adjustment_id','adjustment_type',
      'amount_minor','currency','minor_unit_scale','provider_state','effective_at'
    ]) <> '{}'::jsonb then
      raise exception 'rewardful_commission_adjustment_unknown_fields';
    end if;
    if nullif(p_normalized_event->>'provider_commission_id','') is null
       or nullif(p_normalized_event->>'provider_adjustment_id','') is null
       or p_normalized_event->>'adjustment_type' not in ('refund','reversal','correction')
       or (p_normalized_event->>'amount_minor') !~ '^[1-9][0-9]{0,17}$'
       or (p_normalized_event->>'currency') !~ '^[A-Z]{3}$'
       or (p_normalized_event->>'minor_unit_scale') !~ '^[0-6]$' then
      raise exception 'rewardful_commission_adjustment_invalid_fields';
    end if;

    select * into v_commission from private.affiliate_provider_commissions c
    where c.provider_id=v_provider
      and c.provider_commission_id=p_normalized_event->>'provider_commission_id'
    for key share;
    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='commission_mapping_missing',processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,'commission_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_commission_adjustments(
      commission_id,provider_id,provider_adjustment_id,adjustment_type,amount_minor,
      currency,minor_unit_scale,provider_state,source_event_id,effective_at
    ) values (
      v_commission.id,v_provider,p_normalized_event->>'provider_adjustment_id',
      p_normalized_event->>'adjustment_type',(p_normalized_event->>'amount_minor')::bigint,
      p_normalized_event->>'currency',(p_normalized_event->>'minor_unit_scale')::smallint,
      p_normalized_event->>'provider_state',p_provider_event_id,
      nullif(p_normalized_event->>'effective_at','')::timestamptz
    ) on conflict(provider_id,provider_adjustment_id) do nothing
    returning id into v_adjustment_id;

    if v_adjustment_id is null then
      select * into v_existing_commission_adjustment
      from private.affiliate_commission_adjustments a
      where a.provider_id=v_provider
        and a.provider_adjustment_id=p_normalized_event->>'provider_adjustment_id'
      for key share;
      if v_existing_commission_adjustment.commission_id<>v_commission.id
         or v_existing_commission_adjustment.adjustment_type<>p_normalized_event->>'adjustment_type'
         or v_existing_commission_adjustment.amount_minor<>(p_normalized_event->>'amount_minor')::bigint
         or v_existing_commission_adjustment.currency<>p_normalized_event->>'currency'
         or v_existing_commission_adjustment.minor_unit_scale<>(p_normalized_event->>'minor_unit_scale')::smallint then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='commission_adjustment_identity_conflict',processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,'commission_adjustment_identity_conflict'::text;
        return;
      end if;
    end if;
  end if;

  update private.affiliate_provider_event_receipts_v2
  set processing_state='processed',outcome_code='applied',processed_at=now()
  where id=v_receipt_id;

  return query select 'processed'::text,v_receipt_id,'applied'::text;
end
$$;

revoke all on function private.ingest_rewardful_event_v1(text,text,text,bytea,jsonb)
  from public,anon,authenticated;
grant execute on function private.ingest_rewardful_event_v1(text,text,text,bytea,jsonb)
  to service_role;

         or nullif(v_item->>'provider_state','') is null then
        raise exception 'rewardful_commission_invalid_normalized_fields';
      end if;

      insert into private.affiliate_provider_commissions(
        sale_id,provider_id,provider_commission_id,amount_minor,currency,
        minor_unit_scale,provider_state
      ) values (
        v_sale_id,v_provider,v_item->>'provider_commission_id',
        (v_item->>'amount_minor')::bigint,v_item->>'currency',
        (v_item->>'minor_unit_scale')::smallint,v_item->>'provider_state'
      ) on conflict(provider_id,provider_commission_id) do nothing
      returning id into v_commission_id;

      if v_commission_id is null then
        select * into v_commission from private.affiliate_provider_commissions c
        where c.provider_id=v_provider
          and c.provider_commission_id=v_item->>'provider_commission_id'
        for update;
        if v_commission.sale_id<>v_sale_id
           or v_commission.amount_minor<>(v_item->>'amount_minor')::bigint
           or v_commission.currency<>v_item->>'currency'
           or v_commission.minor_unit_scale<>(v_item->>'minor_unit_scale')::smallint then
          raise exception 'rewardful_commission_financial_basis_conflict';
        end if;
      end if;
    end loop;

  elsif v_kind='sale_adjustment' then
    if (p_normalized_event - array[
      'kind','provider_sale_id','provider_adjustment_id','adjustment_type',
      'amount_minor','currency','minor_unit_scale','effective_at'
    ]) <> '{}'::jsonb then
      raise exception 'rewardful_sale_adjustment_unknown_fields';
    end if;
    if nullif(p_normalized_event->>'provider_sale_id','') is null
       or nullif(p_normalized_event->>'provider_adjustment_id','') is null
       or p_normalized_event->>'adjustment_type' not in ('refund','reversal','correction')
       or (p_normalized_event->>'amount_minor') !~ '^[1-9][0-9]{0,17}$'
       or (p_normalized_event->>'currency') !~ '^[A-Z]{3}$'
       or (p_normalized_event->>'minor_unit_scale') !~ '^[0-6]$' then
      raise exception 'rewardful_sale_adjustment_invalid_fields';
    end if;

    select * into v_sale from private.affiliate_provider_sales s
    where s.provider_id=v_provider and s.provider_sale_id=p_normalized_event->>'provider_sale_id'
    for key share;
    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='sale_mapping_missing',processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,'sale_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_sale_adjustments(
      sale_id,provider_id,provider_adjustment_id,adjustment_type,amount_minor,
      currency,minor_unit_scale,source_event_id,effective_at
    ) values (
      v_sale.id,v_provider,p_normalized_event->>'provider_adjustment_id',
      p_normalized_event->>'adjustment_type',(p_normalized_event->>'amount_minor')::bigint,
      p_normalized_event->>'currency',(p_normalized_event->>'minor_unit_scale')::smallint,
      p_provider_event_id,nullif(p_normalized_event->>'effective_at','')::timestamptz
    ) on conflict(provider_id,provider_adjustment_id) do nothing
    returning id into v_adjustment_id;

    if v_adjustment_id is null then
      select * into v_existing_sale_adjustment
      from private.affiliate_sale_adjustments a
      where a.provider_id=v_provider
        and a.provider_adjustment_id=p_normalized_event->>'provider_adjustment_id'
      for key share;
      if v_existing_sale_adjustment.sale_id<>v_sale.id
         or v_existing_sale_adjustment.adjustment_type<>p_normalized_event->>'adjustment_type'
         or v_existing_sale_adjustment.amount_minor<>(p_normalized_event->>'amount_minor')::bigint
         or v_existing_sale_adjustment.currency<>p_normalized_event->>'currency'
         or v_existing_sale_adjustment.minor_unit_scale<>(p_normalized_event->>'minor_unit_scale')::smallint then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='sale_adjustment_identity_conflict',processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,'sale_adjustment_identity_conflict'::text;
        return;
      end if;
    end if;

  elsif v_kind='commission_adjustment' then
    if (p_normalized_event - array[
      'kind','provider_commission_id','provider_adjustment_id','adjustment_type',
      'amount_minor','currency','minor_unit_scale','provider_state','effective_at'
    ]) <> '{}'::jsonb then
      raise exception 'rewardful_commission_adjustment_unknown_fields';
    end if;
    if nullif(p_normalized_event->>'provider_commission_id','') is null
       or nullif(p_normalized_event->>'provider_adjustment_id','') is null
       or p_normalized_event->>'adjustment_type' not in ('refund','reversal','correction')
       or (p_normalized_event->>'amount_minor') !~ '^[1-9][0-9]{0,17}$'
       or (p_normalized_event->>'currency') !~ '^[A-Z]{3}$'
       or (p_normalized_event->>'minor_unit_scale') !~ '^[0-6]$' then
      raise exception 'rewardful_commission_adjustment_invalid_fields';
    end if;

    select * into v_commission from private.affiliate_provider_commissions c
    where c.provider_id=v_provider
      and c.provider_commission_id=p_normalized_event->>'provider_commission_id'
    for key share;
    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='commission_mapping_missing',processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,'commission_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_commission_adjustments(
      commission_id,provider_id,provider_adjustment_id,adjustment_type,amount_minor,
      currency,minor_unit_scale,provider_state,source_event_id,effective_at
    ) values (
      v_commission.id,v_provider,p_normalized_event->>'provider_adjustment_id',
      p_normalized_event->>'adjustment_type',(p_normalized_event->>'amount_minor')::bigint,
      p_normalized_event->>'currency',(p_normalized_event->>'minor_unit_scale')::smallint,
      p_normalized_event->>'provider_state',p_provider_event_id,
      nullif(p_normalized_event->>'effective_at','')::timestamptz
    ) on conflict(provider_id,provider_adjustment_id) do nothing
    returning id into v_adjustment_id;

    if v_adjustment_id is null then
      select * into v_existing_commission_adjustment
      from private.affiliate_commission_adjustments a
      where a.provider_id=v_provider
        and a.provider_adjustment_id=p_normalized_event->>'provider_adjustment_id'
      for key share;
      if v_existing_commission_adjustment.commission_id<>v_commission.id
         or v_existing_commission_adjustment.adjustment_type<>p_normalized_event->>'adjustment_type'
         or v_existing_commission_adjustment.amount_minor<>(p_normalized_event->>'amount_minor')::bigint
         or v_existing_commission_adjustment.currency<>p_normalized_event->>'currency'
         or v_existing_commission_adjustment.minor_unit_scale<>(p_normalized_event->>'minor_unit_scale')::smallint then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='commission_adjustment_identity_conflict',processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,'commission_adjustment_identity_conflict'::text;
        return;
      end if;
    end if;
  end if;

  update private.affiliate_provider_event_receipts_v2
  set processing_state='processed',outcome_code='applied',processed_at=now()
  where id=v_receipt_id;

  return query select 'processed'::text,v_receipt_id,'applied'::text;
end
$$;

revoke all on function private.ingest_rewardful_event_v1(text,text,text,bytea,jsonb)
  from public,anon,authenticated;
grant execute on function private.ingest_rewardful_event_v1(text,text,text,bytea,jsonb)
  to service_role;

       or p_normalized_event->>'minor_unit_scale' is null
       or (p_normalized_event->>'minor_unit_scale') !~ '^[0-6]
      raise exception 'rewardful_sale_invalid_financial_fields';
    end if;

    v_amount := (p_normalized_event->>'amount_minor')::bigint;
    v_currency := p_normalized_event->>'currency';
    v_scale := (p_normalized_event->>'minor_unit_scale')::smallint;

    select * into v_attribution
    from private.affiliate_provider_referral_attributions a
    where a.provider_id=v_provider
      and a.provider_referral_id=p_normalized_event->>'provider_referral_id'
      and a.verification_state='verified'
    for key share;

    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='verified_referral_mapping_missing',
          processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,
        'verified_referral_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_provider_sales(
      provider_id,provider_sale_id,referral_attribution_id,click_id,
      workspace_id,direction_id,amount_minor,currency,minor_unit_scale,
      provider_state,occurred_at,provider_updated_at
    ) values (
      v_provider,p_normalized_event->>'provider_sale_id',v_attribution.id,
      v_attribution.click_id,v_attribution.workspace_id,v_attribution.direction_id,
      v_amount,v_currency,v_scale,p_normalized_event->>'provider_state',
      nullif(p_normalized_event->>'occurred_at','')::timestamptz,
      nullif(p_normalized_event->>'provider_updated_at','')::timestamptz
    )
    on conflict(provider_id,provider_sale_id) do nothing
    returning id into v_sale_id;

    if v_sale_id is null then
      select * into v_sale from private.affiliate_provider_sales s
      where s.provider_id=v_provider
        and s.provider_sale_id=p_normalized_event->>'provider_sale_id'
      for update;
      if v_sale.amount_minor<>v_amount or v_sale.currency<>v_currency
         or v_sale.minor_unit_scale<>v_scale
         or v_sale.referral_attribution_id<>v_attribution.id then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='sale_financial_basis_or_attribution_conflict',
            processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,
          'sale_financial_basis_or_attribution_conflict'::text;
        return;
      end if;
      v_sale_id:=v_sale.id;
    end if;

    for v_item in select value from jsonb_array_elements(
      coalesce(p_normalized_event->'commissions','[]'::jsonb)
    )
    loop
      v_count:=v_count+1;
      if jsonb_typeof(v_item)<>'object'
         or (v_item - array['provider_commission_id','amount_minor','currency',
                           'minor_unit_scale','provider_state'])<>'{}'::jsonb
         or nullif(v_item->>'provider_commission_id','') is null
         or length(v_item->>'provider_commission_id')>180
         or (v_item->>'amount_minor') !~ '^[0-9]{1,18}$'
         or (v_item->>'minor_unit_scale') !~ '^[0-6]$'
         or (v_item->>'currency') !~ '^[A-Z]{3}$'
         or nullif(v_item->>'provider_state','') is null then
        raise exception 'rewardful_commission_invalid_normalized_fields';
      end if;

      insert into private.affiliate_provider_commissions(
        sale_id,provider_id,provider_commission_id,amount_minor,currency,
        minor_unit_scale,provider_state
      ) values (
        v_sale_id,v_provider,v_item->>'provider_commission_id',
        (v_item->>'amount_minor')::bigint,v_item->>'currency',
        (v_item->>'minor_unit_scale')::smallint,v_item->>'provider_state'
      ) on conflict(provider_id,provider_commission_id) do nothing
      returning id into v_commission_id;

      if v_commission_id is null then
        select * into v_commission from private.affiliate_provider_commissions c
        where c.provider_id=v_provider
          and c.provider_commission_id=v_item->>'provider_commission_id'
        for update;
        if v_commission.sale_id<>v_sale_id
           or v_commission.amount_minor<>(v_item->>'amount_minor')::bigint
           or v_commission.currency<>v_item->>'currency'
           or v_commission.minor_unit_scale<>(v_item->>'minor_unit_scale')::smallint then
          raise exception 'rewardful_commission_financial_basis_conflict';
        end if;
      end if;
    end loop;

  elsif v_kind='sale_adjustment' then
    if (p_normalized_event - array[
      'kind','provider_sale_id','provider_adjustment_id','adjustment_type',
      'amount_minor','currency','minor_unit_scale','effective_at'
    ]) <> '{}'::jsonb then
      raise exception 'rewardful_sale_adjustment_unknown_fields';
    end if;
    if nullif(p_normalized_event->>'provider_sale_id','') is null
       or nullif(p_normalized_event->>'provider_adjustment_id','') is null
       or p_normalized_event->>'adjustment_type' not in ('refund','reversal','correction')
       or (p_normalized_event->>'amount_minor') !~ '^[1-9][0-9]{0,17}$'
       or (p_normalized_event->>'currency') !~ '^[A-Z]{3}$'
       or (p_normalized_event->>'minor_unit_scale') !~ '^[0-6]$' then
      raise exception 'rewardful_sale_adjustment_invalid_fields';
    end if;

    select * into v_sale from private.affiliate_provider_sales s
    where s.provider_id=v_provider and s.provider_sale_id=p_normalized_event->>'provider_sale_id'
    for key share;
    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='sale_mapping_missing',processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,'sale_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_sale_adjustments(
      sale_id,provider_id,provider_adjustment_id,adjustment_type,amount_minor,
      currency,minor_unit_scale,source_event_id,effective_at
    ) values (
      v_sale.id,v_provider,p_normalized_event->>'provider_adjustment_id',
      p_normalized_event->>'adjustment_type',(p_normalized_event->>'amount_minor')::bigint,
      p_normalized_event->>'currency',(p_normalized_event->>'minor_unit_scale')::smallint,
      p_provider_event_id,nullif(p_normalized_event->>'effective_at','')::timestamptz
    ) on conflict(provider_id,provider_adjustment_id) do nothing
    returning id into v_adjustment_id;

    if v_adjustment_id is null then
      select * into v_existing_sale_adjustment
      from private.affiliate_sale_adjustments a
      where a.provider_id=v_provider
        and a.provider_adjustment_id=p_normalized_event->>'provider_adjustment_id'
      for key share;
      if v_existing_sale_adjustment.sale_id<>v_sale.id
         or v_existing_sale_adjustment.adjustment_type<>p_normalized_event->>'adjustment_type'
         or v_existing_sale_adjustment.amount_minor<>(p_normalized_event->>'amount_minor')::bigint
         or v_existing_sale_adjustment.currency<>p_normalized_event->>'currency'
         or v_existing_sale_adjustment.minor_unit_scale<>(p_normalized_event->>'minor_unit_scale')::smallint then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='sale_adjustment_identity_conflict',processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,'sale_adjustment_identity_conflict'::text;
        return;
      end if;
    end if;

  elsif v_kind='commission_adjustment' then
    if (p_normalized_event - array[
      'kind','provider_commission_id','provider_adjustment_id','adjustment_type',
      'amount_minor','currency','minor_unit_scale','provider_state','effective_at'
    ]) <> '{}'::jsonb then
      raise exception 'rewardful_commission_adjustment_unknown_fields';
    end if;
    if nullif(p_normalized_event->>'provider_commission_id','') is null
       or nullif(p_normalized_event->>'provider_adjustment_id','') is null
       or p_normalized_event->>'adjustment_type' not in ('refund','reversal','correction')
       or (p_normalized_event->>'amount_minor') !~ '^[1-9][0-9]{0,17}$'
       or (p_normalized_event->>'currency') !~ '^[A-Z]{3}$'
       or (p_normalized_event->>'minor_unit_scale') !~ '^[0-6]$' then
      raise exception 'rewardful_commission_adjustment_invalid_fields';
    end if;

    select * into v_commission from private.affiliate_provider_commissions c
    where c.provider_id=v_provider
      and c.provider_commission_id=p_normalized_event->>'provider_commission_id'
    for key share;
    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='commission_mapping_missing',processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,'commission_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_commission_adjustments(
      commission_id,provider_id,provider_adjustment_id,adjustment_type,amount_minor,
      currency,minor_unit_scale,provider_state,source_event_id,effective_at
    ) values (
      v_commission.id,v_provider,p_normalized_event->>'provider_adjustment_id',
      p_normalized_event->>'adjustment_type',(p_normalized_event->>'amount_minor')::bigint,
      p_normalized_event->>'currency',(p_normalized_event->>'minor_unit_scale')::smallint,
      p_normalized_event->>'provider_state',p_provider_event_id,
      nullif(p_normalized_event->>'effective_at','')::timestamptz
    ) on conflict(provider_id,provider_adjustment_id) do nothing
    returning id into v_adjustment_id;

    if v_adjustment_id is null then
      select * into v_existing_commission_adjustment
      from private.affiliate_commission_adjustments a
      where a.provider_id=v_provider
        and a.provider_adjustment_id=p_normalized_event->>'provider_adjustment_id'
      for key share;
      if v_existing_commission_adjustment.commission_id<>v_commission.id
         or v_existing_commission_adjustment.adjustment_type<>p_normalized_event->>'adjustment_type'
         or v_existing_commission_adjustment.amount_minor<>(p_normalized_event->>'amount_minor')::bigint
         or v_existing_commission_adjustment.currency<>p_normalized_event->>'currency'
         or v_existing_commission_adjustment.minor_unit_scale<>(p_normalized_event->>'minor_unit_scale')::smallint then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='commission_adjustment_identity_conflict',processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,'commission_adjustment_identity_conflict'::text;
        return;
      end if;
    end if;
  end if;

  update private.affiliate_provider_event_receipts_v2
  set processing_state='processed',outcome_code='applied',processed_at=now()
  where id=v_receipt_id;

  return query select 'processed'::text,v_receipt_id,'applied'::text;
end
$$;

revoke all on function private.ingest_rewardful_event_v1(text,text,text,bytea,jsonb)
  from public,anon,authenticated;
grant execute on function private.ingest_rewardful_event_v1(text,text,text,bytea,jsonb)
  to service_role;

       or p_normalized_event->>'currency' is null
       or (p_normalized_event->>'currency') !~ '^[A-Z]{3}
      raise exception 'rewardful_sale_invalid_financial_fields';
    end if;

    v_amount := (p_normalized_event->>'amount_minor')::bigint;
    v_currency := p_normalized_event->>'currency';
    v_scale := (p_normalized_event->>'minor_unit_scale')::smallint;

    select * into v_attribution
    from private.affiliate_provider_referral_attributions a
    where a.provider_id=v_provider
      and a.provider_referral_id=p_normalized_event->>'provider_referral_id'
      and a.verification_state='verified'
    for key share;

    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='verified_referral_mapping_missing',
          processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,
        'verified_referral_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_provider_sales(
      provider_id,provider_sale_id,referral_attribution_id,click_id,
      workspace_id,direction_id,amount_minor,currency,minor_unit_scale,
      provider_state,occurred_at,provider_updated_at
    ) values (
      v_provider,p_normalized_event->>'provider_sale_id',v_attribution.id,
      v_attribution.click_id,v_attribution.workspace_id,v_attribution.direction_id,
      v_amount,v_currency,v_scale,p_normalized_event->>'provider_state',
      nullif(p_normalized_event->>'occurred_at','')::timestamptz,
      nullif(p_normalized_event->>'provider_updated_at','')::timestamptz
    )
    on conflict(provider_id,provider_sale_id) do nothing
    returning id into v_sale_id;

    if v_sale_id is null then
      select * into v_sale from private.affiliate_provider_sales s
      where s.provider_id=v_provider
        and s.provider_sale_id=p_normalized_event->>'provider_sale_id'
      for update;
      if v_sale.amount_minor<>v_amount or v_sale.currency<>v_currency
         or v_sale.minor_unit_scale<>v_scale
         or v_sale.referral_attribution_id<>v_attribution.id then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='sale_financial_basis_or_attribution_conflict',
            processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,
          'sale_financial_basis_or_attribution_conflict'::text;
        return;
      end if;
      v_sale_id:=v_sale.id;
    end if;

    for v_item in select value from jsonb_array_elements(
      coalesce(p_normalized_event->'commissions','[]'::jsonb)
    )
    loop
      v_count:=v_count+1;
      if jsonb_typeof(v_item)<>'object'
         or (v_item - array['provider_commission_id','amount_minor','currency',
                           'minor_unit_scale','provider_state'])<>'{}'::jsonb
         or nullif(v_item->>'provider_commission_id','') is null
         or length(v_item->>'provider_commission_id')>180
         or (v_item->>'amount_minor') !~ '^[0-9]{1,18}$'
         or (v_item->>'minor_unit_scale') !~ '^[0-6]$'
         or (v_item->>'currency') !~ '^[A-Z]{3}$'
         or nullif(v_item->>'provider_state','') is null then
        raise exception 'rewardful_commission_invalid_normalized_fields';
      end if;

      insert into private.affiliate_provider_commissions(
        sale_id,provider_id,provider_commission_id,amount_minor,currency,
        minor_unit_scale,provider_state
      ) values (
        v_sale_id,v_provider,v_item->>'provider_commission_id',
        (v_item->>'amount_minor')::bigint,v_item->>'currency',
        (v_item->>'minor_unit_scale')::smallint,v_item->>'provider_state'
      ) on conflict(provider_id,provider_commission_id) do nothing
      returning id into v_commission_id;

      if v_commission_id is null then
        select * into v_commission from private.affiliate_provider_commissions c
        where c.provider_id=v_provider
          and c.provider_commission_id=v_item->>'provider_commission_id'
        for update;
        if v_commission.sale_id<>v_sale_id
           or v_commission.amount_minor<>(v_item->>'amount_minor')::bigint
           or v_commission.currency<>v_item->>'currency'
           or v_commission.minor_unit_scale<>(v_item->>'minor_unit_scale')::smallint then
          raise exception 'rewardful_commission_financial_basis_conflict';
        end if;
      end if;
    end loop;

  elsif v_kind='sale_adjustment' then
    if (p_normalized_event - array[
      'kind','provider_sale_id','provider_adjustment_id','adjustment_type',
      'amount_minor','currency','minor_unit_scale','effective_at'
    ]) <> '{}'::jsonb then
      raise exception 'rewardful_sale_adjustment_unknown_fields';
    end if;
    if nullif(p_normalized_event->>'provider_sale_id','') is null
       or nullif(p_normalized_event->>'provider_adjustment_id','') is null
       or p_normalized_event->>'adjustment_type' not in ('refund','reversal','correction')
       or (p_normalized_event->>'amount_minor') !~ '^[1-9][0-9]{0,17}$'
       or (p_normalized_event->>'currency') !~ '^[A-Z]{3}$'
       or (p_normalized_event->>'minor_unit_scale') !~ '^[0-6]$' then
      raise exception 'rewardful_sale_adjustment_invalid_fields';
    end if;

    select * into v_sale from private.affiliate_provider_sales s
    where s.provider_id=v_provider and s.provider_sale_id=p_normalized_event->>'provider_sale_id'
    for key share;
    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='sale_mapping_missing',processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,'sale_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_sale_adjustments(
      sale_id,provider_id,provider_adjustment_id,adjustment_type,amount_minor,
      currency,minor_unit_scale,source_event_id,effective_at
    ) values (
      v_sale.id,v_provider,p_normalized_event->>'provider_adjustment_id',
      p_normalized_event->>'adjustment_type',(p_normalized_event->>'amount_minor')::bigint,
      p_normalized_event->>'currency',(p_normalized_event->>'minor_unit_scale')::smallint,
      p_provider_event_id,nullif(p_normalized_event->>'effective_at','')::timestamptz
    ) on conflict(provider_id,provider_adjustment_id) do nothing
    returning id into v_adjustment_id;

    if v_adjustment_id is null then
      select * into v_existing_sale_adjustment
      from private.affiliate_sale_adjustments a
      where a.provider_id=v_provider
        and a.provider_adjustment_id=p_normalized_event->>'provider_adjustment_id'
      for key share;
      if v_existing_sale_adjustment.sale_id<>v_sale.id
         or v_existing_sale_adjustment.adjustment_type<>p_normalized_event->>'adjustment_type'
         or v_existing_sale_adjustment.amount_minor<>(p_normalized_event->>'amount_minor')::bigint
         or v_existing_sale_adjustment.currency<>p_normalized_event->>'currency'
         or v_existing_sale_adjustment.minor_unit_scale<>(p_normalized_event->>'minor_unit_scale')::smallint then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='sale_adjustment_identity_conflict',processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,'sale_adjustment_identity_conflict'::text;
        return;
      end if;
    end if;

  elsif v_kind='commission_adjustment' then
    if (p_normalized_event - array[
      'kind','provider_commission_id','provider_adjustment_id','adjustment_type',
      'amount_minor','currency','minor_unit_scale','provider_state','effective_at'
    ]) <> '{}'::jsonb then
      raise exception 'rewardful_commission_adjustment_unknown_fields';
    end if;
    if nullif(p_normalized_event->>'provider_commission_id','') is null
       or nullif(p_normalized_event->>'provider_adjustment_id','') is null
       or p_normalized_event->>'adjustment_type' not in ('refund','reversal','correction')
       or (p_normalized_event->>'amount_minor') !~ '^[1-9][0-9]{0,17}$'
       or (p_normalized_event->>'currency') !~ '^[A-Z]{3}$'
       or (p_normalized_event->>'minor_unit_scale') !~ '^[0-6]$' then
      raise exception 'rewardful_commission_adjustment_invalid_fields';
    end if;

    select * into v_commission from private.affiliate_provider_commissions c
    where c.provider_id=v_provider
      and c.provider_commission_id=p_normalized_event->>'provider_commission_id'
    for key share;
    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='commission_mapping_missing',processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,'commission_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_commission_adjustments(
      commission_id,provider_id,provider_adjustment_id,adjustment_type,amount_minor,
      currency,minor_unit_scale,provider_state,source_event_id,effective_at
    ) values (
      v_commission.id,v_provider,p_normalized_event->>'provider_adjustment_id',
      p_normalized_event->>'adjustment_type',(p_normalized_event->>'amount_minor')::bigint,
      p_normalized_event->>'currency',(p_normalized_event->>'minor_unit_scale')::smallint,
      p_normalized_event->>'provider_state',p_provider_event_id,
      nullif(p_normalized_event->>'effective_at','')::timestamptz
    ) on conflict(provider_id,provider_adjustment_id) do nothing
    returning id into v_adjustment_id;

    if v_adjustment_id is null then
      select * into v_existing_commission_adjustment
      from private.affiliate_commission_adjustments a
      where a.provider_id=v_provider
        and a.provider_adjustment_id=p_normalized_event->>'provider_adjustment_id'
      for key share;
      if v_existing_commission_adjustment.commission_id<>v_commission.id
         or v_existing_commission_adjustment.adjustment_type<>p_normalized_event->>'adjustment_type'
         or v_existing_commission_adjustment.amount_minor<>(p_normalized_event->>'amount_minor')::bigint
         or v_existing_commission_adjustment.currency<>p_normalized_event->>'currency'
         or v_existing_commission_adjustment.minor_unit_scale<>(p_normalized_event->>'minor_unit_scale')::smallint then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='commission_adjustment_identity_conflict',processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,'commission_adjustment_identity_conflict'::text;
        return;
      end if;
    end if;
  end if;

  update private.affiliate_provider_event_receipts_v2
  set processing_state='processed',outcome_code='applied',processed_at=now()
  where id=v_receipt_id;

  return query select 'processed'::text,v_receipt_id,'applied'::text;
end
$$;

revoke all on function private.ingest_rewardful_event_v1(text,text,text,bytea,jsonb)
  from public,anon,authenticated;
grant execute on function private.ingest_rewardful_event_v1(text,text,text,bytea,jsonb)
  to service_role;

       or nullif(p_normalized_event->>'provider_state','') is null then
      raise exception 'rewardful_sale_invalid_financial_fields';
    end if;

    v_amount := (p_normalized_event->>'amount_minor')::bigint;
    v_currency := p_normalized_event->>'currency';
    v_scale := (p_normalized_event->>'minor_unit_scale')::smallint;

    select * into v_attribution
    from private.affiliate_provider_referral_attributions a
    where a.provider_id=v_provider
      and a.provider_referral_id=p_normalized_event->>'provider_referral_id'
      and a.verification_state='verified'
    for key share;

    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='verified_referral_mapping_missing',
          processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,
        'verified_referral_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_provider_sales(
      provider_id,provider_sale_id,referral_attribution_id,click_id,
      workspace_id,direction_id,amount_minor,currency,minor_unit_scale,
      provider_state,occurred_at,provider_updated_at
    ) values (
      v_provider,p_normalized_event->>'provider_sale_id',v_attribution.id,
      v_attribution.click_id,v_attribution.workspace_id,v_attribution.direction_id,
      v_amount,v_currency,v_scale,p_normalized_event->>'provider_state',
      nullif(p_normalized_event->>'occurred_at','')::timestamptz,
      nullif(p_normalized_event->>'provider_updated_at','')::timestamptz
    )
    on conflict(provider_id,provider_sale_id) do nothing
    returning id into v_sale_id;

    if v_sale_id is null then
      select * into v_sale from private.affiliate_provider_sales s
      where s.provider_id=v_provider
        and s.provider_sale_id=p_normalized_event->>'provider_sale_id'
      for update;
      if v_sale.amount_minor<>v_amount or v_sale.currency<>v_currency
         or v_sale.minor_unit_scale<>v_scale
         or v_sale.referral_attribution_id<>v_attribution.id then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='sale_financial_basis_or_attribution_conflict',
            processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,
          'sale_financial_basis_or_attribution_conflict'::text;
        return;
      end if;
      v_sale_id:=v_sale.id;
    end if;

    for v_item in select value from jsonb_array_elements(
      coalesce(p_normalized_event->'commissions','[]'::jsonb)
    )
    loop
      v_count:=v_count+1;
      if jsonb_typeof(v_item)<>'object'
         or (v_item - array['provider_commission_id','amount_minor','currency',
                           'minor_unit_scale','provider_state'])<>'{}'::jsonb
         or nullif(v_item->>'provider_commission_id','') is null
         or length(v_item->>'provider_commission_id')>180
         or (v_item->>'amount_minor') !~ '^[0-9]{1,18}$'
         or (v_item->>'minor_unit_scale') !~ '^[0-6]$'
         or (v_item->>'currency') !~ '^[A-Z]{3}$'
         or nullif(v_item->>'provider_state','') is null then
        raise exception 'rewardful_commission_invalid_normalized_fields';
      end if;

      insert into private.affiliate_provider_commissions(
        sale_id,provider_id,provider_commission_id,amount_minor,currency,
        minor_unit_scale,provider_state
      ) values (
        v_sale_id,v_provider,v_item->>'provider_commission_id',
        (v_item->>'amount_minor')::bigint,v_item->>'currency',
        (v_item->>'minor_unit_scale')::smallint,v_item->>'provider_state'
      ) on conflict(provider_id,provider_commission_id) do nothing
      returning id into v_commission_id;

      if v_commission_id is null then
        select * into v_commission from private.affiliate_provider_commissions c
        where c.provider_id=v_provider
          and c.provider_commission_id=v_item->>'provider_commission_id'
        for update;
        if v_commission.sale_id<>v_sale_id
           or v_commission.amount_minor<>(v_item->>'amount_minor')::bigint
           or v_commission.currency<>v_item->>'currency'
           or v_commission.minor_unit_scale<>(v_item->>'minor_unit_scale')::smallint then
          raise exception 'rewardful_commission_financial_basis_conflict';
        end if;
      end if;
    end loop;

  elsif v_kind='sale_adjustment' then
    if (p_normalized_event - array[
      'kind','provider_sale_id','provider_adjustment_id','adjustment_type',
      'amount_minor','currency','minor_unit_scale','effective_at'
    ]) <> '{}'::jsonb then
      raise exception 'rewardful_sale_adjustment_unknown_fields';
    end if;
    if nullif(p_normalized_event->>'provider_sale_id','') is null
       or nullif(p_normalized_event->>'provider_adjustment_id','') is null
       or p_normalized_event->>'adjustment_type' not in ('refund','reversal','correction')
       or (p_normalized_event->>'amount_minor') !~ '^[1-9][0-9]{0,17}$'
       or (p_normalized_event->>'currency') !~ '^[A-Z]{3}$'
       or (p_normalized_event->>'minor_unit_scale') !~ '^[0-6]$' then
      raise exception 'rewardful_sale_adjustment_invalid_fields';
    end if;

    select * into v_sale from private.affiliate_provider_sales s
    where s.provider_id=v_provider and s.provider_sale_id=p_normalized_event->>'provider_sale_id'
    for key share;
    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='sale_mapping_missing',processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,'sale_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_sale_adjustments(
      sale_id,provider_id,provider_adjustment_id,adjustment_type,amount_minor,
      currency,minor_unit_scale,source_event_id,effective_at
    ) values (
      v_sale.id,v_provider,p_normalized_event->>'provider_adjustment_id',
      p_normalized_event->>'adjustment_type',(p_normalized_event->>'amount_minor')::bigint,
      p_normalized_event->>'currency',(p_normalized_event->>'minor_unit_scale')::smallint,
      p_provider_event_id,nullif(p_normalized_event->>'effective_at','')::timestamptz
    ) on conflict(provider_id,provider_adjustment_id) do nothing
    returning id into v_adjustment_id;

    if v_adjustment_id is null then
      select * into v_existing_sale_adjustment
      from private.affiliate_sale_adjustments a
      where a.provider_id=v_provider
        and a.provider_adjustment_id=p_normalized_event->>'provider_adjustment_id'
      for key share;
      if v_existing_sale_adjustment.sale_id<>v_sale.id
         or v_existing_sale_adjustment.adjustment_type<>p_normalized_event->>'adjustment_type'
         or v_existing_sale_adjustment.amount_minor<>(p_normalized_event->>'amount_minor')::bigint
         or v_existing_sale_adjustment.currency<>p_normalized_event->>'currency'
         or v_existing_sale_adjustment.minor_unit_scale<>(p_normalized_event->>'minor_unit_scale')::smallint then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='sale_adjustment_identity_conflict',processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,'sale_adjustment_identity_conflict'::text;
        return;
      end if;
    end if;

  elsif v_kind='commission_adjustment' then
    if (p_normalized_event - array[
      'kind','provider_commission_id','provider_adjustment_id','adjustment_type',
      'amount_minor','currency','minor_unit_scale','provider_state','effective_at'
    ]) <> '{}'::jsonb then
      raise exception 'rewardful_commission_adjustment_unknown_fields';
    end if;
    if nullif(p_normalized_event->>'provider_commission_id','') is null
       or nullif(p_normalized_event->>'provider_adjustment_id','') is null
       or p_normalized_event->>'adjustment_type' not in ('refund','reversal','correction')
       or (p_normalized_event->>'amount_minor') !~ '^[1-9][0-9]{0,17}$'
       or (p_normalized_event->>'currency') !~ '^[A-Z]{3}$'
       or (p_normalized_event->>'minor_unit_scale') !~ '^[0-6]$' then
      raise exception 'rewardful_commission_adjustment_invalid_fields';
    end if;

    select * into v_commission from private.affiliate_provider_commissions c
    where c.provider_id=v_provider
      and c.provider_commission_id=p_normalized_event->>'provider_commission_id'
    for key share;
    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='commission_mapping_missing',processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,'commission_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_commission_adjustments(
      commission_id,provider_id,provider_adjustment_id,adjustment_type,amount_minor,
      currency,minor_unit_scale,provider_state,source_event_id,effective_at
    ) values (
      v_commission.id,v_provider,p_normalized_event->>'provider_adjustment_id',
      p_normalized_event->>'adjustment_type',(p_normalized_event->>'amount_minor')::bigint,
      p_normalized_event->>'currency',(p_normalized_event->>'minor_unit_scale')::smallint,
      p_normalized_event->>'provider_state',p_provider_event_id,
      nullif(p_normalized_event->>'effective_at','')::timestamptz
    ) on conflict(provider_id,provider_adjustment_id) do nothing
    returning id into v_adjustment_id;

    if v_adjustment_id is null then
      select * into v_existing_commission_adjustment
      from private.affiliate_commission_adjustments a
      where a.provider_id=v_provider
        and a.provider_adjustment_id=p_normalized_event->>'provider_adjustment_id'
      for key share;
      if v_existing_commission_adjustment.commission_id<>v_commission.id
         or v_existing_commission_adjustment.adjustment_type<>p_normalized_event->>'adjustment_type'
         or v_existing_commission_adjustment.amount_minor<>(p_normalized_event->>'amount_minor')::bigint
         or v_existing_commission_adjustment.currency<>p_normalized_event->>'currency'
         or v_existing_commission_adjustment.minor_unit_scale<>(p_normalized_event->>'minor_unit_scale')::smallint then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='commission_adjustment_identity_conflict',processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,'commission_adjustment_identity_conflict'::text;
        return;
      end if;
    end if;
  end if;

  update private.affiliate_provider_event_receipts_v2
  set processing_state='processed',outcome_code='applied',processed_at=now()
  where id=v_receipt_id;

  return query select 'processed'::text,v_receipt_id,'applied'::text;
end
$$;

revoke all on function private.ingest_rewardful_event_v1(text,text,text,bytea,jsonb)
  from public,anon,authenticated;
grant execute on function private.ingest_rewardful_event_v1(text,text,text,bytea,jsonb)
  to service_role;

       or p_normalized_event->>'minor_unit_scale' is null
       or (p_normalized_event->>'minor_unit_scale') !~ '^[0-6]
      raise exception 'rewardful_sale_adjustment_invalid_fields';
    end if;

    select * into v_sale from private.affiliate_provider_sales s
    where s.provider_id=v_provider and s.provider_sale_id=p_normalized_event->>'provider_sale_id'
    for key share;
    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='sale_mapping_missing',processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,'sale_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_sale_adjustments(
      sale_id,provider_id,provider_adjustment_id,adjustment_type,amount_minor,
      currency,minor_unit_scale,source_event_id,effective_at
    ) values (
      v_sale.id,v_provider,p_normalized_event->>'provider_adjustment_id',
      p_normalized_event->>'adjustment_type',(p_normalized_event->>'amount_minor')::bigint,
      p_normalized_event->>'currency',(p_normalized_event->>'minor_unit_scale')::smallint,
      p_provider_event_id,nullif(p_normalized_event->>'effective_at','')::timestamptz
    ) on conflict(provider_id,provider_adjustment_id) do nothing
    returning id into v_adjustment_id;

    if v_adjustment_id is null then
      select * into v_existing_sale_adjustment
      from private.affiliate_sale_adjustments a
      where a.provider_id=v_provider
        and a.provider_adjustment_id=p_normalized_event->>'provider_adjustment_id'
      for key share;
      if v_existing_sale_adjustment.sale_id<>v_sale.id
         or v_existing_sale_adjustment.adjustment_type<>p_normalized_event->>'adjustment_type'
         or v_existing_sale_adjustment.amount_minor<>(p_normalized_event->>'amount_minor')::bigint
         or v_existing_sale_adjustment.currency<>p_normalized_event->>'currency'
         or v_existing_sale_adjustment.minor_unit_scale<>(p_normalized_event->>'minor_unit_scale')::smallint then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='sale_adjustment_identity_conflict',processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,'sale_adjustment_identity_conflict'::text;
        return;
      end if;
    end if;

  elsif v_kind='commission_adjustment' then
    if (p_normalized_event - array[
      'kind','provider_commission_id','provider_adjustment_id','adjustment_type',
      'amount_minor','currency','minor_unit_scale','provider_state','effective_at'
    ]) <> '{}'::jsonb then
      raise exception 'rewardful_commission_adjustment_unknown_fields';
    end if;
    if nullif(p_normalized_event->>'provider_commission_id','') is null
       or nullif(p_normalized_event->>'provider_adjustment_id','') is null
       or p_normalized_event->>'adjustment_type' not in ('refund','reversal','correction')
       or (p_normalized_event->>'amount_minor') !~ '^[1-9][0-9]{0,17}$'
       or (p_normalized_event->>'currency') !~ '^[A-Z]{3}$'
       or (p_normalized_event->>'minor_unit_scale') !~ '^[0-6]$' then
      raise exception 'rewardful_commission_adjustment_invalid_fields';
    end if;

    select * into v_commission from private.affiliate_provider_commissions c
    where c.provider_id=v_provider
      and c.provider_commission_id=p_normalized_event->>'provider_commission_id'
    for key share;
    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='commission_mapping_missing',processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,'commission_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_commission_adjustments(
      commission_id,provider_id,provider_adjustment_id,adjustment_type,amount_minor,
      currency,minor_unit_scale,provider_state,source_event_id,effective_at
    ) values (
      v_commission.id,v_provider,p_normalized_event->>'provider_adjustment_id',
      p_normalized_event->>'adjustment_type',(p_normalized_event->>'amount_minor')::bigint,
      p_normalized_event->>'currency',(p_normalized_event->>'minor_unit_scale')::smallint,
      p_normalized_event->>'provider_state',p_provider_event_id,
      nullif(p_normalized_event->>'effective_at','')::timestamptz
    ) on conflict(provider_id,provider_adjustment_id) do nothing
    returning id into v_adjustment_id;

    if v_adjustment_id is null then
      select * into v_existing_commission_adjustment
      from private.affiliate_commission_adjustments a
      where a.provider_id=v_provider
        and a.provider_adjustment_id=p_normalized_event->>'provider_adjustment_id'
      for key share;
      if v_existing_commission_adjustment.commission_id<>v_commission.id
         or v_existing_commission_adjustment.adjustment_type<>p_normalized_event->>'adjustment_type'
         or v_existing_commission_adjustment.amount_minor<>(p_normalized_event->>'amount_minor')::bigint
         or v_existing_commission_adjustment.currency<>p_normalized_event->>'currency'
         or v_existing_commission_adjustment.minor_unit_scale<>(p_normalized_event->>'minor_unit_scale')::smallint then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='commission_adjustment_identity_conflict',processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,'commission_adjustment_identity_conflict'::text;
        return;
      end if;
    end if;
  end if;

  update private.affiliate_provider_event_receipts_v2
  set processing_state='processed',outcome_code='applied',processed_at=now()
  where id=v_receipt_id;

  return query select 'processed'::text,v_receipt_id,'applied'::text;
end
$$;

revoke all on function private.ingest_rewardful_event_v1(text,text,text,bytea,jsonb)
  from public,anon,authenticated;
grant execute on function private.ingest_rewardful_event_v1(text,text,text,bytea,jsonb)
  to service_role;

       or p_normalized_event->>'minor_unit_scale' is null
       or (p_normalized_event->>'minor_unit_scale') !~ '^[0-6]
      raise exception 'rewardful_sale_invalid_financial_fields';
    end if;

    v_amount := (p_normalized_event->>'amount_minor')::bigint;
    v_currency := p_normalized_event->>'currency';
    v_scale := (p_normalized_event->>'minor_unit_scale')::smallint;

    select * into v_attribution
    from private.affiliate_provider_referral_attributions a
    where a.provider_id=v_provider
      and a.provider_referral_id=p_normalized_event->>'provider_referral_id'
      and a.verification_state='verified'
    for key share;

    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='verified_referral_mapping_missing',
          processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,
        'verified_referral_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_provider_sales(
      provider_id,provider_sale_id,referral_attribution_id,click_id,
      workspace_id,direction_id,amount_minor,currency,minor_unit_scale,
      provider_state,occurred_at,provider_updated_at
    ) values (
      v_provider,p_normalized_event->>'provider_sale_id',v_attribution.id,
      v_attribution.click_id,v_attribution.workspace_id,v_attribution.direction_id,
      v_amount,v_currency,v_scale,p_normalized_event->>'provider_state',
      nullif(p_normalized_event->>'occurred_at','')::timestamptz,
      nullif(p_normalized_event->>'provider_updated_at','')::timestamptz
    )
    on conflict(provider_id,provider_sale_id) do nothing
    returning id into v_sale_id;

    if v_sale_id is null then
      select * into v_sale from private.affiliate_provider_sales s
      where s.provider_id=v_provider
        and s.provider_sale_id=p_normalized_event->>'provider_sale_id'
      for update;
      if v_sale.amount_minor<>v_amount or v_sale.currency<>v_currency
         or v_sale.minor_unit_scale<>v_scale
         or v_sale.referral_attribution_id<>v_attribution.id then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='sale_financial_basis_or_attribution_conflict',
            processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,
          'sale_financial_basis_or_attribution_conflict'::text;
        return;
      end if;
      v_sale_id:=v_sale.id;
    end if;

    for v_item in select value from jsonb_array_elements(
      coalesce(p_normalized_event->'commissions','[]'::jsonb)
    )
    loop
      v_count:=v_count+1;
      if jsonb_typeof(v_item)<>'object'
         or (v_item - array['provider_commission_id','amount_minor','currency',
                           'minor_unit_scale','provider_state'])<>'{}'::jsonb
         or nullif(v_item->>'provider_commission_id','') is null
         or length(v_item->>'provider_commission_id')>180
         or (v_item->>'amount_minor') !~ '^[0-9]{1,18}$'
         or (v_item->>'minor_unit_scale') !~ '^[0-6]$'
         or (v_item->>'currency') !~ '^[A-Z]{3}$'
         or nullif(v_item->>'provider_state','') is null then
        raise exception 'rewardful_commission_invalid_normalized_fields';
      end if;

      insert into private.affiliate_provider_commissions(
        sale_id,provider_id,provider_commission_id,amount_minor,currency,
        minor_unit_scale,provider_state
      ) values (
        v_sale_id,v_provider,v_item->>'provider_commission_id',
        (v_item->>'amount_minor')::bigint,v_item->>'currency',
        (v_item->>'minor_unit_scale')::smallint,v_item->>'provider_state'
      ) on conflict(provider_id,provider_commission_id) do nothing
      returning id into v_commission_id;

      if v_commission_id is null then
        select * into v_commission from private.affiliate_provider_commissions c
        where c.provider_id=v_provider
          and c.provider_commission_id=v_item->>'provider_commission_id'
        for update;
        if v_commission.sale_id<>v_sale_id
           or v_commission.amount_minor<>(v_item->>'amount_minor')::bigint
           or v_commission.currency<>v_item->>'currency'
           or v_commission.minor_unit_scale<>(v_item->>'minor_unit_scale')::smallint then
          raise exception 'rewardful_commission_financial_basis_conflict';
        end if;
      end if;
    end loop;

  elsif v_kind='sale_adjustment' then
    if (p_normalized_event - array[
      'kind','provider_sale_id','provider_adjustment_id','adjustment_type',
      'amount_minor','currency','minor_unit_scale','effective_at'
    ]) <> '{}'::jsonb then
      raise exception 'rewardful_sale_adjustment_unknown_fields';
    end if;
    if nullif(p_normalized_event->>'provider_sale_id','') is null
       or nullif(p_normalized_event->>'provider_adjustment_id','') is null
       or p_normalized_event->>'adjustment_type' not in ('refund','reversal','correction')
       or (p_normalized_event->>'amount_minor') !~ '^[1-9][0-9]{0,17}$'
       or (p_normalized_event->>'currency') !~ '^[A-Z]{3}$'
       or (p_normalized_event->>'minor_unit_scale') !~ '^[0-6]$' then
      raise exception 'rewardful_sale_adjustment_invalid_fields';
    end if;

    select * into v_sale from private.affiliate_provider_sales s
    where s.provider_id=v_provider and s.provider_sale_id=p_normalized_event->>'provider_sale_id'
    for key share;
    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='sale_mapping_missing',processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,'sale_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_sale_adjustments(
      sale_id,provider_id,provider_adjustment_id,adjustment_type,amount_minor,
      currency,minor_unit_scale,source_event_id,effective_at
    ) values (
      v_sale.id,v_provider,p_normalized_event->>'provider_adjustment_id',
      p_normalized_event->>'adjustment_type',(p_normalized_event->>'amount_minor')::bigint,
      p_normalized_event->>'currency',(p_normalized_event->>'minor_unit_scale')::smallint,
      p_provider_event_id,nullif(p_normalized_event->>'effective_at','')::timestamptz
    ) on conflict(provider_id,provider_adjustment_id) do nothing
    returning id into v_adjustment_id;

    if v_adjustment_id is null then
      select * into v_existing_sale_adjustment
      from private.affiliate_sale_adjustments a
      where a.provider_id=v_provider
        and a.provider_adjustment_id=p_normalized_event->>'provider_adjustment_id'
      for key share;
      if v_existing_sale_adjustment.sale_id<>v_sale.id
         or v_existing_sale_adjustment.adjustment_type<>p_normalized_event->>'adjustment_type'
         or v_existing_sale_adjustment.amount_minor<>(p_normalized_event->>'amount_minor')::bigint
         or v_existing_sale_adjustment.currency<>p_normalized_event->>'currency'
         or v_existing_sale_adjustment.minor_unit_scale<>(p_normalized_event->>'minor_unit_scale')::smallint then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='sale_adjustment_identity_conflict',processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,'sale_adjustment_identity_conflict'::text;
        return;
      end if;
    end if;

  elsif v_kind='commission_adjustment' then
    if (p_normalized_event - array[
      'kind','provider_commission_id','provider_adjustment_id','adjustment_type',
      'amount_minor','currency','minor_unit_scale','provider_state','effective_at'
    ]) <> '{}'::jsonb then
      raise exception 'rewardful_commission_adjustment_unknown_fields';
    end if;
    if nullif(p_normalized_event->>'provider_commission_id','') is null
       or nullif(p_normalized_event->>'provider_adjustment_id','') is null
       or p_normalized_event->>'adjustment_type' not in ('refund','reversal','correction')
       or (p_normalized_event->>'amount_minor') !~ '^[1-9][0-9]{0,17}$'
       or (p_normalized_event->>'currency') !~ '^[A-Z]{3}$'
       or (p_normalized_event->>'minor_unit_scale') !~ '^[0-6]$' then
      raise exception 'rewardful_commission_adjustment_invalid_fields';
    end if;

    select * into v_commission from private.affiliate_provider_commissions c
    where c.provider_id=v_provider
      and c.provider_commission_id=p_normalized_event->>'provider_commission_id'
    for key share;
    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='commission_mapping_missing',processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,'commission_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_commission_adjustments(
      commission_id,provider_id,provider_adjustment_id,adjustment_type,amount_minor,
      currency,minor_unit_scale,provider_state,source_event_id,effective_at
    ) values (
      v_commission.id,v_provider,p_normalized_event->>'provider_adjustment_id',
      p_normalized_event->>'adjustment_type',(p_normalized_event->>'amount_minor')::bigint,
      p_normalized_event->>'currency',(p_normalized_event->>'minor_unit_scale')::smallint,
      p_normalized_event->>'provider_state',p_provider_event_id,
      nullif(p_normalized_event->>'effective_at','')::timestamptz
    ) on conflict(provider_id,provider_adjustment_id) do nothing
    returning id into v_adjustment_id;

    if v_adjustment_id is null then
      select * into v_existing_commission_adjustment
      from private.affiliate_commission_adjustments a
      where a.provider_id=v_provider
        and a.provider_adjustment_id=p_normalized_event->>'provider_adjustment_id'
      for key share;
      if v_existing_commission_adjustment.commission_id<>v_commission.id
         or v_existing_commission_adjustment.adjustment_type<>p_normalized_event->>'adjustment_type'
         or v_existing_commission_adjustment.amount_minor<>(p_normalized_event->>'amount_minor')::bigint
         or v_existing_commission_adjustment.currency<>p_normalized_event->>'currency'
         or v_existing_commission_adjustment.minor_unit_scale<>(p_normalized_event->>'minor_unit_scale')::smallint then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='commission_adjustment_identity_conflict',processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,'commission_adjustment_identity_conflict'::text;
        return;
      end if;
    end if;
  end if;

  update private.affiliate_provider_event_receipts_v2
  set processing_state='processed',outcome_code='applied',processed_at=now()
  where id=v_receipt_id;

  return query select 'processed'::text,v_receipt_id,'applied'::text;
end
$$;

revoke all on function private.ingest_rewardful_event_v1(text,text,text,bytea,jsonb)
  from public,anon,authenticated;
grant execute on function private.ingest_rewardful_event_v1(text,text,text,bytea,jsonb)
  to service_role;

       or p_normalized_event->>'currency' is null
       or (p_normalized_event->>'currency') !~ '^[A-Z]{3}
      raise exception 'rewardful_sale_invalid_financial_fields';
    end if;

    v_amount := (p_normalized_event->>'amount_minor')::bigint;
    v_currency := p_normalized_event->>'currency';
    v_scale := (p_normalized_event->>'minor_unit_scale')::smallint;

    select * into v_attribution
    from private.affiliate_provider_referral_attributions a
    where a.provider_id=v_provider
      and a.provider_referral_id=p_normalized_event->>'provider_referral_id'
      and a.verification_state='verified'
    for key share;

    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='verified_referral_mapping_missing',
          processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,
        'verified_referral_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_provider_sales(
      provider_id,provider_sale_id,referral_attribution_id,click_id,
      workspace_id,direction_id,amount_minor,currency,minor_unit_scale,
      provider_state,occurred_at,provider_updated_at
    ) values (
      v_provider,p_normalized_event->>'provider_sale_id',v_attribution.id,
      v_attribution.click_id,v_attribution.workspace_id,v_attribution.direction_id,
      v_amount,v_currency,v_scale,p_normalized_event->>'provider_state',
      nullif(p_normalized_event->>'occurred_at','')::timestamptz,
      nullif(p_normalized_event->>'provider_updated_at','')::timestamptz
    )
    on conflict(provider_id,provider_sale_id) do nothing
    returning id into v_sale_id;

    if v_sale_id is null then
      select * into v_sale from private.affiliate_provider_sales s
      where s.provider_id=v_provider
        and s.provider_sale_id=p_normalized_event->>'provider_sale_id'
      for update;
      if v_sale.amount_minor<>v_amount or v_sale.currency<>v_currency
         or v_sale.minor_unit_scale<>v_scale
         or v_sale.referral_attribution_id<>v_attribution.id then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='sale_financial_basis_or_attribution_conflict',
            processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,
          'sale_financial_basis_or_attribution_conflict'::text;
        return;
      end if;
      v_sale_id:=v_sale.id;
    end if;

    for v_item in select value from jsonb_array_elements(
      coalesce(p_normalized_event->'commissions','[]'::jsonb)
    )
    loop
      v_count:=v_count+1;
      if jsonb_typeof(v_item)<>'object'
         or (v_item - array['provider_commission_id','amount_minor','currency',
                           'minor_unit_scale','provider_state'])<>'{}'::jsonb
         or nullif(v_item->>'provider_commission_id','') is null
         or length(v_item->>'provider_commission_id')>180
         or (v_item->>'amount_minor') !~ '^[0-9]{1,18}$'
         or (v_item->>'minor_unit_scale') !~ '^[0-6]$'
         or (v_item->>'currency') !~ '^[A-Z]{3}$'
         or nullif(v_item->>'provider_state','') is null then
        raise exception 'rewardful_commission_invalid_normalized_fields';
      end if;

      insert into private.affiliate_provider_commissions(
        sale_id,provider_id,provider_commission_id,amount_minor,currency,
        minor_unit_scale,provider_state
      ) values (
        v_sale_id,v_provider,v_item->>'provider_commission_id',
        (v_item->>'amount_minor')::bigint,v_item->>'currency',
        (v_item->>'minor_unit_scale')::smallint,v_item->>'provider_state'
      ) on conflict(provider_id,provider_commission_id) do nothing
      returning id into v_commission_id;

      if v_commission_id is null then
        select * into v_commission from private.affiliate_provider_commissions c
        where c.provider_id=v_provider
          and c.provider_commission_id=v_item->>'provider_commission_id'
        for update;
        if v_commission.sale_id<>v_sale_id
           or v_commission.amount_minor<>(v_item->>'amount_minor')::bigint
           or v_commission.currency<>v_item->>'currency'
           or v_commission.minor_unit_scale<>(v_item->>'minor_unit_scale')::smallint then
          raise exception 'rewardful_commission_financial_basis_conflict';
        end if;
      end if;
    end loop;

  elsif v_kind='sale_adjustment' then
    if (p_normalized_event - array[
      'kind','provider_sale_id','provider_adjustment_id','adjustment_type',
      'amount_minor','currency','minor_unit_scale','effective_at'
    ]) <> '{}'::jsonb then
      raise exception 'rewardful_sale_adjustment_unknown_fields';
    end if;
    if nullif(p_normalized_event->>'provider_sale_id','') is null
       or nullif(p_normalized_event->>'provider_adjustment_id','') is null
       or p_normalized_event->>'adjustment_type' not in ('refund','reversal','correction')
       or (p_normalized_event->>'amount_minor') !~ '^[1-9][0-9]{0,17}$'
       or (p_normalized_event->>'currency') !~ '^[A-Z]{3}$'
       or (p_normalized_event->>'minor_unit_scale') !~ '^[0-6]$' then
      raise exception 'rewardful_sale_adjustment_invalid_fields';
    end if;

    select * into v_sale from private.affiliate_provider_sales s
    where s.provider_id=v_provider and s.provider_sale_id=p_normalized_event->>'provider_sale_id'
    for key share;
    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='sale_mapping_missing',processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,'sale_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_sale_adjustments(
      sale_id,provider_id,provider_adjustment_id,adjustment_type,amount_minor,
      currency,minor_unit_scale,source_event_id,effective_at
    ) values (
      v_sale.id,v_provider,p_normalized_event->>'provider_adjustment_id',
      p_normalized_event->>'adjustment_type',(p_normalized_event->>'amount_minor')::bigint,
      p_normalized_event->>'currency',(p_normalized_event->>'minor_unit_scale')::smallint,
      p_provider_event_id,nullif(p_normalized_event->>'effective_at','')::timestamptz
    ) on conflict(provider_id,provider_adjustment_id) do nothing
    returning id into v_adjustment_id;

    if v_adjustment_id is null then
      select * into v_existing_sale_adjustment
      from private.affiliate_sale_adjustments a
      where a.provider_id=v_provider
        and a.provider_adjustment_id=p_normalized_event->>'provider_adjustment_id'
      for key share;
      if v_existing_sale_adjustment.sale_id<>v_sale.id
         or v_existing_sale_adjustment.adjustment_type<>p_normalized_event->>'adjustment_type'
         or v_existing_sale_adjustment.amount_minor<>(p_normalized_event->>'amount_minor')::bigint
         or v_existing_sale_adjustment.currency<>p_normalized_event->>'currency'
         or v_existing_sale_adjustment.minor_unit_scale<>(p_normalized_event->>'minor_unit_scale')::smallint then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='sale_adjustment_identity_conflict',processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,'sale_adjustment_identity_conflict'::text;
        return;
      end if;
    end if;

  elsif v_kind='commission_adjustment' then
    if (p_normalized_event - array[
      'kind','provider_commission_id','provider_adjustment_id','adjustment_type',
      'amount_minor','currency','minor_unit_scale','provider_state','effective_at'
    ]) <> '{}'::jsonb then
      raise exception 'rewardful_commission_adjustment_unknown_fields';
    end if;
    if nullif(p_normalized_event->>'provider_commission_id','') is null
       or nullif(p_normalized_event->>'provider_adjustment_id','') is null
       or p_normalized_event->>'adjustment_type' not in ('refund','reversal','correction')
       or (p_normalized_event->>'amount_minor') !~ '^[1-9][0-9]{0,17}$'
       or (p_normalized_event->>'currency') !~ '^[A-Z]{3}$'
       or (p_normalized_event->>'minor_unit_scale') !~ '^[0-6]$' then
      raise exception 'rewardful_commission_adjustment_invalid_fields';
    end if;

    select * into v_commission from private.affiliate_provider_commissions c
    where c.provider_id=v_provider
      and c.provider_commission_id=p_normalized_event->>'provider_commission_id'
    for key share;
    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='commission_mapping_missing',processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,'commission_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_commission_adjustments(
      commission_id,provider_id,provider_adjustment_id,adjustment_type,amount_minor,
      currency,minor_unit_scale,provider_state,source_event_id,effective_at
    ) values (
      v_commission.id,v_provider,p_normalized_event->>'provider_adjustment_id',
      p_normalized_event->>'adjustment_type',(p_normalized_event->>'amount_minor')::bigint,
      p_normalized_event->>'currency',(p_normalized_event->>'minor_unit_scale')::smallint,
      p_normalized_event->>'provider_state',p_provider_event_id,
      nullif(p_normalized_event->>'effective_at','')::timestamptz
    ) on conflict(provider_id,provider_adjustment_id) do nothing
    returning id into v_adjustment_id;

    if v_adjustment_id is null then
      select * into v_existing_commission_adjustment
      from private.affiliate_commission_adjustments a
      where a.provider_id=v_provider
        and a.provider_adjustment_id=p_normalized_event->>'provider_adjustment_id'
      for key share;
      if v_existing_commission_adjustment.commission_id<>v_commission.id
         or v_existing_commission_adjustment.adjustment_type<>p_normalized_event->>'adjustment_type'
         or v_existing_commission_adjustment.amount_minor<>(p_normalized_event->>'amount_minor')::bigint
         or v_existing_commission_adjustment.currency<>p_normalized_event->>'currency'
         or v_existing_commission_adjustment.minor_unit_scale<>(p_normalized_event->>'minor_unit_scale')::smallint then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='commission_adjustment_identity_conflict',processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,'commission_adjustment_identity_conflict'::text;
        return;
      end if;
    end if;
  end if;

  update private.affiliate_provider_event_receipts_v2
  set processing_state='processed',outcome_code='applied',processed_at=now()
  where id=v_receipt_id;

  return query select 'processed'::text,v_receipt_id,'applied'::text;
end
$$;

revoke all on function private.ingest_rewardful_event_v1(text,text,text,bytea,jsonb)
  from public,anon,authenticated;
grant execute on function private.ingest_rewardful_event_v1(text,text,text,bytea,jsonb)
  to service_role;

       or nullif(p_normalized_event->>'provider_state','') is null then
      raise exception 'rewardful_sale_invalid_financial_fields';
    end if;

    v_amount := (p_normalized_event->>'amount_minor')::bigint;
    v_currency := p_normalized_event->>'currency';
    v_scale := (p_normalized_event->>'minor_unit_scale')::smallint;

    select * into v_attribution
    from private.affiliate_provider_referral_attributions a
    where a.provider_id=v_provider
      and a.provider_referral_id=p_normalized_event->>'provider_referral_id'
      and a.verification_state='verified'
    for key share;

    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='verified_referral_mapping_missing',
          processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,
        'verified_referral_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_provider_sales(
      provider_id,provider_sale_id,referral_attribution_id,click_id,
      workspace_id,direction_id,amount_minor,currency,minor_unit_scale,
      provider_state,occurred_at,provider_updated_at
    ) values (
      v_provider,p_normalized_event->>'provider_sale_id',v_attribution.id,
      v_attribution.click_id,v_attribution.workspace_id,v_attribution.direction_id,
      v_amount,v_currency,v_scale,p_normalized_event->>'provider_state',
      nullif(p_normalized_event->>'occurred_at','')::timestamptz,
      nullif(p_normalized_event->>'provider_updated_at','')::timestamptz
    )
    on conflict(provider_id,provider_sale_id) do nothing
    returning id into v_sale_id;

    if v_sale_id is null then
      select * into v_sale from private.affiliate_provider_sales s
      where s.provider_id=v_provider
        and s.provider_sale_id=p_normalized_event->>'provider_sale_id'
      for update;
      if v_sale.amount_minor<>v_amount or v_sale.currency<>v_currency
         or v_sale.minor_unit_scale<>v_scale
         or v_sale.referral_attribution_id<>v_attribution.id then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='sale_financial_basis_or_attribution_conflict',
            processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,
          'sale_financial_basis_or_attribution_conflict'::text;
        return;
      end if;
      v_sale_id:=v_sale.id;
    end if;

    for v_item in select value from jsonb_array_elements(
      coalesce(p_normalized_event->'commissions','[]'::jsonb)
    )
    loop
      v_count:=v_count+1;
      if jsonb_typeof(v_item)<>'object'
         or (v_item - array['provider_commission_id','amount_minor','currency',
                           'minor_unit_scale','provider_state'])<>'{}'::jsonb
         or nullif(v_item->>'provider_commission_id','') is null
         or length(v_item->>'provider_commission_id')>180
         or (v_item->>'amount_minor') !~ '^[0-9]{1,18}$'
         or (v_item->>'minor_unit_scale') !~ '^[0-6]$'
         or (v_item->>'currency') !~ '^[A-Z]{3}$'
         or nullif(v_item->>'provider_state','') is null then
        raise exception 'rewardful_commission_invalid_normalized_fields';
      end if;

      insert into private.affiliate_provider_commissions(
        sale_id,provider_id,provider_commission_id,amount_minor,currency,
        minor_unit_scale,provider_state
      ) values (
        v_sale_id,v_provider,v_item->>'provider_commission_id',
        (v_item->>'amount_minor')::bigint,v_item->>'currency',
        (v_item->>'minor_unit_scale')::smallint,v_item->>'provider_state'
      ) on conflict(provider_id,provider_commission_id) do nothing
      returning id into v_commission_id;

      if v_commission_id is null then
        select * into v_commission from private.affiliate_provider_commissions c
        where c.provider_id=v_provider
          and c.provider_commission_id=v_item->>'provider_commission_id'
        for update;
        if v_commission.sale_id<>v_sale_id
           or v_commission.amount_minor<>(v_item->>'amount_minor')::bigint
           or v_commission.currency<>v_item->>'currency'
           or v_commission.minor_unit_scale<>(v_item->>'minor_unit_scale')::smallint then
          raise exception 'rewardful_commission_financial_basis_conflict';
        end if;
      end if;
    end loop;

  elsif v_kind='sale_adjustment' then
    if (p_normalized_event - array[
      'kind','provider_sale_id','provider_adjustment_id','adjustment_type',
      'amount_minor','currency','minor_unit_scale','effective_at'
    ]) <> '{}'::jsonb then
      raise exception 'rewardful_sale_adjustment_unknown_fields';
    end if;
    if nullif(p_normalized_event->>'provider_sale_id','') is null
       or nullif(p_normalized_event->>'provider_adjustment_id','') is null
       or p_normalized_event->>'adjustment_type' not in ('refund','reversal','correction')
       or (p_normalized_event->>'amount_minor') !~ '^[1-9][0-9]{0,17}$'
       or (p_normalized_event->>'currency') !~ '^[A-Z]{3}$'
       or (p_normalized_event->>'minor_unit_scale') !~ '^[0-6]$' then
      raise exception 'rewardful_sale_adjustment_invalid_fields';
    end if;

    select * into v_sale from private.affiliate_provider_sales s
    where s.provider_id=v_provider and s.provider_sale_id=p_normalized_event->>'provider_sale_id'
    for key share;
    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='sale_mapping_missing',processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,'sale_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_sale_adjustments(
      sale_id,provider_id,provider_adjustment_id,adjustment_type,amount_minor,
      currency,minor_unit_scale,source_event_id,effective_at
    ) values (
      v_sale.id,v_provider,p_normalized_event->>'provider_adjustment_id',
      p_normalized_event->>'adjustment_type',(p_normalized_event->>'amount_minor')::bigint,
      p_normalized_event->>'currency',(p_normalized_event->>'minor_unit_scale')::smallint,
      p_provider_event_id,nullif(p_normalized_event->>'effective_at','')::timestamptz
    ) on conflict(provider_id,provider_adjustment_id) do nothing
    returning id into v_adjustment_id;

    if v_adjustment_id is null then
      select * into v_existing_sale_adjustment
      from private.affiliate_sale_adjustments a
      where a.provider_id=v_provider
        and a.provider_adjustment_id=p_normalized_event->>'provider_adjustment_id'
      for key share;
      if v_existing_sale_adjustment.sale_id<>v_sale.id
         or v_existing_sale_adjustment.adjustment_type<>p_normalized_event->>'adjustment_type'
         or v_existing_sale_adjustment.amount_minor<>(p_normalized_event->>'amount_minor')::bigint
         or v_existing_sale_adjustment.currency<>p_normalized_event->>'currency'
         or v_existing_sale_adjustment.minor_unit_scale<>(p_normalized_event->>'minor_unit_scale')::smallint then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='sale_adjustment_identity_conflict',processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,'sale_adjustment_identity_conflict'::text;
        return;
      end if;
    end if;

  elsif v_kind='commission_adjustment' then
    if (p_normalized_event - array[
      'kind','provider_commission_id','provider_adjustment_id','adjustment_type',
      'amount_minor','currency','minor_unit_scale','provider_state','effective_at'
    ]) <> '{}'::jsonb then
      raise exception 'rewardful_commission_adjustment_unknown_fields';
    end if;
    if nullif(p_normalized_event->>'provider_commission_id','') is null
       or nullif(p_normalized_event->>'provider_adjustment_id','') is null
       or p_normalized_event->>'adjustment_type' not in ('refund','reversal','correction')
       or (p_normalized_event->>'amount_minor') !~ '^[1-9][0-9]{0,17}$'
       or (p_normalized_event->>'currency') !~ '^[A-Z]{3}$'
       or (p_normalized_event->>'minor_unit_scale') !~ '^[0-6]$' then
      raise exception 'rewardful_commission_adjustment_invalid_fields';
    end if;

    select * into v_commission from private.affiliate_provider_commissions c
    where c.provider_id=v_provider
      and c.provider_commission_id=p_normalized_event->>'provider_commission_id'
    for key share;
    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='commission_mapping_missing',processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,'commission_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_commission_adjustments(
      commission_id,provider_id,provider_adjustment_id,adjustment_type,amount_minor,
      currency,minor_unit_scale,provider_state,source_event_id,effective_at
    ) values (
      v_commission.id,v_provider,p_normalized_event->>'provider_adjustment_id',
      p_normalized_event->>'adjustment_type',(p_normalized_event->>'amount_minor')::bigint,
      p_normalized_event->>'currency',(p_normalized_event->>'minor_unit_scale')::smallint,
      p_normalized_event->>'provider_state',p_provider_event_id,
      nullif(p_normalized_event->>'effective_at','')::timestamptz
    ) on conflict(provider_id,provider_adjustment_id) do nothing
    returning id into v_adjustment_id;

    if v_adjustment_id is null then
      select * into v_existing_commission_adjustment
      from private.affiliate_commission_adjustments a
      where a.provider_id=v_provider
        and a.provider_adjustment_id=p_normalized_event->>'provider_adjustment_id'
      for key share;
      if v_existing_commission_adjustment.commission_id<>v_commission.id
         or v_existing_commission_adjustment.adjustment_type<>p_normalized_event->>'adjustment_type'
         or v_existing_commission_adjustment.amount_minor<>(p_normalized_event->>'amount_minor')::bigint
         or v_existing_commission_adjustment.currency<>p_normalized_event->>'currency'
         or v_existing_commission_adjustment.minor_unit_scale<>(p_normalized_event->>'minor_unit_scale')::smallint then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='commission_adjustment_identity_conflict',processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,'commission_adjustment_identity_conflict'::text;
        return;
      end if;
    end if;
  end if;

  update private.affiliate_provider_event_receipts_v2
  set processing_state='processed',outcome_code='applied',processed_at=now()
  where id=v_receipt_id;

  return query select 'processed'::text,v_receipt_id,'applied'::text;
end
$$;

revoke all on function private.ingest_rewardful_event_v1(text,text,text,bytea,jsonb)
  from public,anon,authenticated;
grant execute on function private.ingest_rewardful_event_v1(text,text,text,bytea,jsonb)
  to service_role;

         or v_item->>'minor_unit_scale' is null
         or (v_item->>'minor_unit_scale') !~ '^[0-6]
        raise exception 'rewardful_commission_invalid_normalized_fields';
      end if;

      insert into private.affiliate_provider_commissions(
        sale_id,provider_id,provider_commission_id,amount_minor,currency,
        minor_unit_scale,provider_state
      ) values (
        v_sale_id,v_provider,v_item->>'provider_commission_id',
        (v_item->>'amount_minor')::bigint,v_item->>'currency',
        (v_item->>'minor_unit_scale')::smallint,v_item->>'provider_state'
      ) on conflict(provider_id,provider_commission_id) do nothing
      returning id into v_commission_id;

      if v_commission_id is null then
        select * into v_commission from private.affiliate_provider_commissions c
        where c.provider_id=v_provider
          and c.provider_commission_id=v_item->>'provider_commission_id'
        for update;
        if v_commission.sale_id<>v_sale_id
           or v_commission.amount_minor<>(v_item->>'amount_minor')::bigint
           or v_commission.currency<>v_item->>'currency'
           or v_commission.minor_unit_scale<>(v_item->>'minor_unit_scale')::smallint then
          raise exception 'rewardful_commission_financial_basis_conflict';
        end if;
      end if;
    end loop;

  elsif v_kind='sale_adjustment' then
    if (p_normalized_event - array[
      'kind','provider_sale_id','provider_adjustment_id','adjustment_type',
      'amount_minor','currency','minor_unit_scale','effective_at'
    ]) <> '{}'::jsonb then
      raise exception 'rewardful_sale_adjustment_unknown_fields';
    end if;
    if nullif(p_normalized_event->>'provider_sale_id','') is null
       or nullif(p_normalized_event->>'provider_adjustment_id','') is null
       or p_normalized_event->>'adjustment_type' not in ('refund','reversal','correction')
       or (p_normalized_event->>'amount_minor') !~ '^[1-9][0-9]{0,17}$'
       or (p_normalized_event->>'currency') !~ '^[A-Z]{3}$'
       or (p_normalized_event->>'minor_unit_scale') !~ '^[0-6]$' then
      raise exception 'rewardful_sale_adjustment_invalid_fields';
    end if;

    select * into v_sale from private.affiliate_provider_sales s
    where s.provider_id=v_provider and s.provider_sale_id=p_normalized_event->>'provider_sale_id'
    for key share;
    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='sale_mapping_missing',processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,'sale_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_sale_adjustments(
      sale_id,provider_id,provider_adjustment_id,adjustment_type,amount_minor,
      currency,minor_unit_scale,source_event_id,effective_at
    ) values (
      v_sale.id,v_provider,p_normalized_event->>'provider_adjustment_id',
      p_normalized_event->>'adjustment_type',(p_normalized_event->>'amount_minor')::bigint,
      p_normalized_event->>'currency',(p_normalized_event->>'minor_unit_scale')::smallint,
      p_provider_event_id,nullif(p_normalized_event->>'effective_at','')::timestamptz
    ) on conflict(provider_id,provider_adjustment_id) do nothing
    returning id into v_adjustment_id;

    if v_adjustment_id is null then
      select * into v_existing_sale_adjustment
      from private.affiliate_sale_adjustments a
      where a.provider_id=v_provider
        and a.provider_adjustment_id=p_normalized_event->>'provider_adjustment_id'
      for key share;
      if v_existing_sale_adjustment.sale_id<>v_sale.id
         or v_existing_sale_adjustment.adjustment_type<>p_normalized_event->>'adjustment_type'
         or v_existing_sale_adjustment.amount_minor<>(p_normalized_event->>'amount_minor')::bigint
         or v_existing_sale_adjustment.currency<>p_normalized_event->>'currency'
         or v_existing_sale_adjustment.minor_unit_scale<>(p_normalized_event->>'minor_unit_scale')::smallint then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='sale_adjustment_identity_conflict',processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,'sale_adjustment_identity_conflict'::text;
        return;
      end if;
    end if;

  elsif v_kind='commission_adjustment' then
    if (p_normalized_event - array[
      'kind','provider_commission_id','provider_adjustment_id','adjustment_type',
      'amount_minor','currency','minor_unit_scale','provider_state','effective_at'
    ]) <> '{}'::jsonb then
      raise exception 'rewardful_commission_adjustment_unknown_fields';
    end if;
    if nullif(p_normalized_event->>'provider_commission_id','') is null
       or nullif(p_normalized_event->>'provider_adjustment_id','') is null
       or p_normalized_event->>'adjustment_type' not in ('refund','reversal','correction')
       or (p_normalized_event->>'amount_minor') !~ '^[1-9][0-9]{0,17}$'
       or (p_normalized_event->>'currency') !~ '^[A-Z]{3}$'
       or (p_normalized_event->>'minor_unit_scale') !~ '^[0-6]$' then
      raise exception 'rewardful_commission_adjustment_invalid_fields';
    end if;

    select * into v_commission from private.affiliate_provider_commissions c
    where c.provider_id=v_provider
      and c.provider_commission_id=p_normalized_event->>'provider_commission_id'
    for key share;
    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='commission_mapping_missing',processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,'commission_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_commission_adjustments(
      commission_id,provider_id,provider_adjustment_id,adjustment_type,amount_minor,
      currency,minor_unit_scale,provider_state,source_event_id,effective_at
    ) values (
      v_commission.id,v_provider,p_normalized_event->>'provider_adjustment_id',
      p_normalized_event->>'adjustment_type',(p_normalized_event->>'amount_minor')::bigint,
      p_normalized_event->>'currency',(p_normalized_event->>'minor_unit_scale')::smallint,
      p_normalized_event->>'provider_state',p_provider_event_id,
      nullif(p_normalized_event->>'effective_at','')::timestamptz
    ) on conflict(provider_id,provider_adjustment_id) do nothing
    returning id into v_adjustment_id;

    if v_adjustment_id is null then
      select * into v_existing_commission_adjustment
      from private.affiliate_commission_adjustments a
      where a.provider_id=v_provider
        and a.provider_adjustment_id=p_normalized_event->>'provider_adjustment_id'
      for key share;
      if v_existing_commission_adjustment.commission_id<>v_commission.id
         or v_existing_commission_adjustment.adjustment_type<>p_normalized_event->>'adjustment_type'
         or v_existing_commission_adjustment.amount_minor<>(p_normalized_event->>'amount_minor')::bigint
         or v_existing_commission_adjustment.currency<>p_normalized_event->>'currency'
         or v_existing_commission_adjustment.minor_unit_scale<>(p_normalized_event->>'minor_unit_scale')::smallint then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='commission_adjustment_identity_conflict',processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,'commission_adjustment_identity_conflict'::text;
        return;
      end if;
    end if;
  end if;

  update private.affiliate_provider_event_receipts_v2
  set processing_state='processed',outcome_code='applied',processed_at=now()
  where id=v_receipt_id;

  return query select 'processed'::text,v_receipt_id,'applied'::text;
end
$$;

revoke all on function private.ingest_rewardful_event_v1(text,text,text,bytea,jsonb)
  from public,anon,authenticated;
grant execute on function private.ingest_rewardful_event_v1(text,text,text,bytea,jsonb)
  to service_role;

       or p_normalized_event->>'minor_unit_scale' is null
       or (p_normalized_event->>'minor_unit_scale') !~ '^[0-6]
      raise exception 'rewardful_sale_invalid_financial_fields';
    end if;

    v_amount := (p_normalized_event->>'amount_minor')::bigint;
    v_currency := p_normalized_event->>'currency';
    v_scale := (p_normalized_event->>'minor_unit_scale')::smallint;

    select * into v_attribution
    from private.affiliate_provider_referral_attributions a
    where a.provider_id=v_provider
      and a.provider_referral_id=p_normalized_event->>'provider_referral_id'
      and a.verification_state='verified'
    for key share;

    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='verified_referral_mapping_missing',
          processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,
        'verified_referral_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_provider_sales(
      provider_id,provider_sale_id,referral_attribution_id,click_id,
      workspace_id,direction_id,amount_minor,currency,minor_unit_scale,
      provider_state,occurred_at,provider_updated_at
    ) values (
      v_provider,p_normalized_event->>'provider_sale_id',v_attribution.id,
      v_attribution.click_id,v_attribution.workspace_id,v_attribution.direction_id,
      v_amount,v_currency,v_scale,p_normalized_event->>'provider_state',
      nullif(p_normalized_event->>'occurred_at','')::timestamptz,
      nullif(p_normalized_event->>'provider_updated_at','')::timestamptz
    )
    on conflict(provider_id,provider_sale_id) do nothing
    returning id into v_sale_id;

    if v_sale_id is null then
      select * into v_sale from private.affiliate_provider_sales s
      where s.provider_id=v_provider
        and s.provider_sale_id=p_normalized_event->>'provider_sale_id'
      for update;
      if v_sale.amount_minor<>v_amount or v_sale.currency<>v_currency
         or v_sale.minor_unit_scale<>v_scale
         or v_sale.referral_attribution_id<>v_attribution.id then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='sale_financial_basis_or_attribution_conflict',
            processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,
          'sale_financial_basis_or_attribution_conflict'::text;
        return;
      end if;
      v_sale_id:=v_sale.id;
    end if;

    for v_item in select value from jsonb_array_elements(
      coalesce(p_normalized_event->'commissions','[]'::jsonb)
    )
    loop
      v_count:=v_count+1;
      if jsonb_typeof(v_item)<>'object'
         or (v_item - array['provider_commission_id','amount_minor','currency',
                           'minor_unit_scale','provider_state'])<>'{}'::jsonb
         or nullif(v_item->>'provider_commission_id','') is null
         or length(v_item->>'provider_commission_id')>180
         or (v_item->>'amount_minor') !~ '^[0-9]{1,18}$'
         or (v_item->>'minor_unit_scale') !~ '^[0-6]$'
         or (v_item->>'currency') !~ '^[A-Z]{3}$'
         or nullif(v_item->>'provider_state','') is null then
        raise exception 'rewardful_commission_invalid_normalized_fields';
      end if;

      insert into private.affiliate_provider_commissions(
        sale_id,provider_id,provider_commission_id,amount_minor,currency,
        minor_unit_scale,provider_state
      ) values (
        v_sale_id,v_provider,v_item->>'provider_commission_id',
        (v_item->>'amount_minor')::bigint,v_item->>'currency',
        (v_item->>'minor_unit_scale')::smallint,v_item->>'provider_state'
      ) on conflict(provider_id,provider_commission_id) do nothing
      returning id into v_commission_id;

      if v_commission_id is null then
        select * into v_commission from private.affiliate_provider_commissions c
        where c.provider_id=v_provider
          and c.provider_commission_id=v_item->>'provider_commission_id'
        for update;
        if v_commission.sale_id<>v_sale_id
           or v_commission.amount_minor<>(v_item->>'amount_minor')::bigint
           or v_commission.currency<>v_item->>'currency'
           or v_commission.minor_unit_scale<>(v_item->>'minor_unit_scale')::smallint then
          raise exception 'rewardful_commission_financial_basis_conflict';
        end if;
      end if;
    end loop;

  elsif v_kind='sale_adjustment' then
    if (p_normalized_event - array[
      'kind','provider_sale_id','provider_adjustment_id','adjustment_type',
      'amount_minor','currency','minor_unit_scale','effective_at'
    ]) <> '{}'::jsonb then
      raise exception 'rewardful_sale_adjustment_unknown_fields';
    end if;
    if nullif(p_normalized_event->>'provider_sale_id','') is null
       or nullif(p_normalized_event->>'provider_adjustment_id','') is null
       or p_normalized_event->>'adjustment_type' not in ('refund','reversal','correction')
       or (p_normalized_event->>'amount_minor') !~ '^[1-9][0-9]{0,17}$'
       or (p_normalized_event->>'currency') !~ '^[A-Z]{3}$'
       or (p_normalized_event->>'minor_unit_scale') !~ '^[0-6]$' then
      raise exception 'rewardful_sale_adjustment_invalid_fields';
    end if;

    select * into v_sale from private.affiliate_provider_sales s
    where s.provider_id=v_provider and s.provider_sale_id=p_normalized_event->>'provider_sale_id'
    for key share;
    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='sale_mapping_missing',processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,'sale_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_sale_adjustments(
      sale_id,provider_id,provider_adjustment_id,adjustment_type,amount_minor,
      currency,minor_unit_scale,source_event_id,effective_at
    ) values (
      v_sale.id,v_provider,p_normalized_event->>'provider_adjustment_id',
      p_normalized_event->>'adjustment_type',(p_normalized_event->>'amount_minor')::bigint,
      p_normalized_event->>'currency',(p_normalized_event->>'minor_unit_scale')::smallint,
      p_provider_event_id,nullif(p_normalized_event->>'effective_at','')::timestamptz
    ) on conflict(provider_id,provider_adjustment_id) do nothing
    returning id into v_adjustment_id;

    if v_adjustment_id is null then
      select * into v_existing_sale_adjustment
      from private.affiliate_sale_adjustments a
      where a.provider_id=v_provider
        and a.provider_adjustment_id=p_normalized_event->>'provider_adjustment_id'
      for key share;
      if v_existing_sale_adjustment.sale_id<>v_sale.id
         or v_existing_sale_adjustment.adjustment_type<>p_normalized_event->>'adjustment_type'
         or v_existing_sale_adjustment.amount_minor<>(p_normalized_event->>'amount_minor')::bigint
         or v_existing_sale_adjustment.currency<>p_normalized_event->>'currency'
         or v_existing_sale_adjustment.minor_unit_scale<>(p_normalized_event->>'minor_unit_scale')::smallint then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='sale_adjustment_identity_conflict',processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,'sale_adjustment_identity_conflict'::text;
        return;
      end if;
    end if;

  elsif v_kind='commission_adjustment' then
    if (p_normalized_event - array[
      'kind','provider_commission_id','provider_adjustment_id','adjustment_type',
      'amount_minor','currency','minor_unit_scale','provider_state','effective_at'
    ]) <> '{}'::jsonb then
      raise exception 'rewardful_commission_adjustment_unknown_fields';
    end if;
    if nullif(p_normalized_event->>'provider_commission_id','') is null
       or nullif(p_normalized_event->>'provider_adjustment_id','') is null
       or p_normalized_event->>'adjustment_type' not in ('refund','reversal','correction')
       or (p_normalized_event->>'amount_minor') !~ '^[1-9][0-9]{0,17}$'
       or (p_normalized_event->>'currency') !~ '^[A-Z]{3}$'
       or (p_normalized_event->>'minor_unit_scale') !~ '^[0-6]$' then
      raise exception 'rewardful_commission_adjustment_invalid_fields';
    end if;

    select * into v_commission from private.affiliate_provider_commissions c
    where c.provider_id=v_provider
      and c.provider_commission_id=p_normalized_event->>'provider_commission_id'
    for key share;
    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='commission_mapping_missing',processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,'commission_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_commission_adjustments(
      commission_id,provider_id,provider_adjustment_id,adjustment_type,amount_minor,
      currency,minor_unit_scale,provider_state,source_event_id,effective_at
    ) values (
      v_commission.id,v_provider,p_normalized_event->>'provider_adjustment_id',
      p_normalized_event->>'adjustment_type',(p_normalized_event->>'amount_minor')::bigint,
      p_normalized_event->>'currency',(p_normalized_event->>'minor_unit_scale')::smallint,
      p_normalized_event->>'provider_state',p_provider_event_id,
      nullif(p_normalized_event->>'effective_at','')::timestamptz
    ) on conflict(provider_id,provider_adjustment_id) do nothing
    returning id into v_adjustment_id;

    if v_adjustment_id is null then
      select * into v_existing_commission_adjustment
      from private.affiliate_commission_adjustments a
      where a.provider_id=v_provider
        and a.provider_adjustment_id=p_normalized_event->>'provider_adjustment_id'
      for key share;
      if v_existing_commission_adjustment.commission_id<>v_commission.id
         or v_existing_commission_adjustment.adjustment_type<>p_normalized_event->>'adjustment_type'
         or v_existing_commission_adjustment.amount_minor<>(p_normalized_event->>'amount_minor')::bigint
         or v_existing_commission_adjustment.currency<>p_normalized_event->>'currency'
         or v_existing_commission_adjustment.minor_unit_scale<>(p_normalized_event->>'minor_unit_scale')::smallint then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='commission_adjustment_identity_conflict',processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,'commission_adjustment_identity_conflict'::text;
        return;
      end if;
    end if;
  end if;

  update private.affiliate_provider_event_receipts_v2
  set processing_state='processed',outcome_code='applied',processed_at=now()
  where id=v_receipt_id;

  return query select 'processed'::text,v_receipt_id,'applied'::text;
end
$$;

revoke all on function private.ingest_rewardful_event_v1(text,text,text,bytea,jsonb)
  from public,anon,authenticated;
grant execute on function private.ingest_rewardful_event_v1(text,text,text,bytea,jsonb)
  to service_role;

       or p_normalized_event->>'currency' is null
       or (p_normalized_event->>'currency') !~ '^[A-Z]{3}
      raise exception 'rewardful_sale_invalid_financial_fields';
    end if;

    v_amount := (p_normalized_event->>'amount_minor')::bigint;
    v_currency := p_normalized_event->>'currency';
    v_scale := (p_normalized_event->>'minor_unit_scale')::smallint;

    select * into v_attribution
    from private.affiliate_provider_referral_attributions a
    where a.provider_id=v_provider
      and a.provider_referral_id=p_normalized_event->>'provider_referral_id'
      and a.verification_state='verified'
    for key share;

    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='verified_referral_mapping_missing',
          processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,
        'verified_referral_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_provider_sales(
      provider_id,provider_sale_id,referral_attribution_id,click_id,
      workspace_id,direction_id,amount_minor,currency,minor_unit_scale,
      provider_state,occurred_at,provider_updated_at
    ) values (
      v_provider,p_normalized_event->>'provider_sale_id',v_attribution.id,
      v_attribution.click_id,v_attribution.workspace_id,v_attribution.direction_id,
      v_amount,v_currency,v_scale,p_normalized_event->>'provider_state',
      nullif(p_normalized_event->>'occurred_at','')::timestamptz,
      nullif(p_normalized_event->>'provider_updated_at','')::timestamptz
    )
    on conflict(provider_id,provider_sale_id) do nothing
    returning id into v_sale_id;

    if v_sale_id is null then
      select * into v_sale from private.affiliate_provider_sales s
      where s.provider_id=v_provider
        and s.provider_sale_id=p_normalized_event->>'provider_sale_id'
      for update;
      if v_sale.amount_minor<>v_amount or v_sale.currency<>v_currency
         or v_sale.minor_unit_scale<>v_scale
         or v_sale.referral_attribution_id<>v_attribution.id then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='sale_financial_basis_or_attribution_conflict',
            processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,
          'sale_financial_basis_or_attribution_conflict'::text;
        return;
      end if;
      v_sale_id:=v_sale.id;
    end if;

    for v_item in select value from jsonb_array_elements(
      coalesce(p_normalized_event->'commissions','[]'::jsonb)
    )
    loop
      v_count:=v_count+1;
      if jsonb_typeof(v_item)<>'object'
         or (v_item - array['provider_commission_id','amount_minor','currency',
                           'minor_unit_scale','provider_state'])<>'{}'::jsonb
         or nullif(v_item->>'provider_commission_id','') is null
         or length(v_item->>'provider_commission_id')>180
         or (v_item->>'amount_minor') !~ '^[0-9]{1,18}$'
         or (v_item->>'minor_unit_scale') !~ '^[0-6]$'
         or (v_item->>'currency') !~ '^[A-Z]{3}$'
         or nullif(v_item->>'provider_state','') is null then
        raise exception 'rewardful_commission_invalid_normalized_fields';
      end if;

      insert into private.affiliate_provider_commissions(
        sale_id,provider_id,provider_commission_id,amount_minor,currency,
        minor_unit_scale,provider_state
      ) values (
        v_sale_id,v_provider,v_item->>'provider_commission_id',
        (v_item->>'amount_minor')::bigint,v_item->>'currency',
        (v_item->>'minor_unit_scale')::smallint,v_item->>'provider_state'
      ) on conflict(provider_id,provider_commission_id) do nothing
      returning id into v_commission_id;

      if v_commission_id is null then
        select * into v_commission from private.affiliate_provider_commissions c
        where c.provider_id=v_provider
          and c.provider_commission_id=v_item->>'provider_commission_id'
        for update;
        if v_commission.sale_id<>v_sale_id
           or v_commission.amount_minor<>(v_item->>'amount_minor')::bigint
           or v_commission.currency<>v_item->>'currency'
           or v_commission.minor_unit_scale<>(v_item->>'minor_unit_scale')::smallint then
          raise exception 'rewardful_commission_financial_basis_conflict';
        end if;
      end if;
    end loop;

  elsif v_kind='sale_adjustment' then
    if (p_normalized_event - array[
      'kind','provider_sale_id','provider_adjustment_id','adjustment_type',
      'amount_minor','currency','minor_unit_scale','effective_at'
    ]) <> '{}'::jsonb then
      raise exception 'rewardful_sale_adjustment_unknown_fields';
    end if;
    if nullif(p_normalized_event->>'provider_sale_id','') is null
       or nullif(p_normalized_event->>'provider_adjustment_id','') is null
       or p_normalized_event->>'adjustment_type' not in ('refund','reversal','correction')
       or (p_normalized_event->>'amount_minor') !~ '^[1-9][0-9]{0,17}$'
       or (p_normalized_event->>'currency') !~ '^[A-Z]{3}$'
       or (p_normalized_event->>'minor_unit_scale') !~ '^[0-6]$' then
      raise exception 'rewardful_sale_adjustment_invalid_fields';
    end if;

    select * into v_sale from private.affiliate_provider_sales s
    where s.provider_id=v_provider and s.provider_sale_id=p_normalized_event->>'provider_sale_id'
    for key share;
    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='sale_mapping_missing',processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,'sale_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_sale_adjustments(
      sale_id,provider_id,provider_adjustment_id,adjustment_type,amount_minor,
      currency,minor_unit_scale,source_event_id,effective_at
    ) values (
      v_sale.id,v_provider,p_normalized_event->>'provider_adjustment_id',
      p_normalized_event->>'adjustment_type',(p_normalized_event->>'amount_minor')::bigint,
      p_normalized_event->>'currency',(p_normalized_event->>'minor_unit_scale')::smallint,
      p_provider_event_id,nullif(p_normalized_event->>'effective_at','')::timestamptz
    ) on conflict(provider_id,provider_adjustment_id) do nothing
    returning id into v_adjustment_id;

    if v_adjustment_id is null then
      select * into v_existing_sale_adjustment
      from private.affiliate_sale_adjustments a
      where a.provider_id=v_provider
        and a.provider_adjustment_id=p_normalized_event->>'provider_adjustment_id'
      for key share;
      if v_existing_sale_adjustment.sale_id<>v_sale.id
         or v_existing_sale_adjustment.adjustment_type<>p_normalized_event->>'adjustment_type'
         or v_existing_sale_adjustment.amount_minor<>(p_normalized_event->>'amount_minor')::bigint
         or v_existing_sale_adjustment.currency<>p_normalized_event->>'currency'
         or v_existing_sale_adjustment.minor_unit_scale<>(p_normalized_event->>'minor_unit_scale')::smallint then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='sale_adjustment_identity_conflict',processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,'sale_adjustment_identity_conflict'::text;
        return;
      end if;
    end if;

  elsif v_kind='commission_adjustment' then
    if (p_normalized_event - array[
      'kind','provider_commission_id','provider_adjustment_id','adjustment_type',
      'amount_minor','currency','minor_unit_scale','provider_state','effective_at'
    ]) <> '{}'::jsonb then
      raise exception 'rewardful_commission_adjustment_unknown_fields';
    end if;
    if nullif(p_normalized_event->>'provider_commission_id','') is null
       or nullif(p_normalized_event->>'provider_adjustment_id','') is null
       or p_normalized_event->>'adjustment_type' not in ('refund','reversal','correction')
       or (p_normalized_event->>'amount_minor') !~ '^[1-9][0-9]{0,17}$'
       or (p_normalized_event->>'currency') !~ '^[A-Z]{3}$'
       or (p_normalized_event->>'minor_unit_scale') !~ '^[0-6]$' then
      raise exception 'rewardful_commission_adjustment_invalid_fields';
    end if;

    select * into v_commission from private.affiliate_provider_commissions c
    where c.provider_id=v_provider
      and c.provider_commission_id=p_normalized_event->>'provider_commission_id'
    for key share;
    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='commission_mapping_missing',processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,'commission_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_commission_adjustments(
      commission_id,provider_id,provider_adjustment_id,adjustment_type,amount_minor,
      currency,minor_unit_scale,provider_state,source_event_id,effective_at
    ) values (
      v_commission.id,v_provider,p_normalized_event->>'provider_adjustment_id',
      p_normalized_event->>'adjustment_type',(p_normalized_event->>'amount_minor')::bigint,
      p_normalized_event->>'currency',(p_normalized_event->>'minor_unit_scale')::smallint,
      p_normalized_event->>'provider_state',p_provider_event_id,
      nullif(p_normalized_event->>'effective_at','')::timestamptz
    ) on conflict(provider_id,provider_adjustment_id) do nothing
    returning id into v_adjustment_id;

    if v_adjustment_id is null then
      select * into v_existing_commission_adjustment
      from private.affiliate_commission_adjustments a
      where a.provider_id=v_provider
        and a.provider_adjustment_id=p_normalized_event->>'provider_adjustment_id'
      for key share;
      if v_existing_commission_adjustment.commission_id<>v_commission.id
         or v_existing_commission_adjustment.adjustment_type<>p_normalized_event->>'adjustment_type'
         or v_existing_commission_adjustment.amount_minor<>(p_normalized_event->>'amount_minor')::bigint
         or v_existing_commission_adjustment.currency<>p_normalized_event->>'currency'
         or v_existing_commission_adjustment.minor_unit_scale<>(p_normalized_event->>'minor_unit_scale')::smallint then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='commission_adjustment_identity_conflict',processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,'commission_adjustment_identity_conflict'::text;
        return;
      end if;
    end if;
  end if;

  update private.affiliate_provider_event_receipts_v2
  set processing_state='processed',outcome_code='applied',processed_at=now()
  where id=v_receipt_id;

  return query select 'processed'::text,v_receipt_id,'applied'::text;
end
$$;

revoke all on function private.ingest_rewardful_event_v1(text,text,text,bytea,jsonb)
  from public,anon,authenticated;
grant execute on function private.ingest_rewardful_event_v1(text,text,text,bytea,jsonb)
  to service_role;

       or nullif(p_normalized_event->>'provider_state','') is null then
      raise exception 'rewardful_sale_invalid_financial_fields';
    end if;

    v_amount := (p_normalized_event->>'amount_minor')::bigint;
    v_currency := p_normalized_event->>'currency';
    v_scale := (p_normalized_event->>'minor_unit_scale')::smallint;

    select * into v_attribution
    from private.affiliate_provider_referral_attributions a
    where a.provider_id=v_provider
      and a.provider_referral_id=p_normalized_event->>'provider_referral_id'
      and a.verification_state='verified'
    for key share;

    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='verified_referral_mapping_missing',
          processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,
        'verified_referral_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_provider_sales(
      provider_id,provider_sale_id,referral_attribution_id,click_id,
      workspace_id,direction_id,amount_minor,currency,minor_unit_scale,
      provider_state,occurred_at,provider_updated_at
    ) values (
      v_provider,p_normalized_event->>'provider_sale_id',v_attribution.id,
      v_attribution.click_id,v_attribution.workspace_id,v_attribution.direction_id,
      v_amount,v_currency,v_scale,p_normalized_event->>'provider_state',
      nullif(p_normalized_event->>'occurred_at','')::timestamptz,
      nullif(p_normalized_event->>'provider_updated_at','')::timestamptz
    )
    on conflict(provider_id,provider_sale_id) do nothing
    returning id into v_sale_id;

    if v_sale_id is null then
      select * into v_sale from private.affiliate_provider_sales s
      where s.provider_id=v_provider
        and s.provider_sale_id=p_normalized_event->>'provider_sale_id'
      for update;
      if v_sale.amount_minor<>v_amount or v_sale.currency<>v_currency
         or v_sale.minor_unit_scale<>v_scale
         or v_sale.referral_attribution_id<>v_attribution.id then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='sale_financial_basis_or_attribution_conflict',
            processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,
          'sale_financial_basis_or_attribution_conflict'::text;
        return;
      end if;
      v_sale_id:=v_sale.id;
    end if;

    for v_item in select value from jsonb_array_elements(
      coalesce(p_normalized_event->'commissions','[]'::jsonb)
    )
    loop
      v_count:=v_count+1;
      if jsonb_typeof(v_item)<>'object'
         or (v_item - array['provider_commission_id','amount_minor','currency',
                           'minor_unit_scale','provider_state'])<>'{}'::jsonb
         or nullif(v_item->>'provider_commission_id','') is null
         or length(v_item->>'provider_commission_id')>180
         or (v_item->>'amount_minor') !~ '^[0-9]{1,18}$'
         or (v_item->>'minor_unit_scale') !~ '^[0-6]$'
         or (v_item->>'currency') !~ '^[A-Z]{3}$'
         or nullif(v_item->>'provider_state','') is null then
        raise exception 'rewardful_commission_invalid_normalized_fields';
      end if;

      insert into private.affiliate_provider_commissions(
        sale_id,provider_id,provider_commission_id,amount_minor,currency,
        minor_unit_scale,provider_state
      ) values (
        v_sale_id,v_provider,v_item->>'provider_commission_id',
        (v_item->>'amount_minor')::bigint,v_item->>'currency',
        (v_item->>'minor_unit_scale')::smallint,v_item->>'provider_state'
      ) on conflict(provider_id,provider_commission_id) do nothing
      returning id into v_commission_id;

      if v_commission_id is null then
        select * into v_commission from private.affiliate_provider_commissions c
        where c.provider_id=v_provider
          and c.provider_commission_id=v_item->>'provider_commission_id'
        for update;
        if v_commission.sale_id<>v_sale_id
           or v_commission.amount_minor<>(v_item->>'amount_minor')::bigint
           or v_commission.currency<>v_item->>'currency'
           or v_commission.minor_unit_scale<>(v_item->>'minor_unit_scale')::smallint then
          raise exception 'rewardful_commission_financial_basis_conflict';
        end if;
      end if;
    end loop;

  elsif v_kind='sale_adjustment' then
    if (p_normalized_event - array[
      'kind','provider_sale_id','provider_adjustment_id','adjustment_type',
      'amount_minor','currency','minor_unit_scale','effective_at'
    ]) <> '{}'::jsonb then
      raise exception 'rewardful_sale_adjustment_unknown_fields';
    end if;
    if nullif(p_normalized_event->>'provider_sale_id','') is null
       or nullif(p_normalized_event->>'provider_adjustment_id','') is null
       or p_normalized_event->>'adjustment_type' not in ('refund','reversal','correction')
       or (p_normalized_event->>'amount_minor') !~ '^[1-9][0-9]{0,17}$'
       or (p_normalized_event->>'currency') !~ '^[A-Z]{3}$'
       or (p_normalized_event->>'minor_unit_scale') !~ '^[0-6]$' then
      raise exception 'rewardful_sale_adjustment_invalid_fields';
    end if;

    select * into v_sale from private.affiliate_provider_sales s
    where s.provider_id=v_provider and s.provider_sale_id=p_normalized_event->>'provider_sale_id'
    for key share;
    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='sale_mapping_missing',processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,'sale_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_sale_adjustments(
      sale_id,provider_id,provider_adjustment_id,adjustment_type,amount_minor,
      currency,minor_unit_scale,source_event_id,effective_at
    ) values (
      v_sale.id,v_provider,p_normalized_event->>'provider_adjustment_id',
      p_normalized_event->>'adjustment_type',(p_normalized_event->>'amount_minor')::bigint,
      p_normalized_event->>'currency',(p_normalized_event->>'minor_unit_scale')::smallint,
      p_provider_event_id,nullif(p_normalized_event->>'effective_at','')::timestamptz
    ) on conflict(provider_id,provider_adjustment_id) do nothing
    returning id into v_adjustment_id;

    if v_adjustment_id is null then
      select * into v_existing_sale_adjustment
      from private.affiliate_sale_adjustments a
      where a.provider_id=v_provider
        and a.provider_adjustment_id=p_normalized_event->>'provider_adjustment_id'
      for key share;
      if v_existing_sale_adjustment.sale_id<>v_sale.id
         or v_existing_sale_adjustment.adjustment_type<>p_normalized_event->>'adjustment_type'
         or v_existing_sale_adjustment.amount_minor<>(p_normalized_event->>'amount_minor')::bigint
         or v_existing_sale_adjustment.currency<>p_normalized_event->>'currency'
         or v_existing_sale_adjustment.minor_unit_scale<>(p_normalized_event->>'minor_unit_scale')::smallint then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='sale_adjustment_identity_conflict',processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,'sale_adjustment_identity_conflict'::text;
        return;
      end if;
    end if;

  elsif v_kind='commission_adjustment' then
    if (p_normalized_event - array[
      'kind','provider_commission_id','provider_adjustment_id','adjustment_type',
      'amount_minor','currency','minor_unit_scale','provider_state','effective_at'
    ]) <> '{}'::jsonb then
      raise exception 'rewardful_commission_adjustment_unknown_fields';
    end if;
    if nullif(p_normalized_event->>'provider_commission_id','') is null
       or nullif(p_normalized_event->>'provider_adjustment_id','') is null
       or p_normalized_event->>'adjustment_type' not in ('refund','reversal','correction')
       or (p_normalized_event->>'amount_minor') !~ '^[1-9][0-9]{0,17}$'
       or (p_normalized_event->>'currency') !~ '^[A-Z]{3}$'
       or (p_normalized_event->>'minor_unit_scale') !~ '^[0-6]$' then
      raise exception 'rewardful_commission_adjustment_invalid_fields';
    end if;

    select * into v_commission from private.affiliate_provider_commissions c
    where c.provider_id=v_provider
      and c.provider_commission_id=p_normalized_event->>'provider_commission_id'
    for key share;
    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='commission_mapping_missing',processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,'commission_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_commission_adjustments(
      commission_id,provider_id,provider_adjustment_id,adjustment_type,amount_minor,
      currency,minor_unit_scale,provider_state,source_event_id,effective_at
    ) values (
      v_commission.id,v_provider,p_normalized_event->>'provider_adjustment_id',
      p_normalized_event->>'adjustment_type',(p_normalized_event->>'amount_minor')::bigint,
      p_normalized_event->>'currency',(p_normalized_event->>'minor_unit_scale')::smallint,
      p_normalized_event->>'provider_state',p_provider_event_id,
      nullif(p_normalized_event->>'effective_at','')::timestamptz
    ) on conflict(provider_id,provider_adjustment_id) do nothing
    returning id into v_adjustment_id;

    if v_adjustment_id is null then
      select * into v_existing_commission_adjustment
      from private.affiliate_commission_adjustments a
      where a.provider_id=v_provider
        and a.provider_adjustment_id=p_normalized_event->>'provider_adjustment_id'
      for key share;
      if v_existing_commission_adjustment.commission_id<>v_commission.id
         or v_existing_commission_adjustment.adjustment_type<>p_normalized_event->>'adjustment_type'
         or v_existing_commission_adjustment.amount_minor<>(p_normalized_event->>'amount_minor')::bigint
         or v_existing_commission_adjustment.currency<>p_normalized_event->>'currency'
         or v_existing_commission_adjustment.minor_unit_scale<>(p_normalized_event->>'minor_unit_scale')::smallint then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='commission_adjustment_identity_conflict',processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,'commission_adjustment_identity_conflict'::text;
        return;
      end if;
    end if;
  end if;

  update private.affiliate_provider_event_receipts_v2
  set processing_state='processed',outcome_code='applied',processed_at=now()
  where id=v_receipt_id;

  return query select 'processed'::text,v_receipt_id,'applied'::text;
end
$$;

revoke all on function private.ingest_rewardful_event_v1(text,text,text,bytea,jsonb)
  from public,anon,authenticated;
grant execute on function private.ingest_rewardful_event_v1(text,text,text,bytea,jsonb)
  to service_role;

         or v_item->>'currency' is null
         or (v_item->>'currency') !~ '^[A-Z]{3}
        raise exception 'rewardful_commission_invalid_normalized_fields';
      end if;

      insert into private.affiliate_provider_commissions(
        sale_id,provider_id,provider_commission_id,amount_minor,currency,
        minor_unit_scale,provider_state
      ) values (
        v_sale_id,v_provider,v_item->>'provider_commission_id',
        (v_item->>'amount_minor')::bigint,v_item->>'currency',
        (v_item->>'minor_unit_scale')::smallint,v_item->>'provider_state'
      ) on conflict(provider_id,provider_commission_id) do nothing
      returning id into v_commission_id;

      if v_commission_id is null then
        select * into v_commission from private.affiliate_provider_commissions c
        where c.provider_id=v_provider
          and c.provider_commission_id=v_item->>'provider_commission_id'
        for update;
        if v_commission.sale_id<>v_sale_id
           or v_commission.amount_minor<>(v_item->>'amount_minor')::bigint
           or v_commission.currency<>v_item->>'currency'
           or v_commission.minor_unit_scale<>(v_item->>'minor_unit_scale')::smallint then
          raise exception 'rewardful_commission_financial_basis_conflict';
        end if;
      end if;
    end loop;

  elsif v_kind='sale_adjustment' then
    if (p_normalized_event - array[
      'kind','provider_sale_id','provider_adjustment_id','adjustment_type',
      'amount_minor','currency','minor_unit_scale','effective_at'
    ]) <> '{}'::jsonb then
      raise exception 'rewardful_sale_adjustment_unknown_fields';
    end if;
    if nullif(p_normalized_event->>'provider_sale_id','') is null
       or nullif(p_normalized_event->>'provider_adjustment_id','') is null
       or p_normalized_event->>'adjustment_type' not in ('refund','reversal','correction')
       or (p_normalized_event->>'amount_minor') !~ '^[1-9][0-9]{0,17}$'
       or (p_normalized_event->>'currency') !~ '^[A-Z]{3}$'
       or (p_normalized_event->>'minor_unit_scale') !~ '^[0-6]$' then
      raise exception 'rewardful_sale_adjustment_invalid_fields';
    end if;

    select * into v_sale from private.affiliate_provider_sales s
    where s.provider_id=v_provider and s.provider_sale_id=p_normalized_event->>'provider_sale_id'
    for key share;
    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='sale_mapping_missing',processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,'sale_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_sale_adjustments(
      sale_id,provider_id,provider_adjustment_id,adjustment_type,amount_minor,
      currency,minor_unit_scale,source_event_id,effective_at
    ) values (
      v_sale.id,v_provider,p_normalized_event->>'provider_adjustment_id',
      p_normalized_event->>'adjustment_type',(p_normalized_event->>'amount_minor')::bigint,
      p_normalized_event->>'currency',(p_normalized_event->>'minor_unit_scale')::smallint,
      p_provider_event_id,nullif(p_normalized_event->>'effective_at','')::timestamptz
    ) on conflict(provider_id,provider_adjustment_id) do nothing
    returning id into v_adjustment_id;

    if v_adjustment_id is null then
      select * into v_existing_sale_adjustment
      from private.affiliate_sale_adjustments a
      where a.provider_id=v_provider
        and a.provider_adjustment_id=p_normalized_event->>'provider_adjustment_id'
      for key share;
      if v_existing_sale_adjustment.sale_id<>v_sale.id
         or v_existing_sale_adjustment.adjustment_type<>p_normalized_event->>'adjustment_type'
         or v_existing_sale_adjustment.amount_minor<>(p_normalized_event->>'amount_minor')::bigint
         or v_existing_sale_adjustment.currency<>p_normalized_event->>'currency'
         or v_existing_sale_adjustment.minor_unit_scale<>(p_normalized_event->>'minor_unit_scale')::smallint then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='sale_adjustment_identity_conflict',processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,'sale_adjustment_identity_conflict'::text;
        return;
      end if;
    end if;

  elsif v_kind='commission_adjustment' then
    if (p_normalized_event - array[
      'kind','provider_commission_id','provider_adjustment_id','adjustment_type',
      'amount_minor','currency','minor_unit_scale','provider_state','effective_at'
    ]) <> '{}'::jsonb then
      raise exception 'rewardful_commission_adjustment_unknown_fields';
    end if;
    if nullif(p_normalized_event->>'provider_commission_id','') is null
       or nullif(p_normalized_event->>'provider_adjustment_id','') is null
       or p_normalized_event->>'adjustment_type' not in ('refund','reversal','correction')
       or (p_normalized_event->>'amount_minor') !~ '^[1-9][0-9]{0,17}$'
       or (p_normalized_event->>'currency') !~ '^[A-Z]{3}$'
       or (p_normalized_event->>'minor_unit_scale') !~ '^[0-6]$' then
      raise exception 'rewardful_commission_adjustment_invalid_fields';
    end if;

    select * into v_commission from private.affiliate_provider_commissions c
    where c.provider_id=v_provider
      and c.provider_commission_id=p_normalized_event->>'provider_commission_id'
    for key share;
    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='commission_mapping_missing',processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,'commission_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_commission_adjustments(
      commission_id,provider_id,provider_adjustment_id,adjustment_type,amount_minor,
      currency,minor_unit_scale,provider_state,source_event_id,effective_at
    ) values (
      v_commission.id,v_provider,p_normalized_event->>'provider_adjustment_id',
      p_normalized_event->>'adjustment_type',(p_normalized_event->>'amount_minor')::bigint,
      p_normalized_event->>'currency',(p_normalized_event->>'minor_unit_scale')::smallint,
      p_normalized_event->>'provider_state',p_provider_event_id,
      nullif(p_normalized_event->>'effective_at','')::timestamptz
    ) on conflict(provider_id,provider_adjustment_id) do nothing
    returning id into v_adjustment_id;

    if v_adjustment_id is null then
      select * into v_existing_commission_adjustment
      from private.affiliate_commission_adjustments a
      where a.provider_id=v_provider
        and a.provider_adjustment_id=p_normalized_event->>'provider_adjustment_id'
      for key share;
      if v_existing_commission_adjustment.commission_id<>v_commission.id
         or v_existing_commission_adjustment.adjustment_type<>p_normalized_event->>'adjustment_type'
         or v_existing_commission_adjustment.amount_minor<>(p_normalized_event->>'amount_minor')::bigint
         or v_existing_commission_adjustment.currency<>p_normalized_event->>'currency'
         or v_existing_commission_adjustment.minor_unit_scale<>(p_normalized_event->>'minor_unit_scale')::smallint then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='commission_adjustment_identity_conflict',processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,'commission_adjustment_identity_conflict'::text;
        return;
      end if;
    end if;
  end if;

  update private.affiliate_provider_event_receipts_v2
  set processing_state='processed',outcome_code='applied',processed_at=now()
  where id=v_receipt_id;

  return query select 'processed'::text,v_receipt_id,'applied'::text;
end
$$;

revoke all on function private.ingest_rewardful_event_v1(text,text,text,bytea,jsonb)
  from public,anon,authenticated;
grant execute on function private.ingest_rewardful_event_v1(text,text,text,bytea,jsonb)
  to service_role;

       or p_normalized_event->>'minor_unit_scale' is null
       or (p_normalized_event->>'minor_unit_scale') !~ '^[0-6]
      raise exception 'rewardful_sale_invalid_financial_fields';
    end if;

    v_amount := (p_normalized_event->>'amount_minor')::bigint;
    v_currency := p_normalized_event->>'currency';
    v_scale := (p_normalized_event->>'minor_unit_scale')::smallint;

    select * into v_attribution
    from private.affiliate_provider_referral_attributions a
    where a.provider_id=v_provider
      and a.provider_referral_id=p_normalized_event->>'provider_referral_id'
      and a.verification_state='verified'
    for key share;

    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='verified_referral_mapping_missing',
          processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,
        'verified_referral_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_provider_sales(
      provider_id,provider_sale_id,referral_attribution_id,click_id,
      workspace_id,direction_id,amount_minor,currency,minor_unit_scale,
      provider_state,occurred_at,provider_updated_at
    ) values (
      v_provider,p_normalized_event->>'provider_sale_id',v_attribution.id,
      v_attribution.click_id,v_attribution.workspace_id,v_attribution.direction_id,
      v_amount,v_currency,v_scale,p_normalized_event->>'provider_state',
      nullif(p_normalized_event->>'occurred_at','')::timestamptz,
      nullif(p_normalized_event->>'provider_updated_at','')::timestamptz
    )
    on conflict(provider_id,provider_sale_id) do nothing
    returning id into v_sale_id;

    if v_sale_id is null then
      select * into v_sale from private.affiliate_provider_sales s
      where s.provider_id=v_provider
        and s.provider_sale_id=p_normalized_event->>'provider_sale_id'
      for update;
      if v_sale.amount_minor<>v_amount or v_sale.currency<>v_currency
         or v_sale.minor_unit_scale<>v_scale
         or v_sale.referral_attribution_id<>v_attribution.id then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='sale_financial_basis_or_attribution_conflict',
            processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,
          'sale_financial_basis_or_attribution_conflict'::text;
        return;
      end if;
      v_sale_id:=v_sale.id;
    end if;

    for v_item in select value from jsonb_array_elements(
      coalesce(p_normalized_event->'commissions','[]'::jsonb)
    )
    loop
      v_count:=v_count+1;
      if jsonb_typeof(v_item)<>'object'
         or (v_item - array['provider_commission_id','amount_minor','currency',
                           'minor_unit_scale','provider_state'])<>'{}'::jsonb
         or nullif(v_item->>'provider_commission_id','') is null
         or length(v_item->>'provider_commission_id')>180
         or (v_item->>'amount_minor') !~ '^[0-9]{1,18}$'
         or (v_item->>'minor_unit_scale') !~ '^[0-6]$'
         or (v_item->>'currency') !~ '^[A-Z]{3}$'
         or nullif(v_item->>'provider_state','') is null then
        raise exception 'rewardful_commission_invalid_normalized_fields';
      end if;

      insert into private.affiliate_provider_commissions(
        sale_id,provider_id,provider_commission_id,amount_minor,currency,
        minor_unit_scale,provider_state
      ) values (
        v_sale_id,v_provider,v_item->>'provider_commission_id',
        (v_item->>'amount_minor')::bigint,v_item->>'currency',
        (v_item->>'minor_unit_scale')::smallint,v_item->>'provider_state'
      ) on conflict(provider_id,provider_commission_id) do nothing
      returning id into v_commission_id;

      if v_commission_id is null then
        select * into v_commission from private.affiliate_provider_commissions c
        where c.provider_id=v_provider
          and c.provider_commission_id=v_item->>'provider_commission_id'
        for update;
        if v_commission.sale_id<>v_sale_id
           or v_commission.amount_minor<>(v_item->>'amount_minor')::bigint
           or v_commission.currency<>v_item->>'currency'
           or v_commission.minor_unit_scale<>(v_item->>'minor_unit_scale')::smallint then
          raise exception 'rewardful_commission_financial_basis_conflict';
        end if;
      end if;
    end loop;

  elsif v_kind='sale_adjustment' then
    if (p_normalized_event - array[
      'kind','provider_sale_id','provider_adjustment_id','adjustment_type',
      'amount_minor','currency','minor_unit_scale','effective_at'
    ]) <> '{}'::jsonb then
      raise exception 'rewardful_sale_adjustment_unknown_fields';
    end if;
    if nullif(p_normalized_event->>'provider_sale_id','') is null
       or nullif(p_normalized_event->>'provider_adjustment_id','') is null
       or p_normalized_event->>'adjustment_type' not in ('refund','reversal','correction')
       or (p_normalized_event->>'amount_minor') !~ '^[1-9][0-9]{0,17}$'
       or (p_normalized_event->>'currency') !~ '^[A-Z]{3}$'
       or (p_normalized_event->>'minor_unit_scale') !~ '^[0-6]$' then
      raise exception 'rewardful_sale_adjustment_invalid_fields';
    end if;

    select * into v_sale from private.affiliate_provider_sales s
    where s.provider_id=v_provider and s.provider_sale_id=p_normalized_event->>'provider_sale_id'
    for key share;
    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='sale_mapping_missing',processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,'sale_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_sale_adjustments(
      sale_id,provider_id,provider_adjustment_id,adjustment_type,amount_minor,
      currency,minor_unit_scale,source_event_id,effective_at
    ) values (
      v_sale.id,v_provider,p_normalized_event->>'provider_adjustment_id',
      p_normalized_event->>'adjustment_type',(p_normalized_event->>'amount_minor')::bigint,
      p_normalized_event->>'currency',(p_normalized_event->>'minor_unit_scale')::smallint,
      p_provider_event_id,nullif(p_normalized_event->>'effective_at','')::timestamptz
    ) on conflict(provider_id,provider_adjustment_id) do nothing
    returning id into v_adjustment_id;

    if v_adjustment_id is null then
      select * into v_existing_sale_adjustment
      from private.affiliate_sale_adjustments a
      where a.provider_id=v_provider
        and a.provider_adjustment_id=p_normalized_event->>'provider_adjustment_id'
      for key share;
      if v_existing_sale_adjustment.sale_id<>v_sale.id
         or v_existing_sale_adjustment.adjustment_type<>p_normalized_event->>'adjustment_type'
         or v_existing_sale_adjustment.amount_minor<>(p_normalized_event->>'amount_minor')::bigint
         or v_existing_sale_adjustment.currency<>p_normalized_event->>'currency'
         or v_existing_sale_adjustment.minor_unit_scale<>(p_normalized_event->>'minor_unit_scale')::smallint then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='sale_adjustment_identity_conflict',processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,'sale_adjustment_identity_conflict'::text;
        return;
      end if;
    end if;

  elsif v_kind='commission_adjustment' then
    if (p_normalized_event - array[
      'kind','provider_commission_id','provider_adjustment_id','adjustment_type',
      'amount_minor','currency','minor_unit_scale','provider_state','effective_at'
    ]) <> '{}'::jsonb then
      raise exception 'rewardful_commission_adjustment_unknown_fields';
    end if;
    if nullif(p_normalized_event->>'provider_commission_id','') is null
       or nullif(p_normalized_event->>'provider_adjustment_id','') is null
       or p_normalized_event->>'adjustment_type' not in ('refund','reversal','correction')
       or (p_normalized_event->>'amount_minor') !~ '^[1-9][0-9]{0,17}$'
       or (p_normalized_event->>'currency') !~ '^[A-Z]{3}$'
       or (p_normalized_event->>'minor_unit_scale') !~ '^[0-6]$' then
      raise exception 'rewardful_commission_adjustment_invalid_fields';
    end if;

    select * into v_commission from private.affiliate_provider_commissions c
    where c.provider_id=v_provider
      and c.provider_commission_id=p_normalized_event->>'provider_commission_id'
    for key share;
    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='commission_mapping_missing',processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,'commission_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_commission_adjustments(
      commission_id,provider_id,provider_adjustment_id,adjustment_type,amount_minor,
      currency,minor_unit_scale,provider_state,source_event_id,effective_at
    ) values (
      v_commission.id,v_provider,p_normalized_event->>'provider_adjustment_id',
      p_normalized_event->>'adjustment_type',(p_normalized_event->>'amount_minor')::bigint,
      p_normalized_event->>'currency',(p_normalized_event->>'minor_unit_scale')::smallint,
      p_normalized_event->>'provider_state',p_provider_event_id,
      nullif(p_normalized_event->>'effective_at','')::timestamptz
    ) on conflict(provider_id,provider_adjustment_id) do nothing
    returning id into v_adjustment_id;

    if v_adjustment_id is null then
      select * into v_existing_commission_adjustment
      from private.affiliate_commission_adjustments a
      where a.provider_id=v_provider
        and a.provider_adjustment_id=p_normalized_event->>'provider_adjustment_id'
      for key share;
      if v_existing_commission_adjustment.commission_id<>v_commission.id
         or v_existing_commission_adjustment.adjustment_type<>p_normalized_event->>'adjustment_type'
         or v_existing_commission_adjustment.amount_minor<>(p_normalized_event->>'amount_minor')::bigint
         or v_existing_commission_adjustment.currency<>p_normalized_event->>'currency'
         or v_existing_commission_adjustment.minor_unit_scale<>(p_normalized_event->>'minor_unit_scale')::smallint then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='commission_adjustment_identity_conflict',processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,'commission_adjustment_identity_conflict'::text;
        return;
      end if;
    end if;
  end if;

  update private.affiliate_provider_event_receipts_v2
  set processing_state='processed',outcome_code='applied',processed_at=now()
  where id=v_receipt_id;

  return query select 'processed'::text,v_receipt_id,'applied'::text;
end
$$;

revoke all on function private.ingest_rewardful_event_v1(text,text,text,bytea,jsonb)
  from public,anon,authenticated;
grant execute on function private.ingest_rewardful_event_v1(text,text,text,bytea,jsonb)
  to service_role;

       or p_normalized_event->>'currency' is null
       or (p_normalized_event->>'currency') !~ '^[A-Z]{3}
      raise exception 'rewardful_sale_invalid_financial_fields';
    end if;

    v_amount := (p_normalized_event->>'amount_minor')::bigint;
    v_currency := p_normalized_event->>'currency';
    v_scale := (p_normalized_event->>'minor_unit_scale')::smallint;

    select * into v_attribution
    from private.affiliate_provider_referral_attributions a
    where a.provider_id=v_provider
      and a.provider_referral_id=p_normalized_event->>'provider_referral_id'
      and a.verification_state='verified'
    for key share;

    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='verified_referral_mapping_missing',
          processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,
        'verified_referral_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_provider_sales(
      provider_id,provider_sale_id,referral_attribution_id,click_id,
      workspace_id,direction_id,amount_minor,currency,minor_unit_scale,
      provider_state,occurred_at,provider_updated_at
    ) values (
      v_provider,p_normalized_event->>'provider_sale_id',v_attribution.id,
      v_attribution.click_id,v_attribution.workspace_id,v_attribution.direction_id,
      v_amount,v_currency,v_scale,p_normalized_event->>'provider_state',
      nullif(p_normalized_event->>'occurred_at','')::timestamptz,
      nullif(p_normalized_event->>'provider_updated_at','')::timestamptz
    )
    on conflict(provider_id,provider_sale_id) do nothing
    returning id into v_sale_id;

    if v_sale_id is null then
      select * into v_sale from private.affiliate_provider_sales s
      where s.provider_id=v_provider
        and s.provider_sale_id=p_normalized_event->>'provider_sale_id'
      for update;
      if v_sale.amount_minor<>v_amount or v_sale.currency<>v_currency
         or v_sale.minor_unit_scale<>v_scale
         or v_sale.referral_attribution_id<>v_attribution.id then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='sale_financial_basis_or_attribution_conflict',
            processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,
          'sale_financial_basis_or_attribution_conflict'::text;
        return;
      end if;
      v_sale_id:=v_sale.id;
    end if;

    for v_item in select value from jsonb_array_elements(
      coalesce(p_normalized_event->'commissions','[]'::jsonb)
    )
    loop
      v_count:=v_count+1;
      if jsonb_typeof(v_item)<>'object'
         or (v_item - array['provider_commission_id','amount_minor','currency',
                           'minor_unit_scale','provider_state'])<>'{}'::jsonb
         or nullif(v_item->>'provider_commission_id','') is null
         or length(v_item->>'provider_commission_id')>180
         or (v_item->>'amount_minor') !~ '^[0-9]{1,18}$'
         or (v_item->>'minor_unit_scale') !~ '^[0-6]$'
         or (v_item->>'currency') !~ '^[A-Z]{3}$'
         or nullif(v_item->>'provider_state','') is null then
        raise exception 'rewardful_commission_invalid_normalized_fields';
      end if;

      insert into private.affiliate_provider_commissions(
        sale_id,provider_id,provider_commission_id,amount_minor,currency,
        minor_unit_scale,provider_state
      ) values (
        v_sale_id,v_provider,v_item->>'provider_commission_id',
        (v_item->>'amount_minor')::bigint,v_item->>'currency',
        (v_item->>'minor_unit_scale')::smallint,v_item->>'provider_state'
      ) on conflict(provider_id,provider_commission_id) do nothing
      returning id into v_commission_id;

      if v_commission_id is null then
        select * into v_commission from private.affiliate_provider_commissions c
        where c.provider_id=v_provider
          and c.provider_commission_id=v_item->>'provider_commission_id'
        for update;
        if v_commission.sale_id<>v_sale_id
           or v_commission.amount_minor<>(v_item->>'amount_minor')::bigint
           or v_commission.currency<>v_item->>'currency'
           or v_commission.minor_unit_scale<>(v_item->>'minor_unit_scale')::smallint then
          raise exception 'rewardful_commission_financial_basis_conflict';
        end if;
      end if;
    end loop;

  elsif v_kind='sale_adjustment' then
    if (p_normalized_event - array[
      'kind','provider_sale_id','provider_adjustment_id','adjustment_type',
      'amount_minor','currency','minor_unit_scale','effective_at'
    ]) <> '{}'::jsonb then
      raise exception 'rewardful_sale_adjustment_unknown_fields';
    end if;
    if nullif(p_normalized_event->>'provider_sale_id','') is null
       or nullif(p_normalized_event->>'provider_adjustment_id','') is null
       or p_normalized_event->>'adjustment_type' not in ('refund','reversal','correction')
       or (p_normalized_event->>'amount_minor') !~ '^[1-9][0-9]{0,17}$'
       or (p_normalized_event->>'currency') !~ '^[A-Z]{3}$'
       or (p_normalized_event->>'minor_unit_scale') !~ '^[0-6]$' then
      raise exception 'rewardful_sale_adjustment_invalid_fields';
    end if;

    select * into v_sale from private.affiliate_provider_sales s
    where s.provider_id=v_provider and s.provider_sale_id=p_normalized_event->>'provider_sale_id'
    for key share;
    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='sale_mapping_missing',processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,'sale_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_sale_adjustments(
      sale_id,provider_id,provider_adjustment_id,adjustment_type,amount_minor,
      currency,minor_unit_scale,source_event_id,effective_at
    ) values (
      v_sale.id,v_provider,p_normalized_event->>'provider_adjustment_id',
      p_normalized_event->>'adjustment_type',(p_normalized_event->>'amount_minor')::bigint,
      p_normalized_event->>'currency',(p_normalized_event->>'minor_unit_scale')::smallint,
      p_provider_event_id,nullif(p_normalized_event->>'effective_at','')::timestamptz
    ) on conflict(provider_id,provider_adjustment_id) do nothing
    returning id into v_adjustment_id;

    if v_adjustment_id is null then
      select * into v_existing_sale_adjustment
      from private.affiliate_sale_adjustments a
      where a.provider_id=v_provider
        and a.provider_adjustment_id=p_normalized_event->>'provider_adjustment_id'
      for key share;
      if v_existing_sale_adjustment.sale_id<>v_sale.id
         or v_existing_sale_adjustment.adjustment_type<>p_normalized_event->>'adjustment_type'
         or v_existing_sale_adjustment.amount_minor<>(p_normalized_event->>'amount_minor')::bigint
         or v_existing_sale_adjustment.currency<>p_normalized_event->>'currency'
         or v_existing_sale_adjustment.minor_unit_scale<>(p_normalized_event->>'minor_unit_scale')::smallint then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='sale_adjustment_identity_conflict',processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,'sale_adjustment_identity_conflict'::text;
        return;
      end if;
    end if;

  elsif v_kind='commission_adjustment' then
    if (p_normalized_event - array[
      'kind','provider_commission_id','provider_adjustment_id','adjustment_type',
      'amount_minor','currency','minor_unit_scale','provider_state','effective_at'
    ]) <> '{}'::jsonb then
      raise exception 'rewardful_commission_adjustment_unknown_fields';
    end if;
    if nullif(p_normalized_event->>'provider_commission_id','') is null
       or nullif(p_normalized_event->>'provider_adjustment_id','') is null
       or p_normalized_event->>'adjustment_type' not in ('refund','reversal','correction')
       or (p_normalized_event->>'amount_minor') !~ '^[1-9][0-9]{0,17}$'
       or (p_normalized_event->>'currency') !~ '^[A-Z]{3}$'
       or (p_normalized_event->>'minor_unit_scale') !~ '^[0-6]$' then
      raise exception 'rewardful_commission_adjustment_invalid_fields';
    end if;

    select * into v_commission from private.affiliate_provider_commissions c
    where c.provider_id=v_provider
      and c.provider_commission_id=p_normalized_event->>'provider_commission_id'
    for key share;
    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='commission_mapping_missing',processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,'commission_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_commission_adjustments(
      commission_id,provider_id,provider_adjustment_id,adjustment_type,amount_minor,
      currency,minor_unit_scale,provider_state,source_event_id,effective_at
    ) values (
      v_commission.id,v_provider,p_normalized_event->>'provider_adjustment_id',
      p_normalized_event->>'adjustment_type',(p_normalized_event->>'amount_minor')::bigint,
      p_normalized_event->>'currency',(p_normalized_event->>'minor_unit_scale')::smallint,
      p_normalized_event->>'provider_state',p_provider_event_id,
      nullif(p_normalized_event->>'effective_at','')::timestamptz
    ) on conflict(provider_id,provider_adjustment_id) do nothing
    returning id into v_adjustment_id;

    if v_adjustment_id is null then
      select * into v_existing_commission_adjustment
      from private.affiliate_commission_adjustments a
      where a.provider_id=v_provider
        and a.provider_adjustment_id=p_normalized_event->>'provider_adjustment_id'
      for key share;
      if v_existing_commission_adjustment.commission_id<>v_commission.id
         or v_existing_commission_adjustment.adjustment_type<>p_normalized_event->>'adjustment_type'
         or v_existing_commission_adjustment.amount_minor<>(p_normalized_event->>'amount_minor')::bigint
         or v_existing_commission_adjustment.currency<>p_normalized_event->>'currency'
         or v_existing_commission_adjustment.minor_unit_scale<>(p_normalized_event->>'minor_unit_scale')::smallint then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='commission_adjustment_identity_conflict',processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,'commission_adjustment_identity_conflict'::text;
        return;
      end if;
    end if;
  end if;

  update private.affiliate_provider_event_receipts_v2
  set processing_state='processed',outcome_code='applied',processed_at=now()
  where id=v_receipt_id;

  return query select 'processed'::text,v_receipt_id,'applied'::text;
end
$$;

revoke all on function private.ingest_rewardful_event_v1(text,text,text,bytea,jsonb)
  from public,anon,authenticated;
grant execute on function private.ingest_rewardful_event_v1(text,text,text,bytea,jsonb)
  to service_role;

       or nullif(p_normalized_event->>'provider_state','') is null then
      raise exception 'rewardful_sale_invalid_financial_fields';
    end if;

    v_amount := (p_normalized_event->>'amount_minor')::bigint;
    v_currency := p_normalized_event->>'currency';
    v_scale := (p_normalized_event->>'minor_unit_scale')::smallint;

    select * into v_attribution
    from private.affiliate_provider_referral_attributions a
    where a.provider_id=v_provider
      and a.provider_referral_id=p_normalized_event->>'provider_referral_id'
      and a.verification_state='verified'
    for key share;

    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='verified_referral_mapping_missing',
          processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,
        'verified_referral_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_provider_sales(
      provider_id,provider_sale_id,referral_attribution_id,click_id,
      workspace_id,direction_id,amount_minor,currency,minor_unit_scale,
      provider_state,occurred_at,provider_updated_at
    ) values (
      v_provider,p_normalized_event->>'provider_sale_id',v_attribution.id,
      v_attribution.click_id,v_attribution.workspace_id,v_attribution.direction_id,
      v_amount,v_currency,v_scale,p_normalized_event->>'provider_state',
      nullif(p_normalized_event->>'occurred_at','')::timestamptz,
      nullif(p_normalized_event->>'provider_updated_at','')::timestamptz
    )
    on conflict(provider_id,provider_sale_id) do nothing
    returning id into v_sale_id;

    if v_sale_id is null then
      select * into v_sale from private.affiliate_provider_sales s
      where s.provider_id=v_provider
        and s.provider_sale_id=p_normalized_event->>'provider_sale_id'
      for update;
      if v_sale.amount_minor<>v_amount or v_sale.currency<>v_currency
         or v_sale.minor_unit_scale<>v_scale
         or v_sale.referral_attribution_id<>v_attribution.id then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='sale_financial_basis_or_attribution_conflict',
            processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,
          'sale_financial_basis_or_attribution_conflict'::text;
        return;
      end if;
      v_sale_id:=v_sale.id;
    end if;

    for v_item in select value from jsonb_array_elements(
      coalesce(p_normalized_event->'commissions','[]'::jsonb)
    )
    loop
      v_count:=v_count+1;
      if jsonb_typeof(v_item)<>'object'
         or (v_item - array['provider_commission_id','amount_minor','currency',
                           'minor_unit_scale','provider_state'])<>'{}'::jsonb
         or nullif(v_item->>'provider_commission_id','') is null
         or length(v_item->>'provider_commission_id')>180
         or (v_item->>'amount_minor') !~ '^[0-9]{1,18}$'
         or (v_item->>'minor_unit_scale') !~ '^[0-6]$'
         or (v_item->>'currency') !~ '^[A-Z]{3}$'
         or nullif(v_item->>'provider_state','') is null then
        raise exception 'rewardful_commission_invalid_normalized_fields';
      end if;

      insert into private.affiliate_provider_commissions(
        sale_id,provider_id,provider_commission_id,amount_minor,currency,
        minor_unit_scale,provider_state
      ) values (
        v_sale_id,v_provider,v_item->>'provider_commission_id',
        (v_item->>'amount_minor')::bigint,v_item->>'currency',
        (v_item->>'minor_unit_scale')::smallint,v_item->>'provider_state'
      ) on conflict(provider_id,provider_commission_id) do nothing
      returning id into v_commission_id;

      if v_commission_id is null then
        select * into v_commission from private.affiliate_provider_commissions c
        where c.provider_id=v_provider
          and c.provider_commission_id=v_item->>'provider_commission_id'
        for update;
        if v_commission.sale_id<>v_sale_id
           or v_commission.amount_minor<>(v_item->>'amount_minor')::bigint
           or v_commission.currency<>v_item->>'currency'
           or v_commission.minor_unit_scale<>(v_item->>'minor_unit_scale')::smallint then
          raise exception 'rewardful_commission_financial_basis_conflict';
        end if;
      end if;
    end loop;

  elsif v_kind='sale_adjustment' then
    if (p_normalized_event - array[
      'kind','provider_sale_id','provider_adjustment_id','adjustment_type',
      'amount_minor','currency','minor_unit_scale','effective_at'
    ]) <> '{}'::jsonb then
      raise exception 'rewardful_sale_adjustment_unknown_fields';
    end if;
    if nullif(p_normalized_event->>'provider_sale_id','') is null
       or nullif(p_normalized_event->>'provider_adjustment_id','') is null
       or p_normalized_event->>'adjustment_type' not in ('refund','reversal','correction')
       or (p_normalized_event->>'amount_minor') !~ '^[1-9][0-9]{0,17}$'
       or (p_normalized_event->>'currency') !~ '^[A-Z]{3}$'
       or (p_normalized_event->>'minor_unit_scale') !~ '^[0-6]$' then
      raise exception 'rewardful_sale_adjustment_invalid_fields';
    end if;

    select * into v_sale from private.affiliate_provider_sales s
    where s.provider_id=v_provider and s.provider_sale_id=p_normalized_event->>'provider_sale_id'
    for key share;
    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='sale_mapping_missing',processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,'sale_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_sale_adjustments(
      sale_id,provider_id,provider_adjustment_id,adjustment_type,amount_minor,
      currency,minor_unit_scale,source_event_id,effective_at
    ) values (
      v_sale.id,v_provider,p_normalized_event->>'provider_adjustment_id',
      p_normalized_event->>'adjustment_type',(p_normalized_event->>'amount_minor')::bigint,
      p_normalized_event->>'currency',(p_normalized_event->>'minor_unit_scale')::smallint,
      p_provider_event_id,nullif(p_normalized_event->>'effective_at','')::timestamptz
    ) on conflict(provider_id,provider_adjustment_id) do nothing
    returning id into v_adjustment_id;

    if v_adjustment_id is null then
      select * into v_existing_sale_adjustment
      from private.affiliate_sale_adjustments a
      where a.provider_id=v_provider
        and a.provider_adjustment_id=p_normalized_event->>'provider_adjustment_id'
      for key share;
      if v_existing_sale_adjustment.sale_id<>v_sale.id
         or v_existing_sale_adjustment.adjustment_type<>p_normalized_event->>'adjustment_type'
         or v_existing_sale_adjustment.amount_minor<>(p_normalized_event->>'amount_minor')::bigint
         or v_existing_sale_adjustment.currency<>p_normalized_event->>'currency'
         or v_existing_sale_adjustment.minor_unit_scale<>(p_normalized_event->>'minor_unit_scale')::smallint then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='sale_adjustment_identity_conflict',processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,'sale_adjustment_identity_conflict'::text;
        return;
      end if;
    end if;

  elsif v_kind='commission_adjustment' then
    if (p_normalized_event - array[
      'kind','provider_commission_id','provider_adjustment_id','adjustment_type',
      'amount_minor','currency','minor_unit_scale','provider_state','effective_at'
    ]) <> '{}'::jsonb then
      raise exception 'rewardful_commission_adjustment_unknown_fields';
    end if;
    if nullif(p_normalized_event->>'provider_commission_id','') is null
       or nullif(p_normalized_event->>'provider_adjustment_id','') is null
       or p_normalized_event->>'adjustment_type' not in ('refund','reversal','correction')
       or (p_normalized_event->>'amount_minor') !~ '^[1-9][0-9]{0,17}$'
       or (p_normalized_event->>'currency') !~ '^[A-Z]{3}$'
       or (p_normalized_event->>'minor_unit_scale') !~ '^[0-6]$' then
      raise exception 'rewardful_commission_adjustment_invalid_fields';
    end if;

    select * into v_commission from private.affiliate_provider_commissions c
    where c.provider_id=v_provider
      and c.provider_commission_id=p_normalized_event->>'provider_commission_id'
    for key share;
    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='commission_mapping_missing',processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,'commission_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_commission_adjustments(
      commission_id,provider_id,provider_adjustment_id,adjustment_type,amount_minor,
      currency,minor_unit_scale,provider_state,source_event_id,effective_at
    ) values (
      v_commission.id,v_provider,p_normalized_event->>'provider_adjustment_id',
      p_normalized_event->>'adjustment_type',(p_normalized_event->>'amount_minor')::bigint,
      p_normalized_event->>'currency',(p_normalized_event->>'minor_unit_scale')::smallint,
      p_normalized_event->>'provider_state',p_provider_event_id,
      nullif(p_normalized_event->>'effective_at','')::timestamptz
    ) on conflict(provider_id,provider_adjustment_id) do nothing
    returning id into v_adjustment_id;

    if v_adjustment_id is null then
      select * into v_existing_commission_adjustment
      from private.affiliate_commission_adjustments a
      where a.provider_id=v_provider
        and a.provider_adjustment_id=p_normalized_event->>'provider_adjustment_id'
      for key share;
      if v_existing_commission_adjustment.commission_id<>v_commission.id
         or v_existing_commission_adjustment.adjustment_type<>p_normalized_event->>'adjustment_type'
         or v_existing_commission_adjustment.amount_minor<>(p_normalized_event->>'amount_minor')::bigint
         or v_existing_commission_adjustment.currency<>p_normalized_event->>'currency'
         or v_existing_commission_adjustment.minor_unit_scale<>(p_normalized_event->>'minor_unit_scale')::smallint then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='commission_adjustment_identity_conflict',processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,'commission_adjustment_identity_conflict'::text;
        return;
      end if;
    end if;
  end if;

  update private.affiliate_provider_event_receipts_v2
  set processing_state='processed',outcome_code='applied',processed_at=now()
  where id=v_receipt_id;

  return query select 'processed'::text,v_receipt_id,'applied'::text;
end
$$;

revoke all on function private.ingest_rewardful_event_v1(text,text,text,bytea,jsonb)
  from public,anon,authenticated;
grant execute on function private.ingest_rewardful_event_v1(text,text,text,bytea,jsonb)
  to service_role;

         or nullif(v_item->>'provider_state','') is null then
        raise exception 'rewardful_commission_invalid_normalized_fields';
      end if;

      insert into private.affiliate_provider_commissions(
        sale_id,provider_id,provider_commission_id,amount_minor,currency,
        minor_unit_scale,provider_state
      ) values (
        v_sale_id,v_provider,v_item->>'provider_commission_id',
        (v_item->>'amount_minor')::bigint,v_item->>'currency',
        (v_item->>'minor_unit_scale')::smallint,v_item->>'provider_state'
      ) on conflict(provider_id,provider_commission_id) do nothing
      returning id into v_commission_id;

      if v_commission_id is null then
        select * into v_commission from private.affiliate_provider_commissions c
        where c.provider_id=v_provider
          and c.provider_commission_id=v_item->>'provider_commission_id'
        for update;
        if v_commission.sale_id<>v_sale_id
           or v_commission.amount_minor<>(v_item->>'amount_minor')::bigint
           or v_commission.currency<>v_item->>'currency'
           or v_commission.minor_unit_scale<>(v_item->>'minor_unit_scale')::smallint then
          raise exception 'rewardful_commission_financial_basis_conflict';
        end if;
      end if;
    end loop;

  elsif v_kind='sale_adjustment' then
    if (p_normalized_event - array[
      'kind','provider_sale_id','provider_adjustment_id','adjustment_type',
      'amount_minor','currency','minor_unit_scale','effective_at'
    ]) <> '{}'::jsonb then
      raise exception 'rewardful_sale_adjustment_unknown_fields';
    end if;
    if nullif(p_normalized_event->>'provider_sale_id','') is null
       or nullif(p_normalized_event->>'provider_adjustment_id','') is null
       or p_normalized_event->>'adjustment_type' not in ('refund','reversal','correction')
       or (p_normalized_event->>'amount_minor') !~ '^[1-9][0-9]{0,17}$'
       or (p_normalized_event->>'currency') !~ '^[A-Z]{3}$'
       or (p_normalized_event->>'minor_unit_scale') !~ '^[0-6]$' then
      raise exception 'rewardful_sale_adjustment_invalid_fields';
    end if;

    select * into v_sale from private.affiliate_provider_sales s
    where s.provider_id=v_provider and s.provider_sale_id=p_normalized_event->>'provider_sale_id'
    for key share;
    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='sale_mapping_missing',processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,'sale_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_sale_adjustments(
      sale_id,provider_id,provider_adjustment_id,adjustment_type,amount_minor,
      currency,minor_unit_scale,source_event_id,effective_at
    ) values (
      v_sale.id,v_provider,p_normalized_event->>'provider_adjustment_id',
      p_normalized_event->>'adjustment_type',(p_normalized_event->>'amount_minor')::bigint,
      p_normalized_event->>'currency',(p_normalized_event->>'minor_unit_scale')::smallint,
      p_provider_event_id,nullif(p_normalized_event->>'effective_at','')::timestamptz
    ) on conflict(provider_id,provider_adjustment_id) do nothing
    returning id into v_adjustment_id;

    if v_adjustment_id is null then
      select * into v_existing_sale_adjustment
      from private.affiliate_sale_adjustments a
      where a.provider_id=v_provider
        and a.provider_adjustment_id=p_normalized_event->>'provider_adjustment_id'
      for key share;
      if v_existing_sale_adjustment.sale_id<>v_sale.id
         or v_existing_sale_adjustment.adjustment_type<>p_normalized_event->>'adjustment_type'
         or v_existing_sale_adjustment.amount_minor<>(p_normalized_event->>'amount_minor')::bigint
         or v_existing_sale_adjustment.currency<>p_normalized_event->>'currency'
         or v_existing_sale_adjustment.minor_unit_scale<>(p_normalized_event->>'minor_unit_scale')::smallint then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='sale_adjustment_identity_conflict',processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,'sale_adjustment_identity_conflict'::text;
        return;
      end if;
    end if;

  elsif v_kind='commission_adjustment' then
    if (p_normalized_event - array[
      'kind','provider_commission_id','provider_adjustment_id','adjustment_type',
      'amount_minor','currency','minor_unit_scale','provider_state','effective_at'
    ]) <> '{}'::jsonb then
      raise exception 'rewardful_commission_adjustment_unknown_fields';
    end if;
    if nullif(p_normalized_event->>'provider_commission_id','') is null
       or nullif(p_normalized_event->>'provider_adjustment_id','') is null
       or p_normalized_event->>'adjustment_type' not in ('refund','reversal','correction')
       or (p_normalized_event->>'amount_minor') !~ '^[1-9][0-9]{0,17}$'
       or (p_normalized_event->>'currency') !~ '^[A-Z]{3}$'
       or (p_normalized_event->>'minor_unit_scale') !~ '^[0-6]$' then
      raise exception 'rewardful_commission_adjustment_invalid_fields';
    end if;

    select * into v_commission from private.affiliate_provider_commissions c
    where c.provider_id=v_provider
      and c.provider_commission_id=p_normalized_event->>'provider_commission_id'
    for key share;
    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='commission_mapping_missing',processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,'commission_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_commission_adjustments(
      commission_id,provider_id,provider_adjustment_id,adjustment_type,amount_minor,
      currency,minor_unit_scale,provider_state,source_event_id,effective_at
    ) values (
      v_commission.id,v_provider,p_normalized_event->>'provider_adjustment_id',
      p_normalized_event->>'adjustment_type',(p_normalized_event->>'amount_minor')::bigint,
      p_normalized_event->>'currency',(p_normalized_event->>'minor_unit_scale')::smallint,
      p_normalized_event->>'provider_state',p_provider_event_id,
      nullif(p_normalized_event->>'effective_at','')::timestamptz
    ) on conflict(provider_id,provider_adjustment_id) do nothing
    returning id into v_adjustment_id;

    if v_adjustment_id is null then
      select * into v_existing_commission_adjustment
      from private.affiliate_commission_adjustments a
      where a.provider_id=v_provider
        and a.provider_adjustment_id=p_normalized_event->>'provider_adjustment_id'
      for key share;
      if v_existing_commission_adjustment.commission_id<>v_commission.id
         or v_existing_commission_adjustment.adjustment_type<>p_normalized_event->>'adjustment_type'
         or v_existing_commission_adjustment.amount_minor<>(p_normalized_event->>'amount_minor')::bigint
         or v_existing_commission_adjustment.currency<>p_normalized_event->>'currency'
         or v_existing_commission_adjustment.minor_unit_scale<>(p_normalized_event->>'minor_unit_scale')::smallint then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='commission_adjustment_identity_conflict',processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,'commission_adjustment_identity_conflict'::text;
        return;
      end if;
    end if;
  end if;

  update private.affiliate_provider_event_receipts_v2
  set processing_state='processed',outcome_code='applied',processed_at=now()
  where id=v_receipt_id;

  return query select 'processed'::text,v_receipt_id,'applied'::text;
end
$$;

revoke all on function private.ingest_rewardful_event_v1(text,text,text,bytea,jsonb)
  from public,anon,authenticated;
grant execute on function private.ingest_rewardful_event_v1(text,text,text,bytea,jsonb)
  to service_role;

       or p_normalized_event->>'minor_unit_scale' is null
       or (p_normalized_event->>'minor_unit_scale') !~ '^[0-6]
      raise exception 'rewardful_sale_invalid_financial_fields';
    end if;

    v_amount := (p_normalized_event->>'amount_minor')::bigint;
    v_currency := p_normalized_event->>'currency';
    v_scale := (p_normalized_event->>'minor_unit_scale')::smallint;

    select * into v_attribution
    from private.affiliate_provider_referral_attributions a
    where a.provider_id=v_provider
      and a.provider_referral_id=p_normalized_event->>'provider_referral_id'
      and a.verification_state='verified'
    for key share;

    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='verified_referral_mapping_missing',
          processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,
        'verified_referral_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_provider_sales(
      provider_id,provider_sale_id,referral_attribution_id,click_id,
      workspace_id,direction_id,amount_minor,currency,minor_unit_scale,
      provider_state,occurred_at,provider_updated_at
    ) values (
      v_provider,p_normalized_event->>'provider_sale_id',v_attribution.id,
      v_attribution.click_id,v_attribution.workspace_id,v_attribution.direction_id,
      v_amount,v_currency,v_scale,p_normalized_event->>'provider_state',
      nullif(p_normalized_event->>'occurred_at','')::timestamptz,
      nullif(p_normalized_event->>'provider_updated_at','')::timestamptz
    )
    on conflict(provider_id,provider_sale_id) do nothing
    returning id into v_sale_id;

    if v_sale_id is null then
      select * into v_sale from private.affiliate_provider_sales s
      where s.provider_id=v_provider
        and s.provider_sale_id=p_normalized_event->>'provider_sale_id'
      for update;
      if v_sale.amount_minor<>v_amount or v_sale.currency<>v_currency
         or v_sale.minor_unit_scale<>v_scale
         or v_sale.referral_attribution_id<>v_attribution.id then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='sale_financial_basis_or_attribution_conflict',
            processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,
          'sale_financial_basis_or_attribution_conflict'::text;
        return;
      end if;
      v_sale_id:=v_sale.id;
    end if;

    for v_item in select value from jsonb_array_elements(
      coalesce(p_normalized_event->'commissions','[]'::jsonb)
    )
    loop
      v_count:=v_count+1;
      if jsonb_typeof(v_item)<>'object'
         or (v_item - array['provider_commission_id','amount_minor','currency',
                           'minor_unit_scale','provider_state'])<>'{}'::jsonb
         or nullif(v_item->>'provider_commission_id','') is null
         or length(v_item->>'provider_commission_id')>180
         or (v_item->>'amount_minor') !~ '^[0-9]{1,18}$'
         or (v_item->>'minor_unit_scale') !~ '^[0-6]$'
         or (v_item->>'currency') !~ '^[A-Z]{3}$'
         or nullif(v_item->>'provider_state','') is null then
        raise exception 'rewardful_commission_invalid_normalized_fields';
      end if;

      insert into private.affiliate_provider_commissions(
        sale_id,provider_id,provider_commission_id,amount_minor,currency,
        minor_unit_scale,provider_state
      ) values (
        v_sale_id,v_provider,v_item->>'provider_commission_id',
        (v_item->>'amount_minor')::bigint,v_item->>'currency',
        (v_item->>'minor_unit_scale')::smallint,v_item->>'provider_state'
      ) on conflict(provider_id,provider_commission_id) do nothing
      returning id into v_commission_id;

      if v_commission_id is null then
        select * into v_commission from private.affiliate_provider_commissions c
        where c.provider_id=v_provider
          and c.provider_commission_id=v_item->>'provider_commission_id'
        for update;
        if v_commission.sale_id<>v_sale_id
           or v_commission.amount_minor<>(v_item->>'amount_minor')::bigint
           or v_commission.currency<>v_item->>'currency'
           or v_commission.minor_unit_scale<>(v_item->>'minor_unit_scale')::smallint then
          raise exception 'rewardful_commission_financial_basis_conflict';
        end if;
      end if;
    end loop;

  elsif v_kind='sale_adjustment' then
    if (p_normalized_event - array[
      'kind','provider_sale_id','provider_adjustment_id','adjustment_type',
      'amount_minor','currency','minor_unit_scale','effective_at'
    ]) <> '{}'::jsonb then
      raise exception 'rewardful_sale_adjustment_unknown_fields';
    end if;
    if nullif(p_normalized_event->>'provider_sale_id','') is null
       or nullif(p_normalized_event->>'provider_adjustment_id','') is null
       or p_normalized_event->>'adjustment_type' not in ('refund','reversal','correction')
       or (p_normalized_event->>'amount_minor') !~ '^[1-9][0-9]{0,17}$'
       or (p_normalized_event->>'currency') !~ '^[A-Z]{3}$'
       or (p_normalized_event->>'minor_unit_scale') !~ '^[0-6]$' then
      raise exception 'rewardful_sale_adjustment_invalid_fields';
    end if;

    select * into v_sale from private.affiliate_provider_sales s
    where s.provider_id=v_provider and s.provider_sale_id=p_normalized_event->>'provider_sale_id'
    for key share;
    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='sale_mapping_missing',processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,'sale_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_sale_adjustments(
      sale_id,provider_id,provider_adjustment_id,adjustment_type,amount_minor,
      currency,minor_unit_scale,source_event_id,effective_at
    ) values (
      v_sale.id,v_provider,p_normalized_event->>'provider_adjustment_id',
      p_normalized_event->>'adjustment_type',(p_normalized_event->>'amount_minor')::bigint,
      p_normalized_event->>'currency',(p_normalized_event->>'minor_unit_scale')::smallint,
      p_provider_event_id,nullif(p_normalized_event->>'effective_at','')::timestamptz
    ) on conflict(provider_id,provider_adjustment_id) do nothing
    returning id into v_adjustment_id;

    if v_adjustment_id is null then
      select * into v_existing_sale_adjustment
      from private.affiliate_sale_adjustments a
      where a.provider_id=v_provider
        and a.provider_adjustment_id=p_normalized_event->>'provider_adjustment_id'
      for key share;
      if v_existing_sale_adjustment.sale_id<>v_sale.id
         or v_existing_sale_adjustment.adjustment_type<>p_normalized_event->>'adjustment_type'
         or v_existing_sale_adjustment.amount_minor<>(p_normalized_event->>'amount_minor')::bigint
         or v_existing_sale_adjustment.currency<>p_normalized_event->>'currency'
         or v_existing_sale_adjustment.minor_unit_scale<>(p_normalized_event->>'minor_unit_scale')::smallint then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='sale_adjustment_identity_conflict',processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,'sale_adjustment_identity_conflict'::text;
        return;
      end if;
    end if;

  elsif v_kind='commission_adjustment' then
    if (p_normalized_event - array[
      'kind','provider_commission_id','provider_adjustment_id','adjustment_type',
      'amount_minor','currency','minor_unit_scale','provider_state','effective_at'
    ]) <> '{}'::jsonb then
      raise exception 'rewardful_commission_adjustment_unknown_fields';
    end if;
    if nullif(p_normalized_event->>'provider_commission_id','') is null
       or nullif(p_normalized_event->>'provider_adjustment_id','') is null
       or p_normalized_event->>'adjustment_type' not in ('refund','reversal','correction')
       or (p_normalized_event->>'amount_minor') !~ '^[1-9][0-9]{0,17}$'
       or (p_normalized_event->>'currency') !~ '^[A-Z]{3}$'
       or (p_normalized_event->>'minor_unit_scale') !~ '^[0-6]$' then
      raise exception 'rewardful_commission_adjustment_invalid_fields';
    end if;

    select * into v_commission from private.affiliate_provider_commissions c
    where c.provider_id=v_provider
      and c.provider_commission_id=p_normalized_event->>'provider_commission_id'
    for key share;
    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='commission_mapping_missing',processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,'commission_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_commission_adjustments(
      commission_id,provider_id,provider_adjustment_id,adjustment_type,amount_minor,
      currency,minor_unit_scale,provider_state,source_event_id,effective_at
    ) values (
      v_commission.id,v_provider,p_normalized_event->>'provider_adjustment_id',
      p_normalized_event->>'adjustment_type',(p_normalized_event->>'amount_minor')::bigint,
      p_normalized_event->>'currency',(p_normalized_event->>'minor_unit_scale')::smallint,
      p_normalized_event->>'provider_state',p_provider_event_id,
      nullif(p_normalized_event->>'effective_at','')::timestamptz
    ) on conflict(provider_id,provider_adjustment_id) do nothing
    returning id into v_adjustment_id;

    if v_adjustment_id is null then
      select * into v_existing_commission_adjustment
      from private.affiliate_commission_adjustments a
      where a.provider_id=v_provider
        and a.provider_adjustment_id=p_normalized_event->>'provider_adjustment_id'
      for key share;
      if v_existing_commission_adjustment.commission_id<>v_commission.id
         or v_existing_commission_adjustment.adjustment_type<>p_normalized_event->>'adjustment_type'
         or v_existing_commission_adjustment.amount_minor<>(p_normalized_event->>'amount_minor')::bigint
         or v_existing_commission_adjustment.currency<>p_normalized_event->>'currency'
         or v_existing_commission_adjustment.minor_unit_scale<>(p_normalized_event->>'minor_unit_scale')::smallint then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='commission_adjustment_identity_conflict',processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,'commission_adjustment_identity_conflict'::text;
        return;
      end if;
    end if;
  end if;

  update private.affiliate_provider_event_receipts_v2
  set processing_state='processed',outcome_code='applied',processed_at=now()
  where id=v_receipt_id;

  return query select 'processed'::text,v_receipt_id,'applied'::text;
end
$$;

revoke all on function private.ingest_rewardful_event_v1(text,text,text,bytea,jsonb)
  from public,anon,authenticated;
grant execute on function private.ingest_rewardful_event_v1(text,text,text,bytea,jsonb)
  to service_role;

       or p_normalized_event->>'currency' is null
       or (p_normalized_event->>'currency') !~ '^[A-Z]{3}
      raise exception 'rewardful_sale_invalid_financial_fields';
    end if;

    v_amount := (p_normalized_event->>'amount_minor')::bigint;
    v_currency := p_normalized_event->>'currency';
    v_scale := (p_normalized_event->>'minor_unit_scale')::smallint;

    select * into v_attribution
    from private.affiliate_provider_referral_attributions a
    where a.provider_id=v_provider
      and a.provider_referral_id=p_normalized_event->>'provider_referral_id'
      and a.verification_state='verified'
    for key share;

    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='verified_referral_mapping_missing',
          processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,
        'verified_referral_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_provider_sales(
      provider_id,provider_sale_id,referral_attribution_id,click_id,
      workspace_id,direction_id,amount_minor,currency,minor_unit_scale,
      provider_state,occurred_at,provider_updated_at
    ) values (
      v_provider,p_normalized_event->>'provider_sale_id',v_attribution.id,
      v_attribution.click_id,v_attribution.workspace_id,v_attribution.direction_id,
      v_amount,v_currency,v_scale,p_normalized_event->>'provider_state',
      nullif(p_normalized_event->>'occurred_at','')::timestamptz,
      nullif(p_normalized_event->>'provider_updated_at','')::timestamptz
    )
    on conflict(provider_id,provider_sale_id) do nothing
    returning id into v_sale_id;

    if v_sale_id is null then
      select * into v_sale from private.affiliate_provider_sales s
      where s.provider_id=v_provider
        and s.provider_sale_id=p_normalized_event->>'provider_sale_id'
      for update;
      if v_sale.amount_minor<>v_amount or v_sale.currency<>v_currency
         or v_sale.minor_unit_scale<>v_scale
         or v_sale.referral_attribution_id<>v_attribution.id then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='sale_financial_basis_or_attribution_conflict',
            processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,
          'sale_financial_basis_or_attribution_conflict'::text;
        return;
      end if;
      v_sale_id:=v_sale.id;
    end if;

    for v_item in select value from jsonb_array_elements(
      coalesce(p_normalized_event->'commissions','[]'::jsonb)
    )
    loop
      v_count:=v_count+1;
      if jsonb_typeof(v_item)<>'object'
         or (v_item - array['provider_commission_id','amount_minor','currency',
                           'minor_unit_scale','provider_state'])<>'{}'::jsonb
         or nullif(v_item->>'provider_commission_id','') is null
         or length(v_item->>'provider_commission_id')>180
         or (v_item->>'amount_minor') !~ '^[0-9]{1,18}$'
         or (v_item->>'minor_unit_scale') !~ '^[0-6]$'
         or (v_item->>'currency') !~ '^[A-Z]{3}$'
         or nullif(v_item->>'provider_state','') is null then
        raise exception 'rewardful_commission_invalid_normalized_fields';
      end if;

      insert into private.affiliate_provider_commissions(
        sale_id,provider_id,provider_commission_id,amount_minor,currency,
        minor_unit_scale,provider_state
      ) values (
        v_sale_id,v_provider,v_item->>'provider_commission_id',
        (v_item->>'amount_minor')::bigint,v_item->>'currency',
        (v_item->>'minor_unit_scale')::smallint,v_item->>'provider_state'
      ) on conflict(provider_id,provider_commission_id) do nothing
      returning id into v_commission_id;

      if v_commission_id is null then
        select * into v_commission from private.affiliate_provider_commissions c
        where c.provider_id=v_provider
          and c.provider_commission_id=v_item->>'provider_commission_id'
        for update;
        if v_commission.sale_id<>v_sale_id
           or v_commission.amount_minor<>(v_item->>'amount_minor')::bigint
           or v_commission.currency<>v_item->>'currency'
           or v_commission.minor_unit_scale<>(v_item->>'minor_unit_scale')::smallint then
          raise exception 'rewardful_commission_financial_basis_conflict';
        end if;
      end if;
    end loop;

  elsif v_kind='sale_adjustment' then
    if (p_normalized_event - array[
      'kind','provider_sale_id','provider_adjustment_id','adjustment_type',
      'amount_minor','currency','minor_unit_scale','effective_at'
    ]) <> '{}'::jsonb then
      raise exception 'rewardful_sale_adjustment_unknown_fields';
    end if;
    if nullif(p_normalized_event->>'provider_sale_id','') is null
       or nullif(p_normalized_event->>'provider_adjustment_id','') is null
       or p_normalized_event->>'adjustment_type' not in ('refund','reversal','correction')
       or (p_normalized_event->>'amount_minor') !~ '^[1-9][0-9]{0,17}$'
       or (p_normalized_event->>'currency') !~ '^[A-Z]{3}$'
       or (p_normalized_event->>'minor_unit_scale') !~ '^[0-6]$' then
      raise exception 'rewardful_sale_adjustment_invalid_fields';
    end if;

    select * into v_sale from private.affiliate_provider_sales s
    where s.provider_id=v_provider and s.provider_sale_id=p_normalized_event->>'provider_sale_id'
    for key share;
    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='sale_mapping_missing',processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,'sale_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_sale_adjustments(
      sale_id,provider_id,provider_adjustment_id,adjustment_type,amount_minor,
      currency,minor_unit_scale,source_event_id,effective_at
    ) values (
      v_sale.id,v_provider,p_normalized_event->>'provider_adjustment_id',
      p_normalized_event->>'adjustment_type',(p_normalized_event->>'amount_minor')::bigint,
      p_normalized_event->>'currency',(p_normalized_event->>'minor_unit_scale')::smallint,
      p_provider_event_id,nullif(p_normalized_event->>'effective_at','')::timestamptz
    ) on conflict(provider_id,provider_adjustment_id) do nothing
    returning id into v_adjustment_id;

    if v_adjustment_id is null then
      select * into v_existing_sale_adjustment
      from private.affiliate_sale_adjustments a
      where a.provider_id=v_provider
        and a.provider_adjustment_id=p_normalized_event->>'provider_adjustment_id'
      for key share;
      if v_existing_sale_adjustment.sale_id<>v_sale.id
         or v_existing_sale_adjustment.adjustment_type<>p_normalized_event->>'adjustment_type'
         or v_existing_sale_adjustment.amount_minor<>(p_normalized_event->>'amount_minor')::bigint
         or v_existing_sale_adjustment.currency<>p_normalized_event->>'currency'
         or v_existing_sale_adjustment.minor_unit_scale<>(p_normalized_event->>'minor_unit_scale')::smallint then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='sale_adjustment_identity_conflict',processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,'sale_adjustment_identity_conflict'::text;
        return;
      end if;
    end if;

  elsif v_kind='commission_adjustment' then
    if (p_normalized_event - array[
      'kind','provider_commission_id','provider_adjustment_id','adjustment_type',
      'amount_minor','currency','minor_unit_scale','provider_state','effective_at'
    ]) <> '{}'::jsonb then
      raise exception 'rewardful_commission_adjustment_unknown_fields';
    end if;
    if nullif(p_normalized_event->>'provider_commission_id','') is null
       or nullif(p_normalized_event->>'provider_adjustment_id','') is null
       or p_normalized_event->>'adjustment_type' not in ('refund','reversal','correction')
       or (p_normalized_event->>'amount_minor') !~ '^[1-9][0-9]{0,17}$'
       or (p_normalized_event->>'currency') !~ '^[A-Z]{3}$'
       or (p_normalized_event->>'minor_unit_scale') !~ '^[0-6]$' then
      raise exception 'rewardful_commission_adjustment_invalid_fields';
    end if;

    select * into v_commission from private.affiliate_provider_commissions c
    where c.provider_id=v_provider
      and c.provider_commission_id=p_normalized_event->>'provider_commission_id'
    for key share;
    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='commission_mapping_missing',processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,'commission_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_commission_adjustments(
      commission_id,provider_id,provider_adjustment_id,adjustment_type,amount_minor,
      currency,minor_unit_scale,provider_state,source_event_id,effective_at
    ) values (
      v_commission.id,v_provider,p_normalized_event->>'provider_adjustment_id',
      p_normalized_event->>'adjustment_type',(p_normalized_event->>'amount_minor')::bigint,
      p_normalized_event->>'currency',(p_normalized_event->>'minor_unit_scale')::smallint,
      p_normalized_event->>'provider_state',p_provider_event_id,
      nullif(p_normalized_event->>'effective_at','')::timestamptz
    ) on conflict(provider_id,provider_adjustment_id) do nothing
    returning id into v_adjustment_id;

    if v_adjustment_id is null then
      select * into v_existing_commission_adjustment
      from private.affiliate_commission_adjustments a
      where a.provider_id=v_provider
        and a.provider_adjustment_id=p_normalized_event->>'provider_adjustment_id'
      for key share;
      if v_existing_commission_adjustment.commission_id<>v_commission.id
         or v_existing_commission_adjustment.adjustment_type<>p_normalized_event->>'adjustment_type'
         or v_existing_commission_adjustment.amount_minor<>(p_normalized_event->>'amount_minor')::bigint
         or v_existing_commission_adjustment.currency<>p_normalized_event->>'currency'
         or v_existing_commission_adjustment.minor_unit_scale<>(p_normalized_event->>'minor_unit_scale')::smallint then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='commission_adjustment_identity_conflict',processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,'commission_adjustment_identity_conflict'::text;
        return;
      end if;
    end if;
  end if;

  update private.affiliate_provider_event_receipts_v2
  set processing_state='processed',outcome_code='applied',processed_at=now()
  where id=v_receipt_id;

  return query select 'processed'::text,v_receipt_id,'applied'::text;
end
$$;

revoke all on function private.ingest_rewardful_event_v1(text,text,text,bytea,jsonb)
  from public,anon,authenticated;
grant execute on function private.ingest_rewardful_event_v1(text,text,text,bytea,jsonb)
  to service_role;

       or nullif(p_normalized_event->>'provider_state','') is null then
      raise exception 'rewardful_sale_invalid_financial_fields';
    end if;

    v_amount := (p_normalized_event->>'amount_minor')::bigint;
    v_currency := p_normalized_event->>'currency';
    v_scale := (p_normalized_event->>'minor_unit_scale')::smallint;

    select * into v_attribution
    from private.affiliate_provider_referral_attributions a
    where a.provider_id=v_provider
      and a.provider_referral_id=p_normalized_event->>'provider_referral_id'
      and a.verification_state='verified'
    for key share;

    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='verified_referral_mapping_missing',
          processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,
        'verified_referral_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_provider_sales(
      provider_id,provider_sale_id,referral_attribution_id,click_id,
      workspace_id,direction_id,amount_minor,currency,minor_unit_scale,
      provider_state,occurred_at,provider_updated_at
    ) values (
      v_provider,p_normalized_event->>'provider_sale_id',v_attribution.id,
      v_attribution.click_id,v_attribution.workspace_id,v_attribution.direction_id,
      v_amount,v_currency,v_scale,p_normalized_event->>'provider_state',
      nullif(p_normalized_event->>'occurred_at','')::timestamptz,
      nullif(p_normalized_event->>'provider_updated_at','')::timestamptz
    )
    on conflict(provider_id,provider_sale_id) do nothing
    returning id into v_sale_id;

    if v_sale_id is null then
      select * into v_sale from private.affiliate_provider_sales s
      where s.provider_id=v_provider
        and s.provider_sale_id=p_normalized_event->>'provider_sale_id'
      for update;
      if v_sale.amount_minor<>v_amount or v_sale.currency<>v_currency
         or v_sale.minor_unit_scale<>v_scale
         or v_sale.referral_attribution_id<>v_attribution.id then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='sale_financial_basis_or_attribution_conflict',
            processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,
          'sale_financial_basis_or_attribution_conflict'::text;
        return;
      end if;
      v_sale_id:=v_sale.id;
    end if;

    for v_item in select value from jsonb_array_elements(
      coalesce(p_normalized_event->'commissions','[]'::jsonb)
    )
    loop
      v_count:=v_count+1;
      if jsonb_typeof(v_item)<>'object'
         or (v_item - array['provider_commission_id','amount_minor','currency',
                           'minor_unit_scale','provider_state'])<>'{}'::jsonb
         or nullif(v_item->>'provider_commission_id','') is null
         or length(v_item->>'provider_commission_id')>180
         or (v_item->>'amount_minor') !~ '^[0-9]{1,18}$'
         or (v_item->>'minor_unit_scale') !~ '^[0-6]$'
         or (v_item->>'currency') !~ '^[A-Z]{3}$'
         or nullif(v_item->>'provider_state','') is null then
        raise exception 'rewardful_commission_invalid_normalized_fields';
      end if;

      insert into private.affiliate_provider_commissions(
        sale_id,provider_id,provider_commission_id,amount_minor,currency,
        minor_unit_scale,provider_state
      ) values (
        v_sale_id,v_provider,v_item->>'provider_commission_id',
        (v_item->>'amount_minor')::bigint,v_item->>'currency',
        (v_item->>'minor_unit_scale')::smallint,v_item->>'provider_state'
      ) on conflict(provider_id,provider_commission_id) do nothing
      returning id into v_commission_id;

      if v_commission_id is null then
        select * into v_commission from private.affiliate_provider_commissions c
        where c.provider_id=v_provider
          and c.provider_commission_id=v_item->>'provider_commission_id'
        for update;
        if v_commission.sale_id<>v_sale_id
           or v_commission.amount_minor<>(v_item->>'amount_minor')::bigint
           or v_commission.currency<>v_item->>'currency'
           or v_commission.minor_unit_scale<>(v_item->>'minor_unit_scale')::smallint then
          raise exception 'rewardful_commission_financial_basis_conflict';
        end if;
      end if;
    end loop;

  elsif v_kind='sale_adjustment' then
    if (p_normalized_event - array[
      'kind','provider_sale_id','provider_adjustment_id','adjustment_type',
      'amount_minor','currency','minor_unit_scale','effective_at'
    ]) <> '{}'::jsonb then
      raise exception 'rewardful_sale_adjustment_unknown_fields';
    end if;
    if nullif(p_normalized_event->>'provider_sale_id','') is null
       or nullif(p_normalized_event->>'provider_adjustment_id','') is null
       or p_normalized_event->>'adjustment_type' not in ('refund','reversal','correction')
       or (p_normalized_event->>'amount_minor') !~ '^[1-9][0-9]{0,17}$'
       or (p_normalized_event->>'currency') !~ '^[A-Z]{3}$'
       or (p_normalized_event->>'minor_unit_scale') !~ '^[0-6]$' then
      raise exception 'rewardful_sale_adjustment_invalid_fields';
    end if;

    select * into v_sale from private.affiliate_provider_sales s
    where s.provider_id=v_provider and s.provider_sale_id=p_normalized_event->>'provider_sale_id'
    for key share;
    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='sale_mapping_missing',processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,'sale_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_sale_adjustments(
      sale_id,provider_id,provider_adjustment_id,adjustment_type,amount_minor,
      currency,minor_unit_scale,source_event_id,effective_at
    ) values (
      v_sale.id,v_provider,p_normalized_event->>'provider_adjustment_id',
      p_normalized_event->>'adjustment_type',(p_normalized_event->>'amount_minor')::bigint,
      p_normalized_event->>'currency',(p_normalized_event->>'minor_unit_scale')::smallint,
      p_provider_event_id,nullif(p_normalized_event->>'effective_at','')::timestamptz
    ) on conflict(provider_id,provider_adjustment_id) do nothing
    returning id into v_adjustment_id;

    if v_adjustment_id is null then
      select * into v_existing_sale_adjustment
      from private.affiliate_sale_adjustments a
      where a.provider_id=v_provider
        and a.provider_adjustment_id=p_normalized_event->>'provider_adjustment_id'
      for key share;
      if v_existing_sale_adjustment.sale_id<>v_sale.id
         or v_existing_sale_adjustment.adjustment_type<>p_normalized_event->>'adjustment_type'
         or v_existing_sale_adjustment.amount_minor<>(p_normalized_event->>'amount_minor')::bigint
         or v_existing_sale_adjustment.currency<>p_normalized_event->>'currency'
         or v_existing_sale_adjustment.minor_unit_scale<>(p_normalized_event->>'minor_unit_scale')::smallint then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='sale_adjustment_identity_conflict',processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,'sale_adjustment_identity_conflict'::text;
        return;
      end if;
    end if;

  elsif v_kind='commission_adjustment' then
    if (p_normalized_event - array[
      'kind','provider_commission_id','provider_adjustment_id','adjustment_type',
      'amount_minor','currency','minor_unit_scale','provider_state','effective_at'
    ]) <> '{}'::jsonb then
      raise exception 'rewardful_commission_adjustment_unknown_fields';
    end if;
    if nullif(p_normalized_event->>'provider_commission_id','') is null
       or nullif(p_normalized_event->>'provider_adjustment_id','') is null
       or p_normalized_event->>'adjustment_type' not in ('refund','reversal','correction')
       or (p_normalized_event->>'amount_minor') !~ '^[1-9][0-9]{0,17}$'
       or (p_normalized_event->>'currency') !~ '^[A-Z]{3}$'
       or (p_normalized_event->>'minor_unit_scale') !~ '^[0-6]$' then
      raise exception 'rewardful_commission_adjustment_invalid_fields';
    end if;

    select * into v_commission from private.affiliate_provider_commissions c
    where c.provider_id=v_provider
      and c.provider_commission_id=p_normalized_event->>'provider_commission_id'
    for key share;
    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='commission_mapping_missing',processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,'commission_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_commission_adjustments(
      commission_id,provider_id,provider_adjustment_id,adjustment_type,amount_minor,
      currency,minor_unit_scale,provider_state,source_event_id,effective_at
    ) values (
      v_commission.id,v_provider,p_normalized_event->>'provider_adjustment_id',
      p_normalized_event->>'adjustment_type',(p_normalized_event->>'amount_minor')::bigint,
      p_normalized_event->>'currency',(p_normalized_event->>'minor_unit_scale')::smallint,
      p_normalized_event->>'provider_state',p_provider_event_id,
      nullif(p_normalized_event->>'effective_at','')::timestamptz
    ) on conflict(provider_id,provider_adjustment_id) do nothing
    returning id into v_adjustment_id;

    if v_adjustment_id is null then
      select * into v_existing_commission_adjustment
      from private.affiliate_commission_adjustments a
      where a.provider_id=v_provider
        and a.provider_adjustment_id=p_normalized_event->>'provider_adjustment_id'
      for key share;
      if v_existing_commission_adjustment.commission_id<>v_commission.id
         or v_existing_commission_adjustment.adjustment_type<>p_normalized_event->>'adjustment_type'
         or v_existing_commission_adjustment.amount_minor<>(p_normalized_event->>'amount_minor')::bigint
         or v_existing_commission_adjustment.currency<>p_normalized_event->>'currency'
         or v_existing_commission_adjustment.minor_unit_scale<>(p_normalized_event->>'minor_unit_scale')::smallint then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='commission_adjustment_identity_conflict',processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,'commission_adjustment_identity_conflict'::text;
        return;
      end if;
    end if;
  end if;

  update private.affiliate_provider_event_receipts_v2
  set processing_state='processed',outcome_code='applied',processed_at=now()
  where id=v_receipt_id;

  return query select 'processed'::text,v_receipt_id,'applied'::text;
end
$$;

revoke all on function private.ingest_rewardful_event_v1(text,text,text,bytea,jsonb)
  from public,anon,authenticated;
grant execute on function private.ingest_rewardful_event_v1(text,text,text,bytea,jsonb)
  to service_role;
 then
      raise exception 'rewardful_sale_adjustment_invalid_fields';
    end if;

    select * into v_sale from private.affiliate_provider_sales s
    where s.provider_id=v_provider and s.provider_sale_id=p_normalized_event->>'provider_sale_id'
    for key share;
    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='sale_mapping_missing',processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,'sale_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_sale_adjustments(
      sale_id,provider_id,provider_adjustment_id,adjustment_type,amount_minor,
      currency,minor_unit_scale,source_event_id,effective_at
    ) values (
      v_sale.id,v_provider,p_normalized_event->>'provider_adjustment_id',
      p_normalized_event->>'adjustment_type',(p_normalized_event->>'amount_minor')::bigint,
      p_normalized_event->>'currency',(p_normalized_event->>'minor_unit_scale')::smallint,
      p_provider_event_id,nullif(p_normalized_event->>'effective_at','')::timestamptz
    ) on conflict(provider_id,provider_adjustment_id) do nothing
    returning id into v_adjustment_id;

    if v_adjustment_id is null then
      select * into v_existing_sale_adjustment
      from private.affiliate_sale_adjustments a
      where a.provider_id=v_provider
        and a.provider_adjustment_id=p_normalized_event->>'provider_adjustment_id'
      for key share;
      if v_existing_sale_adjustment.sale_id<>v_sale.id
         or v_existing_sale_adjustment.adjustment_type<>p_normalized_event->>'adjustment_type'
         or v_existing_sale_adjustment.amount_minor<>(p_normalized_event->>'amount_minor')::bigint
         or v_existing_sale_adjustment.currency<>p_normalized_event->>'currency'
         or v_existing_sale_adjustment.minor_unit_scale<>(p_normalized_event->>'minor_unit_scale')::smallint then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='sale_adjustment_identity_conflict',processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,'sale_adjustment_identity_conflict'::text;
        return;
      end if;
    end if;

  elsif v_kind='commission_adjustment' then
    if (p_normalized_event - array[
      'kind','provider_commission_id','provider_adjustment_id','adjustment_type',
      'amount_minor','currency','minor_unit_scale','provider_state','effective_at'
    ]) <> '{}'::jsonb then
      raise exception 'rewardful_commission_adjustment_unknown_fields';
    end if;
    if nullif(p_normalized_event->>'provider_commission_id','') is null
       or nullif(p_normalized_event->>'provider_adjustment_id','') is null
       or p_normalized_event->>'adjustment_type' not in ('refund','reversal','correction')
       or (p_normalized_event->>'amount_minor') !~ '^[1-9][0-9]{0,17}$'
       or (p_normalized_event->>'currency') !~ '^[A-Z]{3}$'
       or (p_normalized_event->>'minor_unit_scale') !~ '^[0-6]$' then
      raise exception 'rewardful_commission_adjustment_invalid_fields';
    end if;

    select * into v_commission from private.affiliate_provider_commissions c
    where c.provider_id=v_provider
      and c.provider_commission_id=p_normalized_event->>'provider_commission_id'
    for key share;
    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='commission_mapping_missing',processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,'commission_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_commission_adjustments(
      commission_id,provider_id,provider_adjustment_id,adjustment_type,amount_minor,
      currency,minor_unit_scale,provider_state,source_event_id,effective_at
    ) values (
      v_commission.id,v_provider,p_normalized_event->>'provider_adjustment_id',
      p_normalized_event->>'adjustment_type',(p_normalized_event->>'amount_minor')::bigint,
      p_normalized_event->>'currency',(p_normalized_event->>'minor_unit_scale')::smallint,
      p_normalized_event->>'provider_state',p_provider_event_id,
      nullif(p_normalized_event->>'effective_at','')::timestamptz
    ) on conflict(provider_id,provider_adjustment_id) do nothing
    returning id into v_adjustment_id;

    if v_adjustment_id is null then
      select * into v_existing_commission_adjustment
      from private.affiliate_commission_adjustments a
      where a.provider_id=v_provider
        and a.provider_adjustment_id=p_normalized_event->>'provider_adjustment_id'
      for key share;
      if v_existing_commission_adjustment.commission_id<>v_commission.id
         or v_existing_commission_adjustment.adjustment_type<>p_normalized_event->>'adjustment_type'
         or v_existing_commission_adjustment.amount_minor<>(p_normalized_event->>'amount_minor')::bigint
         or v_existing_commission_adjustment.currency<>p_normalized_event->>'currency'
         or v_existing_commission_adjustment.minor_unit_scale<>(p_normalized_event->>'minor_unit_scale')::smallint then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='commission_adjustment_identity_conflict',processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,'commission_adjustment_identity_conflict'::text;
        return;
      end if;
    end if;
  end if;

  update private.affiliate_provider_event_receipts_v2
  set processing_state='processed',outcome_code='applied',processed_at=now()
  where id=v_receipt_id;

  return query select 'processed'::text,v_receipt_id,'applied'::text;
end
$$;

revoke all on function private.ingest_rewardful_event_v1(text,text,text,bytea,jsonb)
  from public,anon,authenticated;
grant execute on function private.ingest_rewardful_event_v1(text,text,text,bytea,jsonb)
  to service_role;

       or p_normalized_event->>'minor_unit_scale' is null
       or (p_normalized_event->>'minor_unit_scale') !~ '^[0-6]
      raise exception 'rewardful_sale_invalid_financial_fields';
    end if;

    v_amount := (p_normalized_event->>'amount_minor')::bigint;
    v_currency := p_normalized_event->>'currency';
    v_scale := (p_normalized_event->>'minor_unit_scale')::smallint;

    select * into v_attribution
    from private.affiliate_provider_referral_attributions a
    where a.provider_id=v_provider
      and a.provider_referral_id=p_normalized_event->>'provider_referral_id'
      and a.verification_state='verified'
    for key share;

    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='verified_referral_mapping_missing',
          processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,
        'verified_referral_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_provider_sales(
      provider_id,provider_sale_id,referral_attribution_id,click_id,
      workspace_id,direction_id,amount_minor,currency,minor_unit_scale,
      provider_state,occurred_at,provider_updated_at
    ) values (
      v_provider,p_normalized_event->>'provider_sale_id',v_attribution.id,
      v_attribution.click_id,v_attribution.workspace_id,v_attribution.direction_id,
      v_amount,v_currency,v_scale,p_normalized_event->>'provider_state',
      nullif(p_normalized_event->>'occurred_at','')::timestamptz,
      nullif(p_normalized_event->>'provider_updated_at','')::timestamptz
    )
    on conflict(provider_id,provider_sale_id) do nothing
    returning id into v_sale_id;

    if v_sale_id is null then
      select * into v_sale from private.affiliate_provider_sales s
      where s.provider_id=v_provider
        and s.provider_sale_id=p_normalized_event->>'provider_sale_id'
      for update;
      if v_sale.amount_minor<>v_amount or v_sale.currency<>v_currency
         or v_sale.minor_unit_scale<>v_scale
         or v_sale.referral_attribution_id<>v_attribution.id then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='sale_financial_basis_or_attribution_conflict',
            processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,
          'sale_financial_basis_or_attribution_conflict'::text;
        return;
      end if;
      v_sale_id:=v_sale.id;
    end if;

    for v_item in select value from jsonb_array_elements(
      coalesce(p_normalized_event->'commissions','[]'::jsonb)
    )
    loop
      v_count:=v_count+1;
      if jsonb_typeof(v_item)<>'object'
         or (v_item - array['provider_commission_id','amount_minor','currency',
                           'minor_unit_scale','provider_state'])<>'{}'::jsonb
         or nullif(v_item->>'provider_commission_id','') is null
         or length(v_item->>'provider_commission_id')>180
         or (v_item->>'amount_minor') !~ '^[0-9]{1,18}$'
         or (v_item->>'minor_unit_scale') !~ '^[0-6]$'
         or (v_item->>'currency') !~ '^[A-Z]{3}$'
         or nullif(v_item->>'provider_state','') is null then
        raise exception 'rewardful_commission_invalid_normalized_fields';
      end if;

      insert into private.affiliate_provider_commissions(
        sale_id,provider_id,provider_commission_id,amount_minor,currency,
        minor_unit_scale,provider_state
      ) values (
        v_sale_id,v_provider,v_item->>'provider_commission_id',
        (v_item->>'amount_minor')::bigint,v_item->>'currency',
        (v_item->>'minor_unit_scale')::smallint,v_item->>'provider_state'
      ) on conflict(provider_id,provider_commission_id) do nothing
      returning id into v_commission_id;

      if v_commission_id is null then
        select * into v_commission from private.affiliate_provider_commissions c
        where c.provider_id=v_provider
          and c.provider_commission_id=v_item->>'provider_commission_id'
        for update;
        if v_commission.sale_id<>v_sale_id
           or v_commission.amount_minor<>(v_item->>'amount_minor')::bigint
           or v_commission.currency<>v_item->>'currency'
           or v_commission.minor_unit_scale<>(v_item->>'minor_unit_scale')::smallint then
          raise exception 'rewardful_commission_financial_basis_conflict';
        end if;
      end if;
    end loop;

  elsif v_kind='sale_adjustment' then
    if (p_normalized_event - array[
      'kind','provider_sale_id','provider_adjustment_id','adjustment_type',
      'amount_minor','currency','minor_unit_scale','effective_at'
    ]) <> '{}'::jsonb then
      raise exception 'rewardful_sale_adjustment_unknown_fields';
    end if;
    if nullif(p_normalized_event->>'provider_sale_id','') is null
       or nullif(p_normalized_event->>'provider_adjustment_id','') is null
       or p_normalized_event->>'adjustment_type' not in ('refund','reversal','correction')
       or (p_normalized_event->>'amount_minor') !~ '^[1-9][0-9]{0,17}$'
       or (p_normalized_event->>'currency') !~ '^[A-Z]{3}$'
       or (p_normalized_event->>'minor_unit_scale') !~ '^[0-6]$' then
      raise exception 'rewardful_sale_adjustment_invalid_fields';
    end if;

    select * into v_sale from private.affiliate_provider_sales s
    where s.provider_id=v_provider and s.provider_sale_id=p_normalized_event->>'provider_sale_id'
    for key share;
    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='sale_mapping_missing',processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,'sale_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_sale_adjustments(
      sale_id,provider_id,provider_adjustment_id,adjustment_type,amount_minor,
      currency,minor_unit_scale,source_event_id,effective_at
    ) values (
      v_sale.id,v_provider,p_normalized_event->>'provider_adjustment_id',
      p_normalized_event->>'adjustment_type',(p_normalized_event->>'amount_minor')::bigint,
      p_normalized_event->>'currency',(p_normalized_event->>'minor_unit_scale')::smallint,
      p_provider_event_id,nullif(p_normalized_event->>'effective_at','')::timestamptz
    ) on conflict(provider_id,provider_adjustment_id) do nothing
    returning id into v_adjustment_id;

    if v_adjustment_id is null then
      select * into v_existing_sale_adjustment
      from private.affiliate_sale_adjustments a
      where a.provider_id=v_provider
        and a.provider_adjustment_id=p_normalized_event->>'provider_adjustment_id'
      for key share;
      if v_existing_sale_adjustment.sale_id<>v_sale.id
         or v_existing_sale_adjustment.adjustment_type<>p_normalized_event->>'adjustment_type'
         or v_existing_sale_adjustment.amount_minor<>(p_normalized_event->>'amount_minor')::bigint
         or v_existing_sale_adjustment.currency<>p_normalized_event->>'currency'
         or v_existing_sale_adjustment.minor_unit_scale<>(p_normalized_event->>'minor_unit_scale')::smallint then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='sale_adjustment_identity_conflict',processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,'sale_adjustment_identity_conflict'::text;
        return;
      end if;
    end if;

  elsif v_kind='commission_adjustment' then
    if (p_normalized_event - array[
      'kind','provider_commission_id','provider_adjustment_id','adjustment_type',
      'amount_minor','currency','minor_unit_scale','provider_state','effective_at'
    ]) <> '{}'::jsonb then
      raise exception 'rewardful_commission_adjustment_unknown_fields';
    end if;
    if nullif(p_normalized_event->>'provider_commission_id','') is null
       or nullif(p_normalized_event->>'provider_adjustment_id','') is null
       or p_normalized_event->>'adjustment_type' not in ('refund','reversal','correction')
       or (p_normalized_event->>'amount_minor') !~ '^[1-9][0-9]{0,17}$'
       or (p_normalized_event->>'currency') !~ '^[A-Z]{3}$'
       or (p_normalized_event->>'minor_unit_scale') !~ '^[0-6]$' then
      raise exception 'rewardful_commission_adjustment_invalid_fields';
    end if;

    select * into v_commission from private.affiliate_provider_commissions c
    where c.provider_id=v_provider
      and c.provider_commission_id=p_normalized_event->>'provider_commission_id'
    for key share;
    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='commission_mapping_missing',processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,'commission_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_commission_adjustments(
      commission_id,provider_id,provider_adjustment_id,adjustment_type,amount_minor,
      currency,minor_unit_scale,provider_state,source_event_id,effective_at
    ) values (
      v_commission.id,v_provider,p_normalized_event->>'provider_adjustment_id',
      p_normalized_event->>'adjustment_type',(p_normalized_event->>'amount_minor')::bigint,
      p_normalized_event->>'currency',(p_normalized_event->>'minor_unit_scale')::smallint,
      p_normalized_event->>'provider_state',p_provider_event_id,
      nullif(p_normalized_event->>'effective_at','')::timestamptz
    ) on conflict(provider_id,provider_adjustment_id) do nothing
    returning id into v_adjustment_id;

    if v_adjustment_id is null then
      select * into v_existing_commission_adjustment
      from private.affiliate_commission_adjustments a
      where a.provider_id=v_provider
        and a.provider_adjustment_id=p_normalized_event->>'provider_adjustment_id'
      for key share;
      if v_existing_commission_adjustment.commission_id<>v_commission.id
         or v_existing_commission_adjustment.adjustment_type<>p_normalized_event->>'adjustment_type'
         or v_existing_commission_adjustment.amount_minor<>(p_normalized_event->>'amount_minor')::bigint
         or v_existing_commission_adjustment.currency<>p_normalized_event->>'currency'
         or v_existing_commission_adjustment.minor_unit_scale<>(p_normalized_event->>'minor_unit_scale')::smallint then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='commission_adjustment_identity_conflict',processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,'commission_adjustment_identity_conflict'::text;
        return;
      end if;
    end if;
  end if;

  update private.affiliate_provider_event_receipts_v2
  set processing_state='processed',outcome_code='applied',processed_at=now()
  where id=v_receipt_id;

  return query select 'processed'::text,v_receipt_id,'applied'::text;
end
$$;

revoke all on function private.ingest_rewardful_event_v1(text,text,text,bytea,jsonb)
  from public,anon,authenticated;
grant execute on function private.ingest_rewardful_event_v1(text,text,text,bytea,jsonb)
  to service_role;

       or p_normalized_event->>'currency' is null
       or (p_normalized_event->>'currency') !~ '^[A-Z]{3}
      raise exception 'rewardful_sale_invalid_financial_fields';
    end if;

    v_amount := (p_normalized_event->>'amount_minor')::bigint;
    v_currency := p_normalized_event->>'currency';
    v_scale := (p_normalized_event->>'minor_unit_scale')::smallint;

    select * into v_attribution
    from private.affiliate_provider_referral_attributions a
    where a.provider_id=v_provider
      and a.provider_referral_id=p_normalized_event->>'provider_referral_id'
      and a.verification_state='verified'
    for key share;

    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='verified_referral_mapping_missing',
          processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,
        'verified_referral_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_provider_sales(
      provider_id,provider_sale_id,referral_attribution_id,click_id,
      workspace_id,direction_id,amount_minor,currency,minor_unit_scale,
      provider_state,occurred_at,provider_updated_at
    ) values (
      v_provider,p_normalized_event->>'provider_sale_id',v_attribution.id,
      v_attribution.click_id,v_attribution.workspace_id,v_attribution.direction_id,
      v_amount,v_currency,v_scale,p_normalized_event->>'provider_state',
      nullif(p_normalized_event->>'occurred_at','')::timestamptz,
      nullif(p_normalized_event->>'provider_updated_at','')::timestamptz
    )
    on conflict(provider_id,provider_sale_id) do nothing
    returning id into v_sale_id;

    if v_sale_id is null then
      select * into v_sale from private.affiliate_provider_sales s
      where s.provider_id=v_provider
        and s.provider_sale_id=p_normalized_event->>'provider_sale_id'
      for update;
      if v_sale.amount_minor<>v_amount or v_sale.currency<>v_currency
         or v_sale.minor_unit_scale<>v_scale
         or v_sale.referral_attribution_id<>v_attribution.id then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='sale_financial_basis_or_attribution_conflict',
            processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,
          'sale_financial_basis_or_attribution_conflict'::text;
        return;
      end if;
      v_sale_id:=v_sale.id;
    end if;

    for v_item in select value from jsonb_array_elements(
      coalesce(p_normalized_event->'commissions','[]'::jsonb)
    )
    loop
      v_count:=v_count+1;
      if jsonb_typeof(v_item)<>'object'
         or (v_item - array['provider_commission_id','amount_minor','currency',
                           'minor_unit_scale','provider_state'])<>'{}'::jsonb
         or nullif(v_item->>'provider_commission_id','') is null
         or length(v_item->>'provider_commission_id')>180
         or (v_item->>'amount_minor') !~ '^[0-9]{1,18}$'
         or (v_item->>'minor_unit_scale') !~ '^[0-6]$'
         or (v_item->>'currency') !~ '^[A-Z]{3}$'
         or nullif(v_item->>'provider_state','') is null then
        raise exception 'rewardful_commission_invalid_normalized_fields';
      end if;

      insert into private.affiliate_provider_commissions(
        sale_id,provider_id,provider_commission_id,amount_minor,currency,
        minor_unit_scale,provider_state
      ) values (
        v_sale_id,v_provider,v_item->>'provider_commission_id',
        (v_item->>'amount_minor')::bigint,v_item->>'currency',
        (v_item->>'minor_unit_scale')::smallint,v_item->>'provider_state'
      ) on conflict(provider_id,provider_commission_id) do nothing
      returning id into v_commission_id;

      if v_commission_id is null then
        select * into v_commission from private.affiliate_provider_commissions c
        where c.provider_id=v_provider
          and c.provider_commission_id=v_item->>'provider_commission_id'
        for update;
        if v_commission.sale_id<>v_sale_id
           or v_commission.amount_minor<>(v_item->>'amount_minor')::bigint
           or v_commission.currency<>v_item->>'currency'
           or v_commission.minor_unit_scale<>(v_item->>'minor_unit_scale')::smallint then
          raise exception 'rewardful_commission_financial_basis_conflict';
        end if;
      end if;
    end loop;

  elsif v_kind='sale_adjustment' then
    if (p_normalized_event - array[
      'kind','provider_sale_id','provider_adjustment_id','adjustment_type',
      'amount_minor','currency','minor_unit_scale','effective_at'
    ]) <> '{}'::jsonb then
      raise exception 'rewardful_sale_adjustment_unknown_fields';
    end if;
    if nullif(p_normalized_event->>'provider_sale_id','') is null
       or nullif(p_normalized_event->>'provider_adjustment_id','') is null
       or p_normalized_event->>'adjustment_type' not in ('refund','reversal','correction')
       or (p_normalized_event->>'amount_minor') !~ '^[1-9][0-9]{0,17}$'
       or (p_normalized_event->>'currency') !~ '^[A-Z]{3}$'
       or (p_normalized_event->>'minor_unit_scale') !~ '^[0-6]$' then
      raise exception 'rewardful_sale_adjustment_invalid_fields';
    end if;

    select * into v_sale from private.affiliate_provider_sales s
    where s.provider_id=v_provider and s.provider_sale_id=p_normalized_event->>'provider_sale_id'
    for key share;
    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='sale_mapping_missing',processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,'sale_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_sale_adjustments(
      sale_id,provider_id,provider_adjustment_id,adjustment_type,amount_minor,
      currency,minor_unit_scale,source_event_id,effective_at
    ) values (
      v_sale.id,v_provider,p_normalized_event->>'provider_adjustment_id',
      p_normalized_event->>'adjustment_type',(p_normalized_event->>'amount_minor')::bigint,
      p_normalized_event->>'currency',(p_normalized_event->>'minor_unit_scale')::smallint,
      p_provider_event_id,nullif(p_normalized_event->>'effective_at','')::timestamptz
    ) on conflict(provider_id,provider_adjustment_id) do nothing
    returning id into v_adjustment_id;

    if v_adjustment_id is null then
      select * into v_existing_sale_adjustment
      from private.affiliate_sale_adjustments a
      where a.provider_id=v_provider
        and a.provider_adjustment_id=p_normalized_event->>'provider_adjustment_id'
      for key share;
      if v_existing_sale_adjustment.sale_id<>v_sale.id
         or v_existing_sale_adjustment.adjustment_type<>p_normalized_event->>'adjustment_type'
         or v_existing_sale_adjustment.amount_minor<>(p_normalized_event->>'amount_minor')::bigint
         or v_existing_sale_adjustment.currency<>p_normalized_event->>'currency'
         or v_existing_sale_adjustment.minor_unit_scale<>(p_normalized_event->>'minor_unit_scale')::smallint then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='sale_adjustment_identity_conflict',processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,'sale_adjustment_identity_conflict'::text;
        return;
      end if;
    end if;

  elsif v_kind='commission_adjustment' then
    if (p_normalized_event - array[
      'kind','provider_commission_id','provider_adjustment_id','adjustment_type',
      'amount_minor','currency','minor_unit_scale','provider_state','effective_at'
    ]) <> '{}'::jsonb then
      raise exception 'rewardful_commission_adjustment_unknown_fields';
    end if;
    if nullif(p_normalized_event->>'provider_commission_id','') is null
       or nullif(p_normalized_event->>'provider_adjustment_id','') is null
       or p_normalized_event->>'adjustment_type' not in ('refund','reversal','correction')
       or (p_normalized_event->>'amount_minor') !~ '^[1-9][0-9]{0,17}$'
       or (p_normalized_event->>'currency') !~ '^[A-Z]{3}$'
       or (p_normalized_event->>'minor_unit_scale') !~ '^[0-6]$' then
      raise exception 'rewardful_commission_adjustment_invalid_fields';
    end if;

    select * into v_commission from private.affiliate_provider_commissions c
    where c.provider_id=v_provider
      and c.provider_commission_id=p_normalized_event->>'provider_commission_id'
    for key share;
    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='commission_mapping_missing',processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,'commission_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_commission_adjustments(
      commission_id,provider_id,provider_adjustment_id,adjustment_type,amount_minor,
      currency,minor_unit_scale,provider_state,source_event_id,effective_at
    ) values (
      v_commission.id,v_provider,p_normalized_event->>'provider_adjustment_id',
      p_normalized_event->>'adjustment_type',(p_normalized_event->>'amount_minor')::bigint,
      p_normalized_event->>'currency',(p_normalized_event->>'minor_unit_scale')::smallint,
      p_normalized_event->>'provider_state',p_provider_event_id,
      nullif(p_normalized_event->>'effective_at','')::timestamptz
    ) on conflict(provider_id,provider_adjustment_id) do nothing
    returning id into v_adjustment_id;

    if v_adjustment_id is null then
      select * into v_existing_commission_adjustment
      from private.affiliate_commission_adjustments a
      where a.provider_id=v_provider
        and a.provider_adjustment_id=p_normalized_event->>'provider_adjustment_id'
      for key share;
      if v_existing_commission_adjustment.commission_id<>v_commission.id
         or v_existing_commission_adjustment.adjustment_type<>p_normalized_event->>'adjustment_type'
         or v_existing_commission_adjustment.amount_minor<>(p_normalized_event->>'amount_minor')::bigint
         or v_existing_commission_adjustment.currency<>p_normalized_event->>'currency'
         or v_existing_commission_adjustment.minor_unit_scale<>(p_normalized_event->>'minor_unit_scale')::smallint then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='commission_adjustment_identity_conflict',processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,'commission_adjustment_identity_conflict'::text;
        return;
      end if;
    end if;
  end if;

  update private.affiliate_provider_event_receipts_v2
  set processing_state='processed',outcome_code='applied',processed_at=now()
  where id=v_receipt_id;

  return query select 'processed'::text,v_receipt_id,'applied'::text;
end
$$;

revoke all on function private.ingest_rewardful_event_v1(text,text,text,bytea,jsonb)
  from public,anon,authenticated;
grant execute on function private.ingest_rewardful_event_v1(text,text,text,bytea,jsonb)
  to service_role;

       or nullif(p_normalized_event->>'provider_state','') is null then
      raise exception 'rewardful_sale_invalid_financial_fields';
    end if;

    v_amount := (p_normalized_event->>'amount_minor')::bigint;
    v_currency := p_normalized_event->>'currency';
    v_scale := (p_normalized_event->>'minor_unit_scale')::smallint;

    select * into v_attribution
    from private.affiliate_provider_referral_attributions a
    where a.provider_id=v_provider
      and a.provider_referral_id=p_normalized_event->>'provider_referral_id'
      and a.verification_state='verified'
    for key share;

    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='verified_referral_mapping_missing',
          processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,
        'verified_referral_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_provider_sales(
      provider_id,provider_sale_id,referral_attribution_id,click_id,
      workspace_id,direction_id,amount_minor,currency,minor_unit_scale,
      provider_state,occurred_at,provider_updated_at
    ) values (
      v_provider,p_normalized_event->>'provider_sale_id',v_attribution.id,
      v_attribution.click_id,v_attribution.workspace_id,v_attribution.direction_id,
      v_amount,v_currency,v_scale,p_normalized_event->>'provider_state',
      nullif(p_normalized_event->>'occurred_at','')::timestamptz,
      nullif(p_normalized_event->>'provider_updated_at','')::timestamptz
    )
    on conflict(provider_id,provider_sale_id) do nothing
    returning id into v_sale_id;

    if v_sale_id is null then
      select * into v_sale from private.affiliate_provider_sales s
      where s.provider_id=v_provider
        and s.provider_sale_id=p_normalized_event->>'provider_sale_id'
      for update;
      if v_sale.amount_minor<>v_amount or v_sale.currency<>v_currency
         or v_sale.minor_unit_scale<>v_scale
         or v_sale.referral_attribution_id<>v_attribution.id then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='sale_financial_basis_or_attribution_conflict',
            processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,
          'sale_financial_basis_or_attribution_conflict'::text;
        return;
      end if;
      v_sale_id:=v_sale.id;
    end if;

    for v_item in select value from jsonb_array_elements(
      coalesce(p_normalized_event->'commissions','[]'::jsonb)
    )
    loop
      v_count:=v_count+1;
      if jsonb_typeof(v_item)<>'object'
         or (v_item - array['provider_commission_id','amount_minor','currency',
                           'minor_unit_scale','provider_state'])<>'{}'::jsonb
         or nullif(v_item->>'provider_commission_id','') is null
         or length(v_item->>'provider_commission_id')>180
         or (v_item->>'amount_minor') !~ '^[0-9]{1,18}$'
         or (v_item->>'minor_unit_scale') !~ '^[0-6]$'
         or (v_item->>'currency') !~ '^[A-Z]{3}$'
         or nullif(v_item->>'provider_state','') is null then
        raise exception 'rewardful_commission_invalid_normalized_fields';
      end if;

      insert into private.affiliate_provider_commissions(
        sale_id,provider_id,provider_commission_id,amount_minor,currency,
        minor_unit_scale,provider_state
      ) values (
        v_sale_id,v_provider,v_item->>'provider_commission_id',
        (v_item->>'amount_minor')::bigint,v_item->>'currency',
        (v_item->>'minor_unit_scale')::smallint,v_item->>'provider_state'
      ) on conflict(provider_id,provider_commission_id) do nothing
      returning id into v_commission_id;

      if v_commission_id is null then
        select * into v_commission from private.affiliate_provider_commissions c
        where c.provider_id=v_provider
          and c.provider_commission_id=v_item->>'provider_commission_id'
        for update;
        if v_commission.sale_id<>v_sale_id
           or v_commission.amount_minor<>(v_item->>'amount_minor')::bigint
           or v_commission.currency<>v_item->>'currency'
           or v_commission.minor_unit_scale<>(v_item->>'minor_unit_scale')::smallint then
          raise exception 'rewardful_commission_financial_basis_conflict';
        end if;
      end if;
    end loop;

  elsif v_kind='sale_adjustment' then
    if (p_normalized_event - array[
      'kind','provider_sale_id','provider_adjustment_id','adjustment_type',
      'amount_minor','currency','minor_unit_scale','effective_at'
    ]) <> '{}'::jsonb then
      raise exception 'rewardful_sale_adjustment_unknown_fields';
    end if;
    if nullif(p_normalized_event->>'provider_sale_id','') is null
       or nullif(p_normalized_event->>'provider_adjustment_id','') is null
       or p_normalized_event->>'adjustment_type' not in ('refund','reversal','correction')
       or (p_normalized_event->>'amount_minor') !~ '^[1-9][0-9]{0,17}$'
       or (p_normalized_event->>'currency') !~ '^[A-Z]{3}$'
       or (p_normalized_event->>'minor_unit_scale') !~ '^[0-6]$' then
      raise exception 'rewardful_sale_adjustment_invalid_fields';
    end if;

    select * into v_sale from private.affiliate_provider_sales s
    where s.provider_id=v_provider and s.provider_sale_id=p_normalized_event->>'provider_sale_id'
    for key share;
    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='sale_mapping_missing',processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,'sale_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_sale_adjustments(
      sale_id,provider_id,provider_adjustment_id,adjustment_type,amount_minor,
      currency,minor_unit_scale,source_event_id,effective_at
    ) values (
      v_sale.id,v_provider,p_normalized_event->>'provider_adjustment_id',
      p_normalized_event->>'adjustment_type',(p_normalized_event->>'amount_minor')::bigint,
      p_normalized_event->>'currency',(p_normalized_event->>'minor_unit_scale')::smallint,
      p_provider_event_id,nullif(p_normalized_event->>'effective_at','')::timestamptz
    ) on conflict(provider_id,provider_adjustment_id) do nothing
    returning id into v_adjustment_id;

    if v_adjustment_id is null then
      select * into v_existing_sale_adjustment
      from private.affiliate_sale_adjustments a
      where a.provider_id=v_provider
        and a.provider_adjustment_id=p_normalized_event->>'provider_adjustment_id'
      for key share;
      if v_existing_sale_adjustment.sale_id<>v_sale.id
         or v_existing_sale_adjustment.adjustment_type<>p_normalized_event->>'adjustment_type'
         or v_existing_sale_adjustment.amount_minor<>(p_normalized_event->>'amount_minor')::bigint
         or v_existing_sale_adjustment.currency<>p_normalized_event->>'currency'
         or v_existing_sale_adjustment.minor_unit_scale<>(p_normalized_event->>'minor_unit_scale')::smallint then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='sale_adjustment_identity_conflict',processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,'sale_adjustment_identity_conflict'::text;
        return;
      end if;
    end if;

  elsif v_kind='commission_adjustment' then
    if (p_normalized_event - array[
      'kind','provider_commission_id','provider_adjustment_id','adjustment_type',
      'amount_minor','currency','minor_unit_scale','provider_state','effective_at'
    ]) <> '{}'::jsonb then
      raise exception 'rewardful_commission_adjustment_unknown_fields';
    end if;
    if nullif(p_normalized_event->>'provider_commission_id','') is null
       or nullif(p_normalized_event->>'provider_adjustment_id','') is null
       or p_normalized_event->>'adjustment_type' not in ('refund','reversal','correction')
       or (p_normalized_event->>'amount_minor') !~ '^[1-9][0-9]{0,17}$'
       or (p_normalized_event->>'currency') !~ '^[A-Z]{3}$'
       or (p_normalized_event->>'minor_unit_scale') !~ '^[0-6]$' then
      raise exception 'rewardful_commission_adjustment_invalid_fields';
    end if;

    select * into v_commission from private.affiliate_provider_commissions c
    where c.provider_id=v_provider
      and c.provider_commission_id=p_normalized_event->>'provider_commission_id'
    for key share;
    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='commission_mapping_missing',processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,'commission_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_commission_adjustments(
      commission_id,provider_id,provider_adjustment_id,adjustment_type,amount_minor,
      currency,minor_unit_scale,provider_state,source_event_id,effective_at
    ) values (
      v_commission.id,v_provider,p_normalized_event->>'provider_adjustment_id',
      p_normalized_event->>'adjustment_type',(p_normalized_event->>'amount_minor')::bigint,
      p_normalized_event->>'currency',(p_normalized_event->>'minor_unit_scale')::smallint,
      p_normalized_event->>'provider_state',p_provider_event_id,
      nullif(p_normalized_event->>'effective_at','')::timestamptz
    ) on conflict(provider_id,provider_adjustment_id) do nothing
    returning id into v_adjustment_id;

    if v_adjustment_id is null then
      select * into v_existing_commission_adjustment
      from private.affiliate_commission_adjustments a
      where a.provider_id=v_provider
        and a.provider_adjustment_id=p_normalized_event->>'provider_adjustment_id'
      for key share;
      if v_existing_commission_adjustment.commission_id<>v_commission.id
         or v_existing_commission_adjustment.adjustment_type<>p_normalized_event->>'adjustment_type'
         or v_existing_commission_adjustment.amount_minor<>(p_normalized_event->>'amount_minor')::bigint
         or v_existing_commission_adjustment.currency<>p_normalized_event->>'currency'
         or v_existing_commission_adjustment.minor_unit_scale<>(p_normalized_event->>'minor_unit_scale')::smallint then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='commission_adjustment_identity_conflict',processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,'commission_adjustment_identity_conflict'::text;
        return;
      end if;
    end if;
  end if;

  update private.affiliate_provider_event_receipts_v2
  set processing_state='processed',outcome_code='applied',processed_at=now()
  where id=v_receipt_id;

  return query select 'processed'::text,v_receipt_id,'applied'::text;
end
$$;

revoke all on function private.ingest_rewardful_event_v1(text,text,text,bytea,jsonb)
  from public,anon,authenticated;
grant execute on function private.ingest_rewardful_event_v1(text,text,text,bytea,jsonb)
  to service_role;

         or v_item->>'minor_unit_scale' is null
         or (v_item->>'minor_unit_scale') !~ '^[0-6]
        raise exception 'rewardful_commission_invalid_normalized_fields';
      end if;

      insert into private.affiliate_provider_commissions(
        sale_id,provider_id,provider_commission_id,amount_minor,currency,
        minor_unit_scale,provider_state
      ) values (
        v_sale_id,v_provider,v_item->>'provider_commission_id',
        (v_item->>'amount_minor')::bigint,v_item->>'currency',
        (v_item->>'minor_unit_scale')::smallint,v_item->>'provider_state'
      ) on conflict(provider_id,provider_commission_id) do nothing
      returning id into v_commission_id;

      if v_commission_id is null then
        select * into v_commission from private.affiliate_provider_commissions c
        where c.provider_id=v_provider
          and c.provider_commission_id=v_item->>'provider_commission_id'
        for update;
        if v_commission.sale_id<>v_sale_id
           or v_commission.amount_minor<>(v_item->>'amount_minor')::bigint
           or v_commission.currency<>v_item->>'currency'
           or v_commission.minor_unit_scale<>(v_item->>'minor_unit_scale')::smallint then
          raise exception 'rewardful_commission_financial_basis_conflict';
        end if;
      end if;
    end loop;

  elsif v_kind='sale_adjustment' then
    if (p_normalized_event - array[
      'kind','provider_sale_id','provider_adjustment_id','adjustment_type',
      'amount_minor','currency','minor_unit_scale','effective_at'
    ]) <> '{}'::jsonb then
      raise exception 'rewardful_sale_adjustment_unknown_fields';
    end if;
    if nullif(p_normalized_event->>'provider_sale_id','') is null
       or nullif(p_normalized_event->>'provider_adjustment_id','') is null
       or p_normalized_event->>'adjustment_type' not in ('refund','reversal','correction')
       or (p_normalized_event->>'amount_minor') !~ '^[1-9][0-9]{0,17}$'
       or (p_normalized_event->>'currency') !~ '^[A-Z]{3}$'
       or (p_normalized_event->>'minor_unit_scale') !~ '^[0-6]$' then
      raise exception 'rewardful_sale_adjustment_invalid_fields';
    end if;

    select * into v_sale from private.affiliate_provider_sales s
    where s.provider_id=v_provider and s.provider_sale_id=p_normalized_event->>'provider_sale_id'
    for key share;
    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='sale_mapping_missing',processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,'sale_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_sale_adjustments(
      sale_id,provider_id,provider_adjustment_id,adjustment_type,amount_minor,
      currency,minor_unit_scale,source_event_id,effective_at
    ) values (
      v_sale.id,v_provider,p_normalized_event->>'provider_adjustment_id',
      p_normalized_event->>'adjustment_type',(p_normalized_event->>'amount_minor')::bigint,
      p_normalized_event->>'currency',(p_normalized_event->>'minor_unit_scale')::smallint,
      p_provider_event_id,nullif(p_normalized_event->>'effective_at','')::timestamptz
    ) on conflict(provider_id,provider_adjustment_id) do nothing
    returning id into v_adjustment_id;

    if v_adjustment_id is null then
      select * into v_existing_sale_adjustment
      from private.affiliate_sale_adjustments a
      where a.provider_id=v_provider
        and a.provider_adjustment_id=p_normalized_event->>'provider_adjustment_id'
      for key share;
      if v_existing_sale_adjustment.sale_id<>v_sale.id
         or v_existing_sale_adjustment.adjustment_type<>p_normalized_event->>'adjustment_type'
         or v_existing_sale_adjustment.amount_minor<>(p_normalized_event->>'amount_minor')::bigint
         or v_existing_sale_adjustment.currency<>p_normalized_event->>'currency'
         or v_existing_sale_adjustment.minor_unit_scale<>(p_normalized_event->>'minor_unit_scale')::smallint then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='sale_adjustment_identity_conflict',processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,'sale_adjustment_identity_conflict'::text;
        return;
      end if;
    end if;

  elsif v_kind='commission_adjustment' then
    if (p_normalized_event - array[
      'kind','provider_commission_id','provider_adjustment_id','adjustment_type',
      'amount_minor','currency','minor_unit_scale','provider_state','effective_at'
    ]) <> '{}'::jsonb then
      raise exception 'rewardful_commission_adjustment_unknown_fields';
    end if;
    if nullif(p_normalized_event->>'provider_commission_id','') is null
       or nullif(p_normalized_event->>'provider_adjustment_id','') is null
       or p_normalized_event->>'adjustment_type' not in ('refund','reversal','correction')
       or (p_normalized_event->>'amount_minor') !~ '^[1-9][0-9]{0,17}$'
       or (p_normalized_event->>'currency') !~ '^[A-Z]{3}$'
       or (p_normalized_event->>'minor_unit_scale') !~ '^[0-6]$' then
      raise exception 'rewardful_commission_adjustment_invalid_fields';
    end if;

    select * into v_commission from private.affiliate_provider_commissions c
    where c.provider_id=v_provider
      and c.provider_commission_id=p_normalized_event->>'provider_commission_id'
    for key share;
    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='commission_mapping_missing',processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,'commission_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_commission_adjustments(
      commission_id,provider_id,provider_adjustment_id,adjustment_type,amount_minor,
      currency,minor_unit_scale,provider_state,source_event_id,effective_at
    ) values (
      v_commission.id,v_provider,p_normalized_event->>'provider_adjustment_id',
      p_normalized_event->>'adjustment_type',(p_normalized_event->>'amount_minor')::bigint,
      p_normalized_event->>'currency',(p_normalized_event->>'minor_unit_scale')::smallint,
      p_normalized_event->>'provider_state',p_provider_event_id,
      nullif(p_normalized_event->>'effective_at','')::timestamptz
    ) on conflict(provider_id,provider_adjustment_id) do nothing
    returning id into v_adjustment_id;

    if v_adjustment_id is null then
      select * into v_existing_commission_adjustment
      from private.affiliate_commission_adjustments a
      where a.provider_id=v_provider
        and a.provider_adjustment_id=p_normalized_event->>'provider_adjustment_id'
      for key share;
      if v_existing_commission_adjustment.commission_id<>v_commission.id
         or v_existing_commission_adjustment.adjustment_type<>p_normalized_event->>'adjustment_type'
         or v_existing_commission_adjustment.amount_minor<>(p_normalized_event->>'amount_minor')::bigint
         or v_existing_commission_adjustment.currency<>p_normalized_event->>'currency'
         or v_existing_commission_adjustment.minor_unit_scale<>(p_normalized_event->>'minor_unit_scale')::smallint then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='commission_adjustment_identity_conflict',processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,'commission_adjustment_identity_conflict'::text;
        return;
      end if;
    end if;
  end if;

  update private.affiliate_provider_event_receipts_v2
  set processing_state='processed',outcome_code='applied',processed_at=now()
  where id=v_receipt_id;

  return query select 'processed'::text,v_receipt_id,'applied'::text;
end
$$;

revoke all on function private.ingest_rewardful_event_v1(text,text,text,bytea,jsonb)
  from public,anon,authenticated;
grant execute on function private.ingest_rewardful_event_v1(text,text,text,bytea,jsonb)
  to service_role;

       or p_normalized_event->>'minor_unit_scale' is null
       or (p_normalized_event->>'minor_unit_scale') !~ '^[0-6]
      raise exception 'rewardful_sale_invalid_financial_fields';
    end if;

    v_amount := (p_normalized_event->>'amount_minor')::bigint;
    v_currency := p_normalized_event->>'currency';
    v_scale := (p_normalized_event->>'minor_unit_scale')::smallint;

    select * into v_attribution
    from private.affiliate_provider_referral_attributions a
    where a.provider_id=v_provider
      and a.provider_referral_id=p_normalized_event->>'provider_referral_id'
      and a.verification_state='verified'
    for key share;

    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='verified_referral_mapping_missing',
          processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,
        'verified_referral_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_provider_sales(
      provider_id,provider_sale_id,referral_attribution_id,click_id,
      workspace_id,direction_id,amount_minor,currency,minor_unit_scale,
      provider_state,occurred_at,provider_updated_at
    ) values (
      v_provider,p_normalized_event->>'provider_sale_id',v_attribution.id,
      v_attribution.click_id,v_attribution.workspace_id,v_attribution.direction_id,
      v_amount,v_currency,v_scale,p_normalized_event->>'provider_state',
      nullif(p_normalized_event->>'occurred_at','')::timestamptz,
      nullif(p_normalized_event->>'provider_updated_at','')::timestamptz
    )
    on conflict(provider_id,provider_sale_id) do nothing
    returning id into v_sale_id;

    if v_sale_id is null then
      select * into v_sale from private.affiliate_provider_sales s
      where s.provider_id=v_provider
        and s.provider_sale_id=p_normalized_event->>'provider_sale_id'
      for update;
      if v_sale.amount_minor<>v_amount or v_sale.currency<>v_currency
         or v_sale.minor_unit_scale<>v_scale
         or v_sale.referral_attribution_id<>v_attribution.id then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='sale_financial_basis_or_attribution_conflict',
            processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,
          'sale_financial_basis_or_attribution_conflict'::text;
        return;
      end if;
      v_sale_id:=v_sale.id;
    end if;

    for v_item in select value from jsonb_array_elements(
      coalesce(p_normalized_event->'commissions','[]'::jsonb)
    )
    loop
      v_count:=v_count+1;
      if jsonb_typeof(v_item)<>'object'
         or (v_item - array['provider_commission_id','amount_minor','currency',
                           'minor_unit_scale','provider_state'])<>'{}'::jsonb
         or nullif(v_item->>'provider_commission_id','') is null
         or length(v_item->>'provider_commission_id')>180
         or (v_item->>'amount_minor') !~ '^[0-9]{1,18}$'
         or (v_item->>'minor_unit_scale') !~ '^[0-6]$'
         or (v_item->>'currency') !~ '^[A-Z]{3}$'
         or nullif(v_item->>'provider_state','') is null then
        raise exception 'rewardful_commission_invalid_normalized_fields';
      end if;

      insert into private.affiliate_provider_commissions(
        sale_id,provider_id,provider_commission_id,amount_minor,currency,
        minor_unit_scale,provider_state
      ) values (
        v_sale_id,v_provider,v_item->>'provider_commission_id',
        (v_item->>'amount_minor')::bigint,v_item->>'currency',
        (v_item->>'minor_unit_scale')::smallint,v_item->>'provider_state'
      ) on conflict(provider_id,provider_commission_id) do nothing
      returning id into v_commission_id;

      if v_commission_id is null then
        select * into v_commission from private.affiliate_provider_commissions c
        where c.provider_id=v_provider
          and c.provider_commission_id=v_item->>'provider_commission_id'
        for update;
        if v_commission.sale_id<>v_sale_id
           or v_commission.amount_minor<>(v_item->>'amount_minor')::bigint
           or v_commission.currency<>v_item->>'currency'
           or v_commission.minor_unit_scale<>(v_item->>'minor_unit_scale')::smallint then
          raise exception 'rewardful_commission_financial_basis_conflict';
        end if;
      end if;
    end loop;

  elsif v_kind='sale_adjustment' then
    if (p_normalized_event - array[
      'kind','provider_sale_id','provider_adjustment_id','adjustment_type',
      'amount_minor','currency','minor_unit_scale','effective_at'
    ]) <> '{}'::jsonb then
      raise exception 'rewardful_sale_adjustment_unknown_fields';
    end if;
    if nullif(p_normalized_event->>'provider_sale_id','') is null
       or nullif(p_normalized_event->>'provider_adjustment_id','') is null
       or p_normalized_event->>'adjustment_type' not in ('refund','reversal','correction')
       or (p_normalized_event->>'amount_minor') !~ '^[1-9][0-9]{0,17}$'
       or (p_normalized_event->>'currency') !~ '^[A-Z]{3}$'
       or (p_normalized_event->>'minor_unit_scale') !~ '^[0-6]$' then
      raise exception 'rewardful_sale_adjustment_invalid_fields';
    end if;

    select * into v_sale from private.affiliate_provider_sales s
    where s.provider_id=v_provider and s.provider_sale_id=p_normalized_event->>'provider_sale_id'
    for key share;
    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='sale_mapping_missing',processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,'sale_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_sale_adjustments(
      sale_id,provider_id,provider_adjustment_id,adjustment_type,amount_minor,
      currency,minor_unit_scale,source_event_id,effective_at
    ) values (
      v_sale.id,v_provider,p_normalized_event->>'provider_adjustment_id',
      p_normalized_event->>'adjustment_type',(p_normalized_event->>'amount_minor')::bigint,
      p_normalized_event->>'currency',(p_normalized_event->>'minor_unit_scale')::smallint,
      p_provider_event_id,nullif(p_normalized_event->>'effective_at','')::timestamptz
    ) on conflict(provider_id,provider_adjustment_id) do nothing
    returning id into v_adjustment_id;

    if v_adjustment_id is null then
      select * into v_existing_sale_adjustment
      from private.affiliate_sale_adjustments a
      where a.provider_id=v_provider
        and a.provider_adjustment_id=p_normalized_event->>'provider_adjustment_id'
      for key share;
      if v_existing_sale_adjustment.sale_id<>v_sale.id
         or v_existing_sale_adjustment.adjustment_type<>p_normalized_event->>'adjustment_type'
         or v_existing_sale_adjustment.amount_minor<>(p_normalized_event->>'amount_minor')::bigint
         or v_existing_sale_adjustment.currency<>p_normalized_event->>'currency'
         or v_existing_sale_adjustment.minor_unit_scale<>(p_normalized_event->>'minor_unit_scale')::smallint then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='sale_adjustment_identity_conflict',processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,'sale_adjustment_identity_conflict'::text;
        return;
      end if;
    end if;

  elsif v_kind='commission_adjustment' then
    if (p_normalized_event - array[
      'kind','provider_commission_id','provider_adjustment_id','adjustment_type',
      'amount_minor','currency','minor_unit_scale','provider_state','effective_at'
    ]) <> '{}'::jsonb then
      raise exception 'rewardful_commission_adjustment_unknown_fields';
    end if;
    if nullif(p_normalized_event->>'provider_commission_id','') is null
       or nullif(p_normalized_event->>'provider_adjustment_id','') is null
       or p_normalized_event->>'adjustment_type' not in ('refund','reversal','correction')
       or (p_normalized_event->>'amount_minor') !~ '^[1-9][0-9]{0,17}$'
       or (p_normalized_event->>'currency') !~ '^[A-Z]{3}$'
       or (p_normalized_event->>'minor_unit_scale') !~ '^[0-6]$' then
      raise exception 'rewardful_commission_adjustment_invalid_fields';
    end if;

    select * into v_commission from private.affiliate_provider_commissions c
    where c.provider_id=v_provider
      and c.provider_commission_id=p_normalized_event->>'provider_commission_id'
    for key share;
    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='commission_mapping_missing',processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,'commission_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_commission_adjustments(
      commission_id,provider_id,provider_adjustment_id,adjustment_type,amount_minor,
      currency,minor_unit_scale,provider_state,source_event_id,effective_at
    ) values (
      v_commission.id,v_provider,p_normalized_event->>'provider_adjustment_id',
      p_normalized_event->>'adjustment_type',(p_normalized_event->>'amount_minor')::bigint,
      p_normalized_event->>'currency',(p_normalized_event->>'minor_unit_scale')::smallint,
      p_normalized_event->>'provider_state',p_provider_event_id,
      nullif(p_normalized_event->>'effective_at','')::timestamptz
    ) on conflict(provider_id,provider_adjustment_id) do nothing
    returning id into v_adjustment_id;

    if v_adjustment_id is null then
      select * into v_existing_commission_adjustment
      from private.affiliate_commission_adjustments a
      where a.provider_id=v_provider
        and a.provider_adjustment_id=p_normalized_event->>'provider_adjustment_id'
      for key share;
      if v_existing_commission_adjustment.commission_id<>v_commission.id
         or v_existing_commission_adjustment.adjustment_type<>p_normalized_event->>'adjustment_type'
         or v_existing_commission_adjustment.amount_minor<>(p_normalized_event->>'amount_minor')::bigint
         or v_existing_commission_adjustment.currency<>p_normalized_event->>'currency'
         or v_existing_commission_adjustment.minor_unit_scale<>(p_normalized_event->>'minor_unit_scale')::smallint then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='commission_adjustment_identity_conflict',processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,'commission_adjustment_identity_conflict'::text;
        return;
      end if;
    end if;
  end if;

  update private.affiliate_provider_event_receipts_v2
  set processing_state='processed',outcome_code='applied',processed_at=now()
  where id=v_receipt_id;

  return query select 'processed'::text,v_receipt_id,'applied'::text;
end
$$;

revoke all on function private.ingest_rewardful_event_v1(text,text,text,bytea,jsonb)
  from public,anon,authenticated;
grant execute on function private.ingest_rewardful_event_v1(text,text,text,bytea,jsonb)
  to service_role;

       or p_normalized_event->>'currency' is null
       or (p_normalized_event->>'currency') !~ '^[A-Z]{3}
      raise exception 'rewardful_sale_invalid_financial_fields';
    end if;

    v_amount := (p_normalized_event->>'amount_minor')::bigint;
    v_currency := p_normalized_event->>'currency';
    v_scale := (p_normalized_event->>'minor_unit_scale')::smallint;

    select * into v_attribution
    from private.affiliate_provider_referral_attributions a
    where a.provider_id=v_provider
      and a.provider_referral_id=p_normalized_event->>'provider_referral_id'
      and a.verification_state='verified'
    for key share;

    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='verified_referral_mapping_missing',
          processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,
        'verified_referral_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_provider_sales(
      provider_id,provider_sale_id,referral_attribution_id,click_id,
      workspace_id,direction_id,amount_minor,currency,minor_unit_scale,
      provider_state,occurred_at,provider_updated_at
    ) values (
      v_provider,p_normalized_event->>'provider_sale_id',v_attribution.id,
      v_attribution.click_id,v_attribution.workspace_id,v_attribution.direction_id,
      v_amount,v_currency,v_scale,p_normalized_event->>'provider_state',
      nullif(p_normalized_event->>'occurred_at','')::timestamptz,
      nullif(p_normalized_event->>'provider_updated_at','')::timestamptz
    )
    on conflict(provider_id,provider_sale_id) do nothing
    returning id into v_sale_id;

    if v_sale_id is null then
      select * into v_sale from private.affiliate_provider_sales s
      where s.provider_id=v_provider
        and s.provider_sale_id=p_normalized_event->>'provider_sale_id'
      for update;
      if v_sale.amount_minor<>v_amount or v_sale.currency<>v_currency
         or v_sale.minor_unit_scale<>v_scale
         or v_sale.referral_attribution_id<>v_attribution.id then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='sale_financial_basis_or_attribution_conflict',
            processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,
          'sale_financial_basis_or_attribution_conflict'::text;
        return;
      end if;
      v_sale_id:=v_sale.id;
    end if;

    for v_item in select value from jsonb_array_elements(
      coalesce(p_normalized_event->'commissions','[]'::jsonb)
    )
    loop
      v_count:=v_count+1;
      if jsonb_typeof(v_item)<>'object'
         or (v_item - array['provider_commission_id','amount_minor','currency',
                           'minor_unit_scale','provider_state'])<>'{}'::jsonb
         or nullif(v_item->>'provider_commission_id','') is null
         or length(v_item->>'provider_commission_id')>180
         or (v_item->>'amount_minor') !~ '^[0-9]{1,18}$'
         or (v_item->>'minor_unit_scale') !~ '^[0-6]$'
         or (v_item->>'currency') !~ '^[A-Z]{3}$'
         or nullif(v_item->>'provider_state','') is null then
        raise exception 'rewardful_commission_invalid_normalized_fields';
      end if;

      insert into private.affiliate_provider_commissions(
        sale_id,provider_id,provider_commission_id,amount_minor,currency,
        minor_unit_scale,provider_state
      ) values (
        v_sale_id,v_provider,v_item->>'provider_commission_id',
        (v_item->>'amount_minor')::bigint,v_item->>'currency',
        (v_item->>'minor_unit_scale')::smallint,v_item->>'provider_state'
      ) on conflict(provider_id,provider_commission_id) do nothing
      returning id into v_commission_id;

      if v_commission_id is null then
        select * into v_commission from private.affiliate_provider_commissions c
        where c.provider_id=v_provider
          and c.provider_commission_id=v_item->>'provider_commission_id'
        for update;
        if v_commission.sale_id<>v_sale_id
           or v_commission.amount_minor<>(v_item->>'amount_minor')::bigint
           or v_commission.currency<>v_item->>'currency'
           or v_commission.minor_unit_scale<>(v_item->>'minor_unit_scale')::smallint then
          raise exception 'rewardful_commission_financial_basis_conflict';
        end if;
      end if;
    end loop;

  elsif v_kind='sale_adjustment' then
    if (p_normalized_event - array[
      'kind','provider_sale_id','provider_adjustment_id','adjustment_type',
      'amount_minor','currency','minor_unit_scale','effective_at'
    ]) <> '{}'::jsonb then
      raise exception 'rewardful_sale_adjustment_unknown_fields';
    end if;
    if nullif(p_normalized_event->>'provider_sale_id','') is null
       or nullif(p_normalized_event->>'provider_adjustment_id','') is null
       or p_normalized_event->>'adjustment_type' not in ('refund','reversal','correction')
       or (p_normalized_event->>'amount_minor') !~ '^[1-9][0-9]{0,17}$'
       or (p_normalized_event->>'currency') !~ '^[A-Z]{3}$'
       or (p_normalized_event->>'minor_unit_scale') !~ '^[0-6]$' then
      raise exception 'rewardful_sale_adjustment_invalid_fields';
    end if;

    select * into v_sale from private.affiliate_provider_sales s
    where s.provider_id=v_provider and s.provider_sale_id=p_normalized_event->>'provider_sale_id'
    for key share;
    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='sale_mapping_missing',processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,'sale_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_sale_adjustments(
      sale_id,provider_id,provider_adjustment_id,adjustment_type,amount_minor,
      currency,minor_unit_scale,source_event_id,effective_at
    ) values (
      v_sale.id,v_provider,p_normalized_event->>'provider_adjustment_id',
      p_normalized_event->>'adjustment_type',(p_normalized_event->>'amount_minor')::bigint,
      p_normalized_event->>'currency',(p_normalized_event->>'minor_unit_scale')::smallint,
      p_provider_event_id,nullif(p_normalized_event->>'effective_at','')::timestamptz
    ) on conflict(provider_id,provider_adjustment_id) do nothing
    returning id into v_adjustment_id;

    if v_adjustment_id is null then
      select * into v_existing_sale_adjustment
      from private.affiliate_sale_adjustments a
      where a.provider_id=v_provider
        and a.provider_adjustment_id=p_normalized_event->>'provider_adjustment_id'
      for key share;
      if v_existing_sale_adjustment.sale_id<>v_sale.id
         or v_existing_sale_adjustment.adjustment_type<>p_normalized_event->>'adjustment_type'
         or v_existing_sale_adjustment.amount_minor<>(p_normalized_event->>'amount_minor')::bigint
         or v_existing_sale_adjustment.currency<>p_normalized_event->>'currency'
         or v_existing_sale_adjustment.minor_unit_scale<>(p_normalized_event->>'minor_unit_scale')::smallint then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='sale_adjustment_identity_conflict',processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,'sale_adjustment_identity_conflict'::text;
        return;
      end if;
    end if;

  elsif v_kind='commission_adjustment' then
    if (p_normalized_event - array[
      'kind','provider_commission_id','provider_adjustment_id','adjustment_type',
      'amount_minor','currency','minor_unit_scale','provider_state','effective_at'
    ]) <> '{}'::jsonb then
      raise exception 'rewardful_commission_adjustment_unknown_fields';
    end if;
    if nullif(p_normalized_event->>'provider_commission_id','') is null
       or nullif(p_normalized_event->>'provider_adjustment_id','') is null
       or p_normalized_event->>'adjustment_type' not in ('refund','reversal','correction')
       or (p_normalized_event->>'amount_minor') !~ '^[1-9][0-9]{0,17}$'
       or (p_normalized_event->>'currency') !~ '^[A-Z]{3}$'
       or (p_normalized_event->>'minor_unit_scale') !~ '^[0-6]$' then
      raise exception 'rewardful_commission_adjustment_invalid_fields';
    end if;

    select * into v_commission from private.affiliate_provider_commissions c
    where c.provider_id=v_provider
      and c.provider_commission_id=p_normalized_event->>'provider_commission_id'
    for key share;
    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='commission_mapping_missing',processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,'commission_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_commission_adjustments(
      commission_id,provider_id,provider_adjustment_id,adjustment_type,amount_minor,
      currency,minor_unit_scale,provider_state,source_event_id,effective_at
    ) values (
      v_commission.id,v_provider,p_normalized_event->>'provider_adjustment_id',
      p_normalized_event->>'adjustment_type',(p_normalized_event->>'amount_minor')::bigint,
      p_normalized_event->>'currency',(p_normalized_event->>'minor_unit_scale')::smallint,
      p_normalized_event->>'provider_state',p_provider_event_id,
      nullif(p_normalized_event->>'effective_at','')::timestamptz
    ) on conflict(provider_id,provider_adjustment_id) do nothing
    returning id into v_adjustment_id;

    if v_adjustment_id is null then
      select * into v_existing_commission_adjustment
      from private.affiliate_commission_adjustments a
      where a.provider_id=v_provider
        and a.provider_adjustment_id=p_normalized_event->>'provider_adjustment_id'
      for key share;
      if v_existing_commission_adjustment.commission_id<>v_commission.id
         or v_existing_commission_adjustment.adjustment_type<>p_normalized_event->>'adjustment_type'
         or v_existing_commission_adjustment.amount_minor<>(p_normalized_event->>'amount_minor')::bigint
         or v_existing_commission_adjustment.currency<>p_normalized_event->>'currency'
         or v_existing_commission_adjustment.minor_unit_scale<>(p_normalized_event->>'minor_unit_scale')::smallint then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='commission_adjustment_identity_conflict',processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,'commission_adjustment_identity_conflict'::text;
        return;
      end if;
    end if;
  end if;

  update private.affiliate_provider_event_receipts_v2
  set processing_state='processed',outcome_code='applied',processed_at=now()
  where id=v_receipt_id;

  return query select 'processed'::text,v_receipt_id,'applied'::text;
end
$$;

revoke all on function private.ingest_rewardful_event_v1(text,text,text,bytea,jsonb)
  from public,anon,authenticated;
grant execute on function private.ingest_rewardful_event_v1(text,text,text,bytea,jsonb)
  to service_role;

       or nullif(p_normalized_event->>'provider_state','') is null then
      raise exception 'rewardful_sale_invalid_financial_fields';
    end if;

    v_amount := (p_normalized_event->>'amount_minor')::bigint;
    v_currency := p_normalized_event->>'currency';
    v_scale := (p_normalized_event->>'minor_unit_scale')::smallint;

    select * into v_attribution
    from private.affiliate_provider_referral_attributions a
    where a.provider_id=v_provider
      and a.provider_referral_id=p_normalized_event->>'provider_referral_id'
      and a.verification_state='verified'
    for key share;

    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='verified_referral_mapping_missing',
          processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,
        'verified_referral_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_provider_sales(
      provider_id,provider_sale_id,referral_attribution_id,click_id,
      workspace_id,direction_id,amount_minor,currency,minor_unit_scale,
      provider_state,occurred_at,provider_updated_at
    ) values (
      v_provider,p_normalized_event->>'provider_sale_id',v_attribution.id,
      v_attribution.click_id,v_attribution.workspace_id,v_attribution.direction_id,
      v_amount,v_currency,v_scale,p_normalized_event->>'provider_state',
      nullif(p_normalized_event->>'occurred_at','')::timestamptz,
      nullif(p_normalized_event->>'provider_updated_at','')::timestamptz
    )
    on conflict(provider_id,provider_sale_id) do nothing
    returning id into v_sale_id;

    if v_sale_id is null then
      select * into v_sale from private.affiliate_provider_sales s
      where s.provider_id=v_provider
        and s.provider_sale_id=p_normalized_event->>'provider_sale_id'
      for update;
      if v_sale.amount_minor<>v_amount or v_sale.currency<>v_currency
         or v_sale.minor_unit_scale<>v_scale
         or v_sale.referral_attribution_id<>v_attribution.id then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='sale_financial_basis_or_attribution_conflict',
            processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,
          'sale_financial_basis_or_attribution_conflict'::text;
        return;
      end if;
      v_sale_id:=v_sale.id;
    end if;

    for v_item in select value from jsonb_array_elements(
      coalesce(p_normalized_event->'commissions','[]'::jsonb)
    )
    loop
      v_count:=v_count+1;
      if jsonb_typeof(v_item)<>'object'
         or (v_item - array['provider_commission_id','amount_minor','currency',
                           'minor_unit_scale','provider_state'])<>'{}'::jsonb
         or nullif(v_item->>'provider_commission_id','') is null
         or length(v_item->>'provider_commission_id')>180
         or (v_item->>'amount_minor') !~ '^[0-9]{1,18}$'
         or (v_item->>'minor_unit_scale') !~ '^[0-6]$'
         or (v_item->>'currency') !~ '^[A-Z]{3}$'
         or nullif(v_item->>'provider_state','') is null then
        raise exception 'rewardful_commission_invalid_normalized_fields';
      end if;

      insert into private.affiliate_provider_commissions(
        sale_id,provider_id,provider_commission_id,amount_minor,currency,
        minor_unit_scale,provider_state
      ) values (
        v_sale_id,v_provider,v_item->>'provider_commission_id',
        (v_item->>'amount_minor')::bigint,v_item->>'currency',
        (v_item->>'minor_unit_scale')::smallint,v_item->>'provider_state'
      ) on conflict(provider_id,provider_commission_id) do nothing
      returning id into v_commission_id;

      if v_commission_id is null then
        select * into v_commission from private.affiliate_provider_commissions c
        where c.provider_id=v_provider
          and c.provider_commission_id=v_item->>'provider_commission_id'
        for update;
        if v_commission.sale_id<>v_sale_id
           or v_commission.amount_minor<>(v_item->>'amount_minor')::bigint
           or v_commission.currency<>v_item->>'currency'
           or v_commission.minor_unit_scale<>(v_item->>'minor_unit_scale')::smallint then
          raise exception 'rewardful_commission_financial_basis_conflict';
        end if;
      end if;
    end loop;

  elsif v_kind='sale_adjustment' then
    if (p_normalized_event - array[
      'kind','provider_sale_id','provider_adjustment_id','adjustment_type',
      'amount_minor','currency','minor_unit_scale','effective_at'
    ]) <> '{}'::jsonb then
      raise exception 'rewardful_sale_adjustment_unknown_fields';
    end if;
    if nullif(p_normalized_event->>'provider_sale_id','') is null
       or nullif(p_normalized_event->>'provider_adjustment_id','') is null
       or p_normalized_event->>'adjustment_type' not in ('refund','reversal','correction')
       or (p_normalized_event->>'amount_minor') !~ '^[1-9][0-9]{0,17}$'
       or (p_normalized_event->>'currency') !~ '^[A-Z]{3}$'
       or (p_normalized_event->>'minor_unit_scale') !~ '^[0-6]$' then
      raise exception 'rewardful_sale_adjustment_invalid_fields';
    end if;

    select * into v_sale from private.affiliate_provider_sales s
    where s.provider_id=v_provider and s.provider_sale_id=p_normalized_event->>'provider_sale_id'
    for key share;
    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='sale_mapping_missing',processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,'sale_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_sale_adjustments(
      sale_id,provider_id,provider_adjustment_id,adjustment_type,amount_minor,
      currency,minor_unit_scale,source_event_id,effective_at
    ) values (
      v_sale.id,v_provider,p_normalized_event->>'provider_adjustment_id',
      p_normalized_event->>'adjustment_type',(p_normalized_event->>'amount_minor')::bigint,
      p_normalized_event->>'currency',(p_normalized_event->>'minor_unit_scale')::smallint,
      p_provider_event_id,nullif(p_normalized_event->>'effective_at','')::timestamptz
    ) on conflict(provider_id,provider_adjustment_id) do nothing
    returning id into v_adjustment_id;

    if v_adjustment_id is null then
      select * into v_existing_sale_adjustment
      from private.affiliate_sale_adjustments a
      where a.provider_id=v_provider
        and a.provider_adjustment_id=p_normalized_event->>'provider_adjustment_id'
      for key share;
      if v_existing_sale_adjustment.sale_id<>v_sale.id
         or v_existing_sale_adjustment.adjustment_type<>p_normalized_event->>'adjustment_type'
         or v_existing_sale_adjustment.amount_minor<>(p_normalized_event->>'amount_minor')::bigint
         or v_existing_sale_adjustment.currency<>p_normalized_event->>'currency'
         or v_existing_sale_adjustment.minor_unit_scale<>(p_normalized_event->>'minor_unit_scale')::smallint then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='sale_adjustment_identity_conflict',processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,'sale_adjustment_identity_conflict'::text;
        return;
      end if;
    end if;

  elsif v_kind='commission_adjustment' then
    if (p_normalized_event - array[
      'kind','provider_commission_id','provider_adjustment_id','adjustment_type',
      'amount_minor','currency','minor_unit_scale','provider_state','effective_at'
    ]) <> '{}'::jsonb then
      raise exception 'rewardful_commission_adjustment_unknown_fields';
    end if;
    if nullif(p_normalized_event->>'provider_commission_id','') is null
       or nullif(p_normalized_event->>'provider_adjustment_id','') is null
       or p_normalized_event->>'adjustment_type' not in ('refund','reversal','correction')
       or (p_normalized_event->>'amount_minor') !~ '^[1-9][0-9]{0,17}$'
       or (p_normalized_event->>'currency') !~ '^[A-Z]{3}$'
       or (p_normalized_event->>'minor_unit_scale') !~ '^[0-6]$' then
      raise exception 'rewardful_commission_adjustment_invalid_fields';
    end if;

    select * into v_commission from private.affiliate_provider_commissions c
    where c.provider_id=v_provider
      and c.provider_commission_id=p_normalized_event->>'provider_commission_id'
    for key share;
    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='commission_mapping_missing',processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,'commission_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_commission_adjustments(
      commission_id,provider_id,provider_adjustment_id,adjustment_type,amount_minor,
      currency,minor_unit_scale,provider_state,source_event_id,effective_at
    ) values (
      v_commission.id,v_provider,p_normalized_event->>'provider_adjustment_id',
      p_normalized_event->>'adjustment_type',(p_normalized_event->>'amount_minor')::bigint,
      p_normalized_event->>'currency',(p_normalized_event->>'minor_unit_scale')::smallint,
      p_normalized_event->>'provider_state',p_provider_event_id,
      nullif(p_normalized_event->>'effective_at','')::timestamptz
    ) on conflict(provider_id,provider_adjustment_id) do nothing
    returning id into v_adjustment_id;

    if v_adjustment_id is null then
      select * into v_existing_commission_adjustment
      from private.affiliate_commission_adjustments a
      where a.provider_id=v_provider
        and a.provider_adjustment_id=p_normalized_event->>'provider_adjustment_id'
      for key share;
      if v_existing_commission_adjustment.commission_id<>v_commission.id
         or v_existing_commission_adjustment.adjustment_type<>p_normalized_event->>'adjustment_type'
         or v_existing_commission_adjustment.amount_minor<>(p_normalized_event->>'amount_minor')::bigint
         or v_existing_commission_adjustment.currency<>p_normalized_event->>'currency'
         or v_existing_commission_adjustment.minor_unit_scale<>(p_normalized_event->>'minor_unit_scale')::smallint then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='commission_adjustment_identity_conflict',processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,'commission_adjustment_identity_conflict'::text;
        return;
      end if;
    end if;
  end if;

  update private.affiliate_provider_event_receipts_v2
  set processing_state='processed',outcome_code='applied',processed_at=now()
  where id=v_receipt_id;

  return query select 'processed'::text,v_receipt_id,'applied'::text;
end
$$;

revoke all on function private.ingest_rewardful_event_v1(text,text,text,bytea,jsonb)
  from public,anon,authenticated;
grant execute on function private.ingest_rewardful_event_v1(text,text,text,bytea,jsonb)
  to service_role;

         or v_item->>'currency' is null
         or (v_item->>'currency') !~ '^[A-Z]{3}
        raise exception 'rewardful_commission_invalid_normalized_fields';
      end if;

      insert into private.affiliate_provider_commissions(
        sale_id,provider_id,provider_commission_id,amount_minor,currency,
        minor_unit_scale,provider_state
      ) values (
        v_sale_id,v_provider,v_item->>'provider_commission_id',
        (v_item->>'amount_minor')::bigint,v_item->>'currency',
        (v_item->>'minor_unit_scale')::smallint,v_item->>'provider_state'
      ) on conflict(provider_id,provider_commission_id) do nothing
      returning id into v_commission_id;

      if v_commission_id is null then
        select * into v_commission from private.affiliate_provider_commissions c
        where c.provider_id=v_provider
          and c.provider_commission_id=v_item->>'provider_commission_id'
        for update;
        if v_commission.sale_id<>v_sale_id
           or v_commission.amount_minor<>(v_item->>'amount_minor')::bigint
           or v_commission.currency<>v_item->>'currency'
           or v_commission.minor_unit_scale<>(v_item->>'minor_unit_scale')::smallint then
          raise exception 'rewardful_commission_financial_basis_conflict';
        end if;
      end if;
    end loop;

  elsif v_kind='sale_adjustment' then
    if (p_normalized_event - array[
      'kind','provider_sale_id','provider_adjustment_id','adjustment_type',
      'amount_minor','currency','minor_unit_scale','effective_at'
    ]) <> '{}'::jsonb then
      raise exception 'rewardful_sale_adjustment_unknown_fields';
    end if;
    if nullif(p_normalized_event->>'provider_sale_id','') is null
       or nullif(p_normalized_event->>'provider_adjustment_id','') is null
       or p_normalized_event->>'adjustment_type' not in ('refund','reversal','correction')
       or (p_normalized_event->>'amount_minor') !~ '^[1-9][0-9]{0,17}$'
       or (p_normalized_event->>'currency') !~ '^[A-Z]{3}$'
       or (p_normalized_event->>'minor_unit_scale') !~ '^[0-6]$' then
      raise exception 'rewardful_sale_adjustment_invalid_fields';
    end if;

    select * into v_sale from private.affiliate_provider_sales s
    where s.provider_id=v_provider and s.provider_sale_id=p_normalized_event->>'provider_sale_id'
    for key share;
    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='sale_mapping_missing',processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,'sale_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_sale_adjustments(
      sale_id,provider_id,provider_adjustment_id,adjustment_type,amount_minor,
      currency,minor_unit_scale,source_event_id,effective_at
    ) values (
      v_sale.id,v_provider,p_normalized_event->>'provider_adjustment_id',
      p_normalized_event->>'adjustment_type',(p_normalized_event->>'amount_minor')::bigint,
      p_normalized_event->>'currency',(p_normalized_event->>'minor_unit_scale')::smallint,
      p_provider_event_id,nullif(p_normalized_event->>'effective_at','')::timestamptz
    ) on conflict(provider_id,provider_adjustment_id) do nothing
    returning id into v_adjustment_id;

    if v_adjustment_id is null then
      select * into v_existing_sale_adjustment
      from private.affiliate_sale_adjustments a
      where a.provider_id=v_provider
        and a.provider_adjustment_id=p_normalized_event->>'provider_adjustment_id'
      for key share;
      if v_existing_sale_adjustment.sale_id<>v_sale.id
         or v_existing_sale_adjustment.adjustment_type<>p_normalized_event->>'adjustment_type'
         or v_existing_sale_adjustment.amount_minor<>(p_normalized_event->>'amount_minor')::bigint
         or v_existing_sale_adjustment.currency<>p_normalized_event->>'currency'
         or v_existing_sale_adjustment.minor_unit_scale<>(p_normalized_event->>'minor_unit_scale')::smallint then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='sale_adjustment_identity_conflict',processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,'sale_adjustment_identity_conflict'::text;
        return;
      end if;
    end if;

  elsif v_kind='commission_adjustment' then
    if (p_normalized_event - array[
      'kind','provider_commission_id','provider_adjustment_id','adjustment_type',
      'amount_minor','currency','minor_unit_scale','provider_state','effective_at'
    ]) <> '{}'::jsonb then
      raise exception 'rewardful_commission_adjustment_unknown_fields';
    end if;
    if nullif(p_normalized_event->>'provider_commission_id','') is null
       or nullif(p_normalized_event->>'provider_adjustment_id','') is null
       or p_normalized_event->>'adjustment_type' not in ('refund','reversal','correction')
       or (p_normalized_event->>'amount_minor') !~ '^[1-9][0-9]{0,17}$'
       or (p_normalized_event->>'currency') !~ '^[A-Z]{3}$'
       or (p_normalized_event->>'minor_unit_scale') !~ '^[0-6]$' then
      raise exception 'rewardful_commission_adjustment_invalid_fields';
    end if;

    select * into v_commission from private.affiliate_provider_commissions c
    where c.provider_id=v_provider
      and c.provider_commission_id=p_normalized_event->>'provider_commission_id'
    for key share;
    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='commission_mapping_missing',processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,'commission_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_commission_adjustments(
      commission_id,provider_id,provider_adjustment_id,adjustment_type,amount_minor,
      currency,minor_unit_scale,provider_state,source_event_id,effective_at
    ) values (
      v_commission.id,v_provider,p_normalized_event->>'provider_adjustment_id',
      p_normalized_event->>'adjustment_type',(p_normalized_event->>'amount_minor')::bigint,
      p_normalized_event->>'currency',(p_normalized_event->>'minor_unit_scale')::smallint,
      p_normalized_event->>'provider_state',p_provider_event_id,
      nullif(p_normalized_event->>'effective_at','')::timestamptz
    ) on conflict(provider_id,provider_adjustment_id) do nothing
    returning id into v_adjustment_id;

    if v_adjustment_id is null then
      select * into v_existing_commission_adjustment
      from private.affiliate_commission_adjustments a
      where a.provider_id=v_provider
        and a.provider_adjustment_id=p_normalized_event->>'provider_adjustment_id'
      for key share;
      if v_existing_commission_adjustment.commission_id<>v_commission.id
         or v_existing_commission_adjustment.adjustment_type<>p_normalized_event->>'adjustment_type'
         or v_existing_commission_adjustment.amount_minor<>(p_normalized_event->>'amount_minor')::bigint
         or v_existing_commission_adjustment.currency<>p_normalized_event->>'currency'
         or v_existing_commission_adjustment.minor_unit_scale<>(p_normalized_event->>'minor_unit_scale')::smallint then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='commission_adjustment_identity_conflict',processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,'commission_adjustment_identity_conflict'::text;
        return;
      end if;
    end if;
  end if;

  update private.affiliate_provider_event_receipts_v2
  set processing_state='processed',outcome_code='applied',processed_at=now()
  where id=v_receipt_id;

  return query select 'processed'::text,v_receipt_id,'applied'::text;
end
$$;

revoke all on function private.ingest_rewardful_event_v1(text,text,text,bytea,jsonb)
  from public,anon,authenticated;
grant execute on function private.ingest_rewardful_event_v1(text,text,text,bytea,jsonb)
  to service_role;

       or p_normalized_event->>'minor_unit_scale' is null
       or (p_normalized_event->>'minor_unit_scale') !~ '^[0-6]
      raise exception 'rewardful_sale_invalid_financial_fields';
    end if;

    v_amount := (p_normalized_event->>'amount_minor')::bigint;
    v_currency := p_normalized_event->>'currency';
    v_scale := (p_normalized_event->>'minor_unit_scale')::smallint;

    select * into v_attribution
    from private.affiliate_provider_referral_attributions a
    where a.provider_id=v_provider
      and a.provider_referral_id=p_normalized_event->>'provider_referral_id'
      and a.verification_state='verified'
    for key share;

    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='verified_referral_mapping_missing',
          processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,
        'verified_referral_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_provider_sales(
      provider_id,provider_sale_id,referral_attribution_id,click_id,
      workspace_id,direction_id,amount_minor,currency,minor_unit_scale,
      provider_state,occurred_at,provider_updated_at
    ) values (
      v_provider,p_normalized_event->>'provider_sale_id',v_attribution.id,
      v_attribution.click_id,v_attribution.workspace_id,v_attribution.direction_id,
      v_amount,v_currency,v_scale,p_normalized_event->>'provider_state',
      nullif(p_normalized_event->>'occurred_at','')::timestamptz,
      nullif(p_normalized_event->>'provider_updated_at','')::timestamptz
    )
    on conflict(provider_id,provider_sale_id) do nothing
    returning id into v_sale_id;

    if v_sale_id is null then
      select * into v_sale from private.affiliate_provider_sales s
      where s.provider_id=v_provider
        and s.provider_sale_id=p_normalized_event->>'provider_sale_id'
      for update;
      if v_sale.amount_minor<>v_amount or v_sale.currency<>v_currency
         or v_sale.minor_unit_scale<>v_scale
         or v_sale.referral_attribution_id<>v_attribution.id then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='sale_financial_basis_or_attribution_conflict',
            processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,
          'sale_financial_basis_or_attribution_conflict'::text;
        return;
      end if;
      v_sale_id:=v_sale.id;
    end if;

    for v_item in select value from jsonb_array_elements(
      coalesce(p_normalized_event->'commissions','[]'::jsonb)
    )
    loop
      v_count:=v_count+1;
      if jsonb_typeof(v_item)<>'object'
         or (v_item - array['provider_commission_id','amount_minor','currency',
                           'minor_unit_scale','provider_state'])<>'{}'::jsonb
         or nullif(v_item->>'provider_commission_id','') is null
         or length(v_item->>'provider_commission_id')>180
         or (v_item->>'amount_minor') !~ '^[0-9]{1,18}$'
         or (v_item->>'minor_unit_scale') !~ '^[0-6]$'
         or (v_item->>'currency') !~ '^[A-Z]{3}$'
         or nullif(v_item->>'provider_state','') is null then
        raise exception 'rewardful_commission_invalid_normalized_fields';
      end if;

      insert into private.affiliate_provider_commissions(
        sale_id,provider_id,provider_commission_id,amount_minor,currency,
        minor_unit_scale,provider_state
      ) values (
        v_sale_id,v_provider,v_item->>'provider_commission_id',
        (v_item->>'amount_minor')::bigint,v_item->>'currency',
        (v_item->>'minor_unit_scale')::smallint,v_item->>'provider_state'
      ) on conflict(provider_id,provider_commission_id) do nothing
      returning id into v_commission_id;

      if v_commission_id is null then
        select * into v_commission from private.affiliate_provider_commissions c
        where c.provider_id=v_provider
          and c.provider_commission_id=v_item->>'provider_commission_id'
        for update;
        if v_commission.sale_id<>v_sale_id
           or v_commission.amount_minor<>(v_item->>'amount_minor')::bigint
           or v_commission.currency<>v_item->>'currency'
           or v_commission.minor_unit_scale<>(v_item->>'minor_unit_scale')::smallint then
          raise exception 'rewardful_commission_financial_basis_conflict';
        end if;
      end if;
    end loop;

  elsif v_kind='sale_adjustment' then
    if (p_normalized_event - array[
      'kind','provider_sale_id','provider_adjustment_id','adjustment_type',
      'amount_minor','currency','minor_unit_scale','effective_at'
    ]) <> '{}'::jsonb then
      raise exception 'rewardful_sale_adjustment_unknown_fields';
    end if;
    if nullif(p_normalized_event->>'provider_sale_id','') is null
       or nullif(p_normalized_event->>'provider_adjustment_id','') is null
       or p_normalized_event->>'adjustment_type' not in ('refund','reversal','correction')
       or (p_normalized_event->>'amount_minor') !~ '^[1-9][0-9]{0,17}$'
       or (p_normalized_event->>'currency') !~ '^[A-Z]{3}$'
       or (p_normalized_event->>'minor_unit_scale') !~ '^[0-6]$' then
      raise exception 'rewardful_sale_adjustment_invalid_fields';
    end if;

    select * into v_sale from private.affiliate_provider_sales s
    where s.provider_id=v_provider and s.provider_sale_id=p_normalized_event->>'provider_sale_id'
    for key share;
    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='sale_mapping_missing',processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,'sale_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_sale_adjustments(
      sale_id,provider_id,provider_adjustment_id,adjustment_type,amount_minor,
      currency,minor_unit_scale,source_event_id,effective_at
    ) values (
      v_sale.id,v_provider,p_normalized_event->>'provider_adjustment_id',
      p_normalized_event->>'adjustment_type',(p_normalized_event->>'amount_minor')::bigint,
      p_normalized_event->>'currency',(p_normalized_event->>'minor_unit_scale')::smallint,
      p_provider_event_id,nullif(p_normalized_event->>'effective_at','')::timestamptz
    ) on conflict(provider_id,provider_adjustment_id) do nothing
    returning id into v_adjustment_id;

    if v_adjustment_id is null then
      select * into v_existing_sale_adjustment
      from private.affiliate_sale_adjustments a
      where a.provider_id=v_provider
        and a.provider_adjustment_id=p_normalized_event->>'provider_adjustment_id'
      for key share;
      if v_existing_sale_adjustment.sale_id<>v_sale.id
         or v_existing_sale_adjustment.adjustment_type<>p_normalized_event->>'adjustment_type'
         or v_existing_sale_adjustment.amount_minor<>(p_normalized_event->>'amount_minor')::bigint
         or v_existing_sale_adjustment.currency<>p_normalized_event->>'currency'
         or v_existing_sale_adjustment.minor_unit_scale<>(p_normalized_event->>'minor_unit_scale')::smallint then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='sale_adjustment_identity_conflict',processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,'sale_adjustment_identity_conflict'::text;
        return;
      end if;
    end if;

  elsif v_kind='commission_adjustment' then
    if (p_normalized_event - array[
      'kind','provider_commission_id','provider_adjustment_id','adjustment_type',
      'amount_minor','currency','minor_unit_scale','provider_state','effective_at'
    ]) <> '{}'::jsonb then
      raise exception 'rewardful_commission_adjustment_unknown_fields';
    end if;
    if nullif(p_normalized_event->>'provider_commission_id','') is null
       or nullif(p_normalized_event->>'provider_adjustment_id','') is null
       or p_normalized_event->>'adjustment_type' not in ('refund','reversal','correction')
       or (p_normalized_event->>'amount_minor') !~ '^[1-9][0-9]{0,17}$'
       or (p_normalized_event->>'currency') !~ '^[A-Z]{3}$'
       or (p_normalized_event->>'minor_unit_scale') !~ '^[0-6]$' then
      raise exception 'rewardful_commission_adjustment_invalid_fields';
    end if;

    select * into v_commission from private.affiliate_provider_commissions c
    where c.provider_id=v_provider
      and c.provider_commission_id=p_normalized_event->>'provider_commission_id'
    for key share;
    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='commission_mapping_missing',processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,'commission_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_commission_adjustments(
      commission_id,provider_id,provider_adjustment_id,adjustment_type,amount_minor,
      currency,minor_unit_scale,provider_state,source_event_id,effective_at
    ) values (
      v_commission.id,v_provider,p_normalized_event->>'provider_adjustment_id',
      p_normalized_event->>'adjustment_type',(p_normalized_event->>'amount_minor')::bigint,
      p_normalized_event->>'currency',(p_normalized_event->>'minor_unit_scale')::smallint,
      p_normalized_event->>'provider_state',p_provider_event_id,
      nullif(p_normalized_event->>'effective_at','')::timestamptz
    ) on conflict(provider_id,provider_adjustment_id) do nothing
    returning id into v_adjustment_id;

    if v_adjustment_id is null then
      select * into v_existing_commission_adjustment
      from private.affiliate_commission_adjustments a
      where a.provider_id=v_provider
        and a.provider_adjustment_id=p_normalized_event->>'provider_adjustment_id'
      for key share;
      if v_existing_commission_adjustment.commission_id<>v_commission.id
         or v_existing_commission_adjustment.adjustment_type<>p_normalized_event->>'adjustment_type'
         or v_existing_commission_adjustment.amount_minor<>(p_normalized_event->>'amount_minor')::bigint
         or v_existing_commission_adjustment.currency<>p_normalized_event->>'currency'
         or v_existing_commission_adjustment.minor_unit_scale<>(p_normalized_event->>'minor_unit_scale')::smallint then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='commission_adjustment_identity_conflict',processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,'commission_adjustment_identity_conflict'::text;
        return;
      end if;
    end if;
  end if;

  update private.affiliate_provider_event_receipts_v2
  set processing_state='processed',outcome_code='applied',processed_at=now()
  where id=v_receipt_id;

  return query select 'processed'::text,v_receipt_id,'applied'::text;
end
$$;

revoke all on function private.ingest_rewardful_event_v1(text,text,text,bytea,jsonb)
  from public,anon,authenticated;
grant execute on function private.ingest_rewardful_event_v1(text,text,text,bytea,jsonb)
  to service_role;

       or p_normalized_event->>'currency' is null
       or (p_normalized_event->>'currency') !~ '^[A-Z]{3}
      raise exception 'rewardful_sale_invalid_financial_fields';
    end if;

    v_amount := (p_normalized_event->>'amount_minor')::bigint;
    v_currency := p_normalized_event->>'currency';
    v_scale := (p_normalized_event->>'minor_unit_scale')::smallint;

    select * into v_attribution
    from private.affiliate_provider_referral_attributions a
    where a.provider_id=v_provider
      and a.provider_referral_id=p_normalized_event->>'provider_referral_id'
      and a.verification_state='verified'
    for key share;

    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='verified_referral_mapping_missing',
          processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,
        'verified_referral_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_provider_sales(
      provider_id,provider_sale_id,referral_attribution_id,click_id,
      workspace_id,direction_id,amount_minor,currency,minor_unit_scale,
      provider_state,occurred_at,provider_updated_at
    ) values (
      v_provider,p_normalized_event->>'provider_sale_id',v_attribution.id,
      v_attribution.click_id,v_attribution.workspace_id,v_attribution.direction_id,
      v_amount,v_currency,v_scale,p_normalized_event->>'provider_state',
      nullif(p_normalized_event->>'occurred_at','')::timestamptz,
      nullif(p_normalized_event->>'provider_updated_at','')::timestamptz
    )
    on conflict(provider_id,provider_sale_id) do nothing
    returning id into v_sale_id;

    if v_sale_id is null then
      select * into v_sale from private.affiliate_provider_sales s
      where s.provider_id=v_provider
        and s.provider_sale_id=p_normalized_event->>'provider_sale_id'
      for update;
      if v_sale.amount_minor<>v_amount or v_sale.currency<>v_currency
         or v_sale.minor_unit_scale<>v_scale
         or v_sale.referral_attribution_id<>v_attribution.id then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='sale_financial_basis_or_attribution_conflict',
            processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,
          'sale_financial_basis_or_attribution_conflict'::text;
        return;
      end if;
      v_sale_id:=v_sale.id;
    end if;

    for v_item in select value from jsonb_array_elements(
      coalesce(p_normalized_event->'commissions','[]'::jsonb)
    )
    loop
      v_count:=v_count+1;
      if jsonb_typeof(v_item)<>'object'
         or (v_item - array['provider_commission_id','amount_minor','currency',
                           'minor_unit_scale','provider_state'])<>'{}'::jsonb
         or nullif(v_item->>'provider_commission_id','') is null
         or length(v_item->>'provider_commission_id')>180
         or (v_item->>'amount_minor') !~ '^[0-9]{1,18}$'
         or (v_item->>'minor_unit_scale') !~ '^[0-6]$'
         or (v_item->>'currency') !~ '^[A-Z]{3}$'
         or nullif(v_item->>'provider_state','') is null then
        raise exception 'rewardful_commission_invalid_normalized_fields';
      end if;

      insert into private.affiliate_provider_commissions(
        sale_id,provider_id,provider_commission_id,amount_minor,currency,
        minor_unit_scale,provider_state
      ) values (
        v_sale_id,v_provider,v_item->>'provider_commission_id',
        (v_item->>'amount_minor')::bigint,v_item->>'currency',
        (v_item->>'minor_unit_scale')::smallint,v_item->>'provider_state'
      ) on conflict(provider_id,provider_commission_id) do nothing
      returning id into v_commission_id;

      if v_commission_id is null then
        select * into v_commission from private.affiliate_provider_commissions c
        where c.provider_id=v_provider
          and c.provider_commission_id=v_item->>'provider_commission_id'
        for update;
        if v_commission.sale_id<>v_sale_id
           or v_commission.amount_minor<>(v_item->>'amount_minor')::bigint
           or v_commission.currency<>v_item->>'currency'
           or v_commission.minor_unit_scale<>(v_item->>'minor_unit_scale')::smallint then
          raise exception 'rewardful_commission_financial_basis_conflict';
        end if;
      end if;
    end loop;

  elsif v_kind='sale_adjustment' then
    if (p_normalized_event - array[
      'kind','provider_sale_id','provider_adjustment_id','adjustment_type',
      'amount_minor','currency','minor_unit_scale','effective_at'
    ]) <> '{}'::jsonb then
      raise exception 'rewardful_sale_adjustment_unknown_fields';
    end if;
    if nullif(p_normalized_event->>'provider_sale_id','') is null
       or nullif(p_normalized_event->>'provider_adjustment_id','') is null
       or p_normalized_event->>'adjustment_type' not in ('refund','reversal','correction')
       or (p_normalized_event->>'amount_minor') !~ '^[1-9][0-9]{0,17}$'
       or (p_normalized_event->>'currency') !~ '^[A-Z]{3}$'
       or (p_normalized_event->>'minor_unit_scale') !~ '^[0-6]$' then
      raise exception 'rewardful_sale_adjustment_invalid_fields';
    end if;

    select * into v_sale from private.affiliate_provider_sales s
    where s.provider_id=v_provider and s.provider_sale_id=p_normalized_event->>'provider_sale_id'
    for key share;
    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='sale_mapping_missing',processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,'sale_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_sale_adjustments(
      sale_id,provider_id,provider_adjustment_id,adjustment_type,amount_minor,
      currency,minor_unit_scale,source_event_id,effective_at
    ) values (
      v_sale.id,v_provider,p_normalized_event->>'provider_adjustment_id',
      p_normalized_event->>'adjustment_type',(p_normalized_event->>'amount_minor')::bigint,
      p_normalized_event->>'currency',(p_normalized_event->>'minor_unit_scale')::smallint,
      p_provider_event_id,nullif(p_normalized_event->>'effective_at','')::timestamptz
    ) on conflict(provider_id,provider_adjustment_id) do nothing
    returning id into v_adjustment_id;

    if v_adjustment_id is null then
      select * into v_existing_sale_adjustment
      from private.affiliate_sale_adjustments a
      where a.provider_id=v_provider
        and a.provider_adjustment_id=p_normalized_event->>'provider_adjustment_id'
      for key share;
      if v_existing_sale_adjustment.sale_id<>v_sale.id
         or v_existing_sale_adjustment.adjustment_type<>p_normalized_event->>'adjustment_type'
         or v_existing_sale_adjustment.amount_minor<>(p_normalized_event->>'amount_minor')::bigint
         or v_existing_sale_adjustment.currency<>p_normalized_event->>'currency'
         or v_existing_sale_adjustment.minor_unit_scale<>(p_normalized_event->>'minor_unit_scale')::smallint then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='sale_adjustment_identity_conflict',processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,'sale_adjustment_identity_conflict'::text;
        return;
      end if;
    end if;

  elsif v_kind='commission_adjustment' then
    if (p_normalized_event - array[
      'kind','provider_commission_id','provider_adjustment_id','adjustment_type',
      'amount_minor','currency','minor_unit_scale','provider_state','effective_at'
    ]) <> '{}'::jsonb then
      raise exception 'rewardful_commission_adjustment_unknown_fields';
    end if;
    if nullif(p_normalized_event->>'provider_commission_id','') is null
       or nullif(p_normalized_event->>'provider_adjustment_id','') is null
       or p_normalized_event->>'adjustment_type' not in ('refund','reversal','correction')
       or (p_normalized_event->>'amount_minor') !~ '^[1-9][0-9]{0,17}$'
       or (p_normalized_event->>'currency') !~ '^[A-Z]{3}$'
       or (p_normalized_event->>'minor_unit_scale') !~ '^[0-6]$' then
      raise exception 'rewardful_commission_adjustment_invalid_fields';
    end if;

    select * into v_commission from private.affiliate_provider_commissions c
    where c.provider_id=v_provider
      and c.provider_commission_id=p_normalized_event->>'provider_commission_id'
    for key share;
    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='commission_mapping_missing',processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,'commission_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_commission_adjustments(
      commission_id,provider_id,provider_adjustment_id,adjustment_type,amount_minor,
      currency,minor_unit_scale,provider_state,source_event_id,effective_at
    ) values (
      v_commission.id,v_provider,p_normalized_event->>'provider_adjustment_id',
      p_normalized_event->>'adjustment_type',(p_normalized_event->>'amount_minor')::bigint,
      p_normalized_event->>'currency',(p_normalized_event->>'minor_unit_scale')::smallint,
      p_normalized_event->>'provider_state',p_provider_event_id,
      nullif(p_normalized_event->>'effective_at','')::timestamptz
    ) on conflict(provider_id,provider_adjustment_id) do nothing
    returning id into v_adjustment_id;

    if v_adjustment_id is null then
      select * into v_existing_commission_adjustment
      from private.affiliate_commission_adjustments a
      where a.provider_id=v_provider
        and a.provider_adjustment_id=p_normalized_event->>'provider_adjustment_id'
      for key share;
      if v_existing_commission_adjustment.commission_id<>v_commission.id
         or v_existing_commission_adjustment.adjustment_type<>p_normalized_event->>'adjustment_type'
         or v_existing_commission_adjustment.amount_minor<>(p_normalized_event->>'amount_minor')::bigint
         or v_existing_commission_adjustment.currency<>p_normalized_event->>'currency'
         or v_existing_commission_adjustment.minor_unit_scale<>(p_normalized_event->>'minor_unit_scale')::smallint then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='commission_adjustment_identity_conflict',processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,'commission_adjustment_identity_conflict'::text;
        return;
      end if;
    end if;
  end if;

  update private.affiliate_provider_event_receipts_v2
  set processing_state='processed',outcome_code='applied',processed_at=now()
  where id=v_receipt_id;

  return query select 'processed'::text,v_receipt_id,'applied'::text;
end
$$;

revoke all on function private.ingest_rewardful_event_v1(text,text,text,bytea,jsonb)
  from public,anon,authenticated;
grant execute on function private.ingest_rewardful_event_v1(text,text,text,bytea,jsonb)
  to service_role;

       or nullif(p_normalized_event->>'provider_state','') is null then
      raise exception 'rewardful_sale_invalid_financial_fields';
    end if;

    v_amount := (p_normalized_event->>'amount_minor')::bigint;
    v_currency := p_normalized_event->>'currency';
    v_scale := (p_normalized_event->>'minor_unit_scale')::smallint;

    select * into v_attribution
    from private.affiliate_provider_referral_attributions a
    where a.provider_id=v_provider
      and a.provider_referral_id=p_normalized_event->>'provider_referral_id'
      and a.verification_state='verified'
    for key share;

    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='verified_referral_mapping_missing',
          processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,
        'verified_referral_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_provider_sales(
      provider_id,provider_sale_id,referral_attribution_id,click_id,
      workspace_id,direction_id,amount_minor,currency,minor_unit_scale,
      provider_state,occurred_at,provider_updated_at
    ) values (
      v_provider,p_normalized_event->>'provider_sale_id',v_attribution.id,
      v_attribution.click_id,v_attribution.workspace_id,v_attribution.direction_id,
      v_amount,v_currency,v_scale,p_normalized_event->>'provider_state',
      nullif(p_normalized_event->>'occurred_at','')::timestamptz,
      nullif(p_normalized_event->>'provider_updated_at','')::timestamptz
    )
    on conflict(provider_id,provider_sale_id) do nothing
    returning id into v_sale_id;

    if v_sale_id is null then
      select * into v_sale from private.affiliate_provider_sales s
      where s.provider_id=v_provider
        and s.provider_sale_id=p_normalized_event->>'provider_sale_id'
      for update;
      if v_sale.amount_minor<>v_amount or v_sale.currency<>v_currency
         or v_sale.minor_unit_scale<>v_scale
         or v_sale.referral_attribution_id<>v_attribution.id then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='sale_financial_basis_or_attribution_conflict',
            processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,
          'sale_financial_basis_or_attribution_conflict'::text;
        return;
      end if;
      v_sale_id:=v_sale.id;
    end if;

    for v_item in select value from jsonb_array_elements(
      coalesce(p_normalized_event->'commissions','[]'::jsonb)
    )
    loop
      v_count:=v_count+1;
      if jsonb_typeof(v_item)<>'object'
         or (v_item - array['provider_commission_id','amount_minor','currency',
                           'minor_unit_scale','provider_state'])<>'{}'::jsonb
         or nullif(v_item->>'provider_commission_id','') is null
         or length(v_item->>'provider_commission_id')>180
         or (v_item->>'amount_minor') !~ '^[0-9]{1,18}$'
         or (v_item->>'minor_unit_scale') !~ '^[0-6]$'
         or (v_item->>'currency') !~ '^[A-Z]{3}$'
         or nullif(v_item->>'provider_state','') is null then
        raise exception 'rewardful_commission_invalid_normalized_fields';
      end if;

      insert into private.affiliate_provider_commissions(
        sale_id,provider_id,provider_commission_id,amount_minor,currency,
        minor_unit_scale,provider_state
      ) values (
        v_sale_id,v_provider,v_item->>'provider_commission_id',
        (v_item->>'amount_minor')::bigint,v_item->>'currency',
        (v_item->>'minor_unit_scale')::smallint,v_item->>'provider_state'
      ) on conflict(provider_id,provider_commission_id) do nothing
      returning id into v_commission_id;

      if v_commission_id is null then
        select * into v_commission from private.affiliate_provider_commissions c
        where c.provider_id=v_provider
          and c.provider_commission_id=v_item->>'provider_commission_id'
        for update;
        if v_commission.sale_id<>v_sale_id
           or v_commission.amount_minor<>(v_item->>'amount_minor')::bigint
           or v_commission.currency<>v_item->>'currency'
           or v_commission.minor_unit_scale<>(v_item->>'minor_unit_scale')::smallint then
          raise exception 'rewardful_commission_financial_basis_conflict';
        end if;
      end if;
    end loop;

  elsif v_kind='sale_adjustment' then
    if (p_normalized_event - array[
      'kind','provider_sale_id','provider_adjustment_id','adjustment_type',
      'amount_minor','currency','minor_unit_scale','effective_at'
    ]) <> '{}'::jsonb then
      raise exception 'rewardful_sale_adjustment_unknown_fields';
    end if;
    if nullif(p_normalized_event->>'provider_sale_id','') is null
       or nullif(p_normalized_event->>'provider_adjustment_id','') is null
       or p_normalized_event->>'adjustment_type' not in ('refund','reversal','correction')
       or (p_normalized_event->>'amount_minor') !~ '^[1-9][0-9]{0,17}$'
       or (p_normalized_event->>'currency') !~ '^[A-Z]{3}$'
       or (p_normalized_event->>'minor_unit_scale') !~ '^[0-6]$' then
      raise exception 'rewardful_sale_adjustment_invalid_fields';
    end if;

    select * into v_sale from private.affiliate_provider_sales s
    where s.provider_id=v_provider and s.provider_sale_id=p_normalized_event->>'provider_sale_id'
    for key share;
    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='sale_mapping_missing',processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,'sale_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_sale_adjustments(
      sale_id,provider_id,provider_adjustment_id,adjustment_type,amount_minor,
      currency,minor_unit_scale,source_event_id,effective_at
    ) values (
      v_sale.id,v_provider,p_normalized_event->>'provider_adjustment_id',
      p_normalized_event->>'adjustment_type',(p_normalized_event->>'amount_minor')::bigint,
      p_normalized_event->>'currency',(p_normalized_event->>'minor_unit_scale')::smallint,
      p_provider_event_id,nullif(p_normalized_event->>'effective_at','')::timestamptz
    ) on conflict(provider_id,provider_adjustment_id) do nothing
    returning id into v_adjustment_id;

    if v_adjustment_id is null then
      select * into v_existing_sale_adjustment
      from private.affiliate_sale_adjustments a
      where a.provider_id=v_provider
        and a.provider_adjustment_id=p_normalized_event->>'provider_adjustment_id'
      for key share;
      if v_existing_sale_adjustment.sale_id<>v_sale.id
         or v_existing_sale_adjustment.adjustment_type<>p_normalized_event->>'adjustment_type'
         or v_existing_sale_adjustment.amount_minor<>(p_normalized_event->>'amount_minor')::bigint
         or v_existing_sale_adjustment.currency<>p_normalized_event->>'currency'
         or v_existing_sale_adjustment.minor_unit_scale<>(p_normalized_event->>'minor_unit_scale')::smallint then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='sale_adjustment_identity_conflict',processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,'sale_adjustment_identity_conflict'::text;
        return;
      end if;
    end if;

  elsif v_kind='commission_adjustment' then
    if (p_normalized_event - array[
      'kind','provider_commission_id','provider_adjustment_id','adjustment_type',
      'amount_minor','currency','minor_unit_scale','provider_state','effective_at'
    ]) <> '{}'::jsonb then
      raise exception 'rewardful_commission_adjustment_unknown_fields';
    end if;
    if nullif(p_normalized_event->>'provider_commission_id','') is null
       or nullif(p_normalized_event->>'provider_adjustment_id','') is null
       or p_normalized_event->>'adjustment_type' not in ('refund','reversal','correction')
       or (p_normalized_event->>'amount_minor') !~ '^[1-9][0-9]{0,17}$'
       or (p_normalized_event->>'currency') !~ '^[A-Z]{3}$'
       or (p_normalized_event->>'minor_unit_scale') !~ '^[0-6]$' then
      raise exception 'rewardful_commission_adjustment_invalid_fields';
    end if;

    select * into v_commission from private.affiliate_provider_commissions c
    where c.provider_id=v_provider
      and c.provider_commission_id=p_normalized_event->>'provider_commission_id'
    for key share;
    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='commission_mapping_missing',processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,'commission_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_commission_adjustments(
      commission_id,provider_id,provider_adjustment_id,adjustment_type,amount_minor,
      currency,minor_unit_scale,provider_state,source_event_id,effective_at
    ) values (
      v_commission.id,v_provider,p_normalized_event->>'provider_adjustment_id',
      p_normalized_event->>'adjustment_type',(p_normalized_event->>'amount_minor')::bigint,
      p_normalized_event->>'currency',(p_normalized_event->>'minor_unit_scale')::smallint,
      p_normalized_event->>'provider_state',p_provider_event_id,
      nullif(p_normalized_event->>'effective_at','')::timestamptz
    ) on conflict(provider_id,provider_adjustment_id) do nothing
    returning id into v_adjustment_id;

    if v_adjustment_id is null then
      select * into v_existing_commission_adjustment
      from private.affiliate_commission_adjustments a
      where a.provider_id=v_provider
        and a.provider_adjustment_id=p_normalized_event->>'provider_adjustment_id'
      for key share;
      if v_existing_commission_adjustment.commission_id<>v_commission.id
         or v_existing_commission_adjustment.adjustment_type<>p_normalized_event->>'adjustment_type'
         or v_existing_commission_adjustment.amount_minor<>(p_normalized_event->>'amount_minor')::bigint
         or v_existing_commission_adjustment.currency<>p_normalized_event->>'currency'
         or v_existing_commission_adjustment.minor_unit_scale<>(p_normalized_event->>'minor_unit_scale')::smallint then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='commission_adjustment_identity_conflict',processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,'commission_adjustment_identity_conflict'::text;
        return;
      end if;
    end if;
  end if;

  update private.affiliate_provider_event_receipts_v2
  set processing_state='processed',outcome_code='applied',processed_at=now()
  where id=v_receipt_id;

  return query select 'processed'::text,v_receipt_id,'applied'::text;
end
$$;

revoke all on function private.ingest_rewardful_event_v1(text,text,text,bytea,jsonb)
  from public,anon,authenticated;
grant execute on function private.ingest_rewardful_event_v1(text,text,text,bytea,jsonb)
  to service_role;

         or nullif(v_item->>'provider_state','') is null then
        raise exception 'rewardful_commission_invalid_normalized_fields';
      end if;

      insert into private.affiliate_provider_commissions(
        sale_id,provider_id,provider_commission_id,amount_minor,currency,
        minor_unit_scale,provider_state
      ) values (
        v_sale_id,v_provider,v_item->>'provider_commission_id',
        (v_item->>'amount_minor')::bigint,v_item->>'currency',
        (v_item->>'minor_unit_scale')::smallint,v_item->>'provider_state'
      ) on conflict(provider_id,provider_commission_id) do nothing
      returning id into v_commission_id;

      if v_commission_id is null then
        select * into v_commission from private.affiliate_provider_commissions c
        where c.provider_id=v_provider
          and c.provider_commission_id=v_item->>'provider_commission_id'
        for update;
        if v_commission.sale_id<>v_sale_id
           or v_commission.amount_minor<>(v_item->>'amount_minor')::bigint
           or v_commission.currency<>v_item->>'currency'
           or v_commission.minor_unit_scale<>(v_item->>'minor_unit_scale')::smallint then
          raise exception 'rewardful_commission_financial_basis_conflict';
        end if;
      end if;
    end loop;

  elsif v_kind='sale_adjustment' then
    if (p_normalized_event - array[
      'kind','provider_sale_id','provider_adjustment_id','adjustment_type',
      'amount_minor','currency','minor_unit_scale','effective_at'
    ]) <> '{}'::jsonb then
      raise exception 'rewardful_sale_adjustment_unknown_fields';
    end if;
    if nullif(p_normalized_event->>'provider_sale_id','') is null
       or nullif(p_normalized_event->>'provider_adjustment_id','') is null
       or p_normalized_event->>'adjustment_type' not in ('refund','reversal','correction')
       or (p_normalized_event->>'amount_minor') !~ '^[1-9][0-9]{0,17}$'
       or (p_normalized_event->>'currency') !~ '^[A-Z]{3}$'
       or (p_normalized_event->>'minor_unit_scale') !~ '^[0-6]$' then
      raise exception 'rewardful_sale_adjustment_invalid_fields';
    end if;

    select * into v_sale from private.affiliate_provider_sales s
    where s.provider_id=v_provider and s.provider_sale_id=p_normalized_event->>'provider_sale_id'
    for key share;
    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='sale_mapping_missing',processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,'sale_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_sale_adjustments(
      sale_id,provider_id,provider_adjustment_id,adjustment_type,amount_minor,
      currency,minor_unit_scale,source_event_id,effective_at
    ) values (
      v_sale.id,v_provider,p_normalized_event->>'provider_adjustment_id',
      p_normalized_event->>'adjustment_type',(p_normalized_event->>'amount_minor')::bigint,
      p_normalized_event->>'currency',(p_normalized_event->>'minor_unit_scale')::smallint,
      p_provider_event_id,nullif(p_normalized_event->>'effective_at','')::timestamptz
    ) on conflict(provider_id,provider_adjustment_id) do nothing
    returning id into v_adjustment_id;

    if v_adjustment_id is null then
      select * into v_existing_sale_adjustment
      from private.affiliate_sale_adjustments a
      where a.provider_id=v_provider
        and a.provider_adjustment_id=p_normalized_event->>'provider_adjustment_id'
      for key share;
      if v_existing_sale_adjustment.sale_id<>v_sale.id
         or v_existing_sale_adjustment.adjustment_type<>p_normalized_event->>'adjustment_type'
         or v_existing_sale_adjustment.amount_minor<>(p_normalized_event->>'amount_minor')::bigint
         or v_existing_sale_adjustment.currency<>p_normalized_event->>'currency'
         or v_existing_sale_adjustment.minor_unit_scale<>(p_normalized_event->>'minor_unit_scale')::smallint then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='sale_adjustment_identity_conflict',processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,'sale_adjustment_identity_conflict'::text;
        return;
      end if;
    end if;

  elsif v_kind='commission_adjustment' then
    if (p_normalized_event - array[
      'kind','provider_commission_id','provider_adjustment_id','adjustment_type',
      'amount_minor','currency','minor_unit_scale','provider_state','effective_at'
    ]) <> '{}'::jsonb then
      raise exception 'rewardful_commission_adjustment_unknown_fields';
    end if;
    if nullif(p_normalized_event->>'provider_commission_id','') is null
       or nullif(p_normalized_event->>'provider_adjustment_id','') is null
       or p_normalized_event->>'adjustment_type' not in ('refund','reversal','correction')
       or (p_normalized_event->>'amount_minor') !~ '^[1-9][0-9]{0,17}$'
       or (p_normalized_event->>'currency') !~ '^[A-Z]{3}$'
       or (p_normalized_event->>'minor_unit_scale') !~ '^[0-6]$' then
      raise exception 'rewardful_commission_adjustment_invalid_fields';
    end if;

    select * into v_commission from private.affiliate_provider_commissions c
    where c.provider_id=v_provider
      and c.provider_commission_id=p_normalized_event->>'provider_commission_id'
    for key share;
    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='commission_mapping_missing',processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,'commission_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_commission_adjustments(
      commission_id,provider_id,provider_adjustment_id,adjustment_type,amount_minor,
      currency,minor_unit_scale,provider_state,source_event_id,effective_at
    ) values (
      v_commission.id,v_provider,p_normalized_event->>'provider_adjustment_id',
      p_normalized_event->>'adjustment_type',(p_normalized_event->>'amount_minor')::bigint,
      p_normalized_event->>'currency',(p_normalized_event->>'minor_unit_scale')::smallint,
      p_normalized_event->>'provider_state',p_provider_event_id,
      nullif(p_normalized_event->>'effective_at','')::timestamptz
    ) on conflict(provider_id,provider_adjustment_id) do nothing
    returning id into v_adjustment_id;

    if v_adjustment_id is null then
      select * into v_existing_commission_adjustment
      from private.affiliate_commission_adjustments a
      where a.provider_id=v_provider
        and a.provider_adjustment_id=p_normalized_event->>'provider_adjustment_id'
      for key share;
      if v_existing_commission_adjustment.commission_id<>v_commission.id
         or v_existing_commission_adjustment.adjustment_type<>p_normalized_event->>'adjustment_type'
         or v_existing_commission_adjustment.amount_minor<>(p_normalized_event->>'amount_minor')::bigint
         or v_existing_commission_adjustment.currency<>p_normalized_event->>'currency'
         or v_existing_commission_adjustment.minor_unit_scale<>(p_normalized_event->>'minor_unit_scale')::smallint then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='commission_adjustment_identity_conflict',processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,'commission_adjustment_identity_conflict'::text;
        return;
      end if;
    end if;
  end if;

  update private.affiliate_provider_event_receipts_v2
  set processing_state='processed',outcome_code='applied',processed_at=now()
  where id=v_receipt_id;

  return query select 'processed'::text,v_receipt_id,'applied'::text;
end
$$;

revoke all on function private.ingest_rewardful_event_v1(text,text,text,bytea,jsonb)
  from public,anon,authenticated;
grant execute on function private.ingest_rewardful_event_v1(text,text,text,bytea,jsonb)
  to service_role;

       or p_normalized_event->>'minor_unit_scale' is null
       or (p_normalized_event->>'minor_unit_scale') !~ '^[0-6]
      raise exception 'rewardful_sale_invalid_financial_fields';
    end if;

    v_amount := (p_normalized_event->>'amount_minor')::bigint;
    v_currency := p_normalized_event->>'currency';
    v_scale := (p_normalized_event->>'minor_unit_scale')::smallint;

    select * into v_attribution
    from private.affiliate_provider_referral_attributions a
    where a.provider_id=v_provider
      and a.provider_referral_id=p_normalized_event->>'provider_referral_id'
      and a.verification_state='verified'
    for key share;

    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='verified_referral_mapping_missing',
          processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,
        'verified_referral_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_provider_sales(
      provider_id,provider_sale_id,referral_attribution_id,click_id,
      workspace_id,direction_id,amount_minor,currency,minor_unit_scale,
      provider_state,occurred_at,provider_updated_at
    ) values (
      v_provider,p_normalized_event->>'provider_sale_id',v_attribution.id,
      v_attribution.click_id,v_attribution.workspace_id,v_attribution.direction_id,
      v_amount,v_currency,v_scale,p_normalized_event->>'provider_state',
      nullif(p_normalized_event->>'occurred_at','')::timestamptz,
      nullif(p_normalized_event->>'provider_updated_at','')::timestamptz
    )
    on conflict(provider_id,provider_sale_id) do nothing
    returning id into v_sale_id;

    if v_sale_id is null then
      select * into v_sale from private.affiliate_provider_sales s
      where s.provider_id=v_provider
        and s.provider_sale_id=p_normalized_event->>'provider_sale_id'
      for update;
      if v_sale.amount_minor<>v_amount or v_sale.currency<>v_currency
         or v_sale.minor_unit_scale<>v_scale
         or v_sale.referral_attribution_id<>v_attribution.id then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='sale_financial_basis_or_attribution_conflict',
            processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,
          'sale_financial_basis_or_attribution_conflict'::text;
        return;
      end if;
      v_sale_id:=v_sale.id;
    end if;

    for v_item in select value from jsonb_array_elements(
      coalesce(p_normalized_event->'commissions','[]'::jsonb)
    )
    loop
      v_count:=v_count+1;
      if jsonb_typeof(v_item)<>'object'
         or (v_item - array['provider_commission_id','amount_minor','currency',
                           'minor_unit_scale','provider_state'])<>'{}'::jsonb
         or nullif(v_item->>'provider_commission_id','') is null
         or length(v_item->>'provider_commission_id')>180
         or (v_item->>'amount_minor') !~ '^[0-9]{1,18}$'
         or (v_item->>'minor_unit_scale') !~ '^[0-6]$'
         or (v_item->>'currency') !~ '^[A-Z]{3}$'
         or nullif(v_item->>'provider_state','') is null then
        raise exception 'rewardful_commission_invalid_normalized_fields';
      end if;

      insert into private.affiliate_provider_commissions(
        sale_id,provider_id,provider_commission_id,amount_minor,currency,
        minor_unit_scale,provider_state
      ) values (
        v_sale_id,v_provider,v_item->>'provider_commission_id',
        (v_item->>'amount_minor')::bigint,v_item->>'currency',
        (v_item->>'minor_unit_scale')::smallint,v_item->>'provider_state'
      ) on conflict(provider_id,provider_commission_id) do nothing
      returning id into v_commission_id;

      if v_commission_id is null then
        select * into v_commission from private.affiliate_provider_commissions c
        where c.provider_id=v_provider
          and c.provider_commission_id=v_item->>'provider_commission_id'
        for update;
        if v_commission.sale_id<>v_sale_id
           or v_commission.amount_minor<>(v_item->>'amount_minor')::bigint
           or v_commission.currency<>v_item->>'currency'
           or v_commission.minor_unit_scale<>(v_item->>'minor_unit_scale')::smallint then
          raise exception 'rewardful_commission_financial_basis_conflict';
        end if;
      end if;
    end loop;

  elsif v_kind='sale_adjustment' then
    if (p_normalized_event - array[
      'kind','provider_sale_id','provider_adjustment_id','adjustment_type',
      'amount_minor','currency','minor_unit_scale','effective_at'
    ]) <> '{}'::jsonb then
      raise exception 'rewardful_sale_adjustment_unknown_fields';
    end if;
    if nullif(p_normalized_event->>'provider_sale_id','') is null
       or nullif(p_normalized_event->>'provider_adjustment_id','') is null
       or p_normalized_event->>'adjustment_type' not in ('refund','reversal','correction')
       or (p_normalized_event->>'amount_minor') !~ '^[1-9][0-9]{0,17}$'
       or (p_normalized_event->>'currency') !~ '^[A-Z]{3}$'
       or (p_normalized_event->>'minor_unit_scale') !~ '^[0-6]$' then
      raise exception 'rewardful_sale_adjustment_invalid_fields';
    end if;

    select * into v_sale from private.affiliate_provider_sales s
    where s.provider_id=v_provider and s.provider_sale_id=p_normalized_event->>'provider_sale_id'
    for key share;
    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='sale_mapping_missing',processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,'sale_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_sale_adjustments(
      sale_id,provider_id,provider_adjustment_id,adjustment_type,amount_minor,
      currency,minor_unit_scale,source_event_id,effective_at
    ) values (
      v_sale.id,v_provider,p_normalized_event->>'provider_adjustment_id',
      p_normalized_event->>'adjustment_type',(p_normalized_event->>'amount_minor')::bigint,
      p_normalized_event->>'currency',(p_normalized_event->>'minor_unit_scale')::smallint,
      p_provider_event_id,nullif(p_normalized_event->>'effective_at','')::timestamptz
    ) on conflict(provider_id,provider_adjustment_id) do nothing
    returning id into v_adjustment_id;

    if v_adjustment_id is null then
      select * into v_existing_sale_adjustment
      from private.affiliate_sale_adjustments a
      where a.provider_id=v_provider
        and a.provider_adjustment_id=p_normalized_event->>'provider_adjustment_id'
      for key share;
      if v_existing_sale_adjustment.sale_id<>v_sale.id
         or v_existing_sale_adjustment.adjustment_type<>p_normalized_event->>'adjustment_type'
         or v_existing_sale_adjustment.amount_minor<>(p_normalized_event->>'amount_minor')::bigint
         or v_existing_sale_adjustment.currency<>p_normalized_event->>'currency'
         or v_existing_sale_adjustment.minor_unit_scale<>(p_normalized_event->>'minor_unit_scale')::smallint then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='sale_adjustment_identity_conflict',processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,'sale_adjustment_identity_conflict'::text;
        return;
      end if;
    end if;

  elsif v_kind='commission_adjustment' then
    if (p_normalized_event - array[
      'kind','provider_commission_id','provider_adjustment_id','adjustment_type',
      'amount_minor','currency','minor_unit_scale','provider_state','effective_at'
    ]) <> '{}'::jsonb then
      raise exception 'rewardful_commission_adjustment_unknown_fields';
    end if;
    if nullif(p_normalized_event->>'provider_commission_id','') is null
       or nullif(p_normalized_event->>'provider_adjustment_id','') is null
       or p_normalized_event->>'adjustment_type' not in ('refund','reversal','correction')
       or (p_normalized_event->>'amount_minor') !~ '^[1-9][0-9]{0,17}$'
       or (p_normalized_event->>'currency') !~ '^[A-Z]{3}$'
       or (p_normalized_event->>'minor_unit_scale') !~ '^[0-6]$' then
      raise exception 'rewardful_commission_adjustment_invalid_fields';
    end if;

    select * into v_commission from private.affiliate_provider_commissions c
    where c.provider_id=v_provider
      and c.provider_commission_id=p_normalized_event->>'provider_commission_id'
    for key share;
    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='commission_mapping_missing',processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,'commission_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_commission_adjustments(
      commission_id,provider_id,provider_adjustment_id,adjustment_type,amount_minor,
      currency,minor_unit_scale,provider_state,source_event_id,effective_at
    ) values (
      v_commission.id,v_provider,p_normalized_event->>'provider_adjustment_id',
      p_normalized_event->>'adjustment_type',(p_normalized_event->>'amount_minor')::bigint,
      p_normalized_event->>'currency',(p_normalized_event->>'minor_unit_scale')::smallint,
      p_normalized_event->>'provider_state',p_provider_event_id,
      nullif(p_normalized_event->>'effective_at','')::timestamptz
    ) on conflict(provider_id,provider_adjustment_id) do nothing
    returning id into v_adjustment_id;

    if v_adjustment_id is null then
      select * into v_existing_commission_adjustment
      from private.affiliate_commission_adjustments a
      where a.provider_id=v_provider
        and a.provider_adjustment_id=p_normalized_event->>'provider_adjustment_id'
      for key share;
      if v_existing_commission_adjustment.commission_id<>v_commission.id
         or v_existing_commission_adjustment.adjustment_type<>p_normalized_event->>'adjustment_type'
         or v_existing_commission_adjustment.amount_minor<>(p_normalized_event->>'amount_minor')::bigint
         or v_existing_commission_adjustment.currency<>p_normalized_event->>'currency'
         or v_existing_commission_adjustment.minor_unit_scale<>(p_normalized_event->>'minor_unit_scale')::smallint then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='commission_adjustment_identity_conflict',processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,'commission_adjustment_identity_conflict'::text;
        return;
      end if;
    end if;
  end if;

  update private.affiliate_provider_event_receipts_v2
  set processing_state='processed',outcome_code='applied',processed_at=now()
  where id=v_receipt_id;

  return query select 'processed'::text,v_receipt_id,'applied'::text;
end
$$;

revoke all on function private.ingest_rewardful_event_v1(text,text,text,bytea,jsonb)
  from public,anon,authenticated;
grant execute on function private.ingest_rewardful_event_v1(text,text,text,bytea,jsonb)
  to service_role;

       or p_normalized_event->>'currency' is null
       or (p_normalized_event->>'currency') !~ '^[A-Z]{3}
      raise exception 'rewardful_sale_invalid_financial_fields';
    end if;

    v_amount := (p_normalized_event->>'amount_minor')::bigint;
    v_currency := p_normalized_event->>'currency';
    v_scale := (p_normalized_event->>'minor_unit_scale')::smallint;

    select * into v_attribution
    from private.affiliate_provider_referral_attributions a
    where a.provider_id=v_provider
      and a.provider_referral_id=p_normalized_event->>'provider_referral_id'
      and a.verification_state='verified'
    for key share;

    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='verified_referral_mapping_missing',
          processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,
        'verified_referral_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_provider_sales(
      provider_id,provider_sale_id,referral_attribution_id,click_id,
      workspace_id,direction_id,amount_minor,currency,minor_unit_scale,
      provider_state,occurred_at,provider_updated_at
    ) values (
      v_provider,p_normalized_event->>'provider_sale_id',v_attribution.id,
      v_attribution.click_id,v_attribution.workspace_id,v_attribution.direction_id,
      v_amount,v_currency,v_scale,p_normalized_event->>'provider_state',
      nullif(p_normalized_event->>'occurred_at','')::timestamptz,
      nullif(p_normalized_event->>'provider_updated_at','')::timestamptz
    )
    on conflict(provider_id,provider_sale_id) do nothing
    returning id into v_sale_id;

    if v_sale_id is null then
      select * into v_sale from private.affiliate_provider_sales s
      where s.provider_id=v_provider
        and s.provider_sale_id=p_normalized_event->>'provider_sale_id'
      for update;
      if v_sale.amount_minor<>v_amount or v_sale.currency<>v_currency
         or v_sale.minor_unit_scale<>v_scale
         or v_sale.referral_attribution_id<>v_attribution.id then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='sale_financial_basis_or_attribution_conflict',
            processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,
          'sale_financial_basis_or_attribution_conflict'::text;
        return;
      end if;
      v_sale_id:=v_sale.id;
    end if;

    for v_item in select value from jsonb_array_elements(
      coalesce(p_normalized_event->'commissions','[]'::jsonb)
    )
    loop
      v_count:=v_count+1;
      if jsonb_typeof(v_item)<>'object'
         or (v_item - array['provider_commission_id','amount_minor','currency',
                           'minor_unit_scale','provider_state'])<>'{}'::jsonb
         or nullif(v_item->>'provider_commission_id','') is null
         or length(v_item->>'provider_commission_id')>180
         or (v_item->>'amount_minor') !~ '^[0-9]{1,18}$'
         or (v_item->>'minor_unit_scale') !~ '^[0-6]$'
         or (v_item->>'currency') !~ '^[A-Z]{3}$'
         or nullif(v_item->>'provider_state','') is null then
        raise exception 'rewardful_commission_invalid_normalized_fields';
      end if;

      insert into private.affiliate_provider_commissions(
        sale_id,provider_id,provider_commission_id,amount_minor,currency,
        minor_unit_scale,provider_state
      ) values (
        v_sale_id,v_provider,v_item->>'provider_commission_id',
        (v_item->>'amount_minor')::bigint,v_item->>'currency',
        (v_item->>'minor_unit_scale')::smallint,v_item->>'provider_state'
      ) on conflict(provider_id,provider_commission_id) do nothing
      returning id into v_commission_id;

      if v_commission_id is null then
        select * into v_commission from private.affiliate_provider_commissions c
        where c.provider_id=v_provider
          and c.provider_commission_id=v_item->>'provider_commission_id'
        for update;
        if v_commission.sale_id<>v_sale_id
           or v_commission.amount_minor<>(v_item->>'amount_minor')::bigint
           or v_commission.currency<>v_item->>'currency'
           or v_commission.minor_unit_scale<>(v_item->>'minor_unit_scale')::smallint then
          raise exception 'rewardful_commission_financial_basis_conflict';
        end if;
      end if;
    end loop;

  elsif v_kind='sale_adjustment' then
    if (p_normalized_event - array[
      'kind','provider_sale_id','provider_adjustment_id','adjustment_type',
      'amount_minor','currency','minor_unit_scale','effective_at'
    ]) <> '{}'::jsonb then
      raise exception 'rewardful_sale_adjustment_unknown_fields';
    end if;
    if nullif(p_normalized_event->>'provider_sale_id','') is null
       or nullif(p_normalized_event->>'provider_adjustment_id','') is null
       or p_normalized_event->>'adjustment_type' not in ('refund','reversal','correction')
       or (p_normalized_event->>'amount_minor') !~ '^[1-9][0-9]{0,17}$'
       or (p_normalized_event->>'currency') !~ '^[A-Z]{3}$'
       or (p_normalized_event->>'minor_unit_scale') !~ '^[0-6]$' then
      raise exception 'rewardful_sale_adjustment_invalid_fields';
    end if;

    select * into v_sale from private.affiliate_provider_sales s
    where s.provider_id=v_provider and s.provider_sale_id=p_normalized_event->>'provider_sale_id'
    for key share;
    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='sale_mapping_missing',processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,'sale_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_sale_adjustments(
      sale_id,provider_id,provider_adjustment_id,adjustment_type,amount_minor,
      currency,minor_unit_scale,source_event_id,effective_at
    ) values (
      v_sale.id,v_provider,p_normalized_event->>'provider_adjustment_id',
      p_normalized_event->>'adjustment_type',(p_normalized_event->>'amount_minor')::bigint,
      p_normalized_event->>'currency',(p_normalized_event->>'minor_unit_scale')::smallint,
      p_provider_event_id,nullif(p_normalized_event->>'effective_at','')::timestamptz
    ) on conflict(provider_id,provider_adjustment_id) do nothing
    returning id into v_adjustment_id;

    if v_adjustment_id is null then
      select * into v_existing_sale_adjustment
      from private.affiliate_sale_adjustments a
      where a.provider_id=v_provider
        and a.provider_adjustment_id=p_normalized_event->>'provider_adjustment_id'
      for key share;
      if v_existing_sale_adjustment.sale_id<>v_sale.id
         or v_existing_sale_adjustment.adjustment_type<>p_normalized_event->>'adjustment_type'
         or v_existing_sale_adjustment.amount_minor<>(p_normalized_event->>'amount_minor')::bigint
         or v_existing_sale_adjustment.currency<>p_normalized_event->>'currency'
         or v_existing_sale_adjustment.minor_unit_scale<>(p_normalized_event->>'minor_unit_scale')::smallint then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='sale_adjustment_identity_conflict',processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,'sale_adjustment_identity_conflict'::text;
        return;
      end if;
    end if;

  elsif v_kind='commission_adjustment' then
    if (p_normalized_event - array[
      'kind','provider_commission_id','provider_adjustment_id','adjustment_type',
      'amount_minor','currency','minor_unit_scale','provider_state','effective_at'
    ]) <> '{}'::jsonb then
      raise exception 'rewardful_commission_adjustment_unknown_fields';
    end if;
    if nullif(p_normalized_event->>'provider_commission_id','') is null
       or nullif(p_normalized_event->>'provider_adjustment_id','') is null
       or p_normalized_event->>'adjustment_type' not in ('refund','reversal','correction')
       or (p_normalized_event->>'amount_minor') !~ '^[1-9][0-9]{0,17}$'
       or (p_normalized_event->>'currency') !~ '^[A-Z]{3}$'
       or (p_normalized_event->>'minor_unit_scale') !~ '^[0-6]$' then
      raise exception 'rewardful_commission_adjustment_invalid_fields';
    end if;

    select * into v_commission from private.affiliate_provider_commissions c
    where c.provider_id=v_provider
      and c.provider_commission_id=p_normalized_event->>'provider_commission_id'
    for key share;
    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='commission_mapping_missing',processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,'commission_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_commission_adjustments(
      commission_id,provider_id,provider_adjustment_id,adjustment_type,amount_minor,
      currency,minor_unit_scale,provider_state,source_event_id,effective_at
    ) values (
      v_commission.id,v_provider,p_normalized_event->>'provider_adjustment_id',
      p_normalized_event->>'adjustment_type',(p_normalized_event->>'amount_minor')::bigint,
      p_normalized_event->>'currency',(p_normalized_event->>'minor_unit_scale')::smallint,
      p_normalized_event->>'provider_state',p_provider_event_id,
      nullif(p_normalized_event->>'effective_at','')::timestamptz
    ) on conflict(provider_id,provider_adjustment_id) do nothing
    returning id into v_adjustment_id;

    if v_adjustment_id is null then
      select * into v_existing_commission_adjustment
      from private.affiliate_commission_adjustments a
      where a.provider_id=v_provider
        and a.provider_adjustment_id=p_normalized_event->>'provider_adjustment_id'
      for key share;
      if v_existing_commission_adjustment.commission_id<>v_commission.id
         or v_existing_commission_adjustment.adjustment_type<>p_normalized_event->>'adjustment_type'
         or v_existing_commission_adjustment.amount_minor<>(p_normalized_event->>'amount_minor')::bigint
         or v_existing_commission_adjustment.currency<>p_normalized_event->>'currency'
         or v_existing_commission_adjustment.minor_unit_scale<>(p_normalized_event->>'minor_unit_scale')::smallint then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='commission_adjustment_identity_conflict',processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,'commission_adjustment_identity_conflict'::text;
        return;
      end if;
    end if;
  end if;

  update private.affiliate_provider_event_receipts_v2
  set processing_state='processed',outcome_code='applied',processed_at=now()
  where id=v_receipt_id;

  return query select 'processed'::text,v_receipt_id,'applied'::text;
end
$$;

revoke all on function private.ingest_rewardful_event_v1(text,text,text,bytea,jsonb)
  from public,anon,authenticated;
grant execute on function private.ingest_rewardful_event_v1(text,text,text,bytea,jsonb)
  to service_role;

       or nullif(p_normalized_event->>'provider_state','') is null then
      raise exception 'rewardful_sale_invalid_financial_fields';
    end if;

    v_amount := (p_normalized_event->>'amount_minor')::bigint;
    v_currency := p_normalized_event->>'currency';
    v_scale := (p_normalized_event->>'minor_unit_scale')::smallint;

    select * into v_attribution
    from private.affiliate_provider_referral_attributions a
    where a.provider_id=v_provider
      and a.provider_referral_id=p_normalized_event->>'provider_referral_id'
      and a.verification_state='verified'
    for key share;

    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='verified_referral_mapping_missing',
          processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,
        'verified_referral_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_provider_sales(
      provider_id,provider_sale_id,referral_attribution_id,click_id,
      workspace_id,direction_id,amount_minor,currency,minor_unit_scale,
      provider_state,occurred_at,provider_updated_at
    ) values (
      v_provider,p_normalized_event->>'provider_sale_id',v_attribution.id,
      v_attribution.click_id,v_attribution.workspace_id,v_attribution.direction_id,
      v_amount,v_currency,v_scale,p_normalized_event->>'provider_state',
      nullif(p_normalized_event->>'occurred_at','')::timestamptz,
      nullif(p_normalized_event->>'provider_updated_at','')::timestamptz
    )
    on conflict(provider_id,provider_sale_id) do nothing
    returning id into v_sale_id;

    if v_sale_id is null then
      select * into v_sale from private.affiliate_provider_sales s
      where s.provider_id=v_provider
        and s.provider_sale_id=p_normalized_event->>'provider_sale_id'
      for update;
      if v_sale.amount_minor<>v_amount or v_sale.currency<>v_currency
         or v_sale.minor_unit_scale<>v_scale
         or v_sale.referral_attribution_id<>v_attribution.id then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='sale_financial_basis_or_attribution_conflict',
            processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,
          'sale_financial_basis_or_attribution_conflict'::text;
        return;
      end if;
      v_sale_id:=v_sale.id;
    end if;

    for v_item in select value from jsonb_array_elements(
      coalesce(p_normalized_event->'commissions','[]'::jsonb)
    )
    loop
      v_count:=v_count+1;
      if jsonb_typeof(v_item)<>'object'
         or (v_item - array['provider_commission_id','amount_minor','currency',
                           'minor_unit_scale','provider_state'])<>'{}'::jsonb
         or nullif(v_item->>'provider_commission_id','') is null
         or length(v_item->>'provider_commission_id')>180
         or (v_item->>'amount_minor') !~ '^[0-9]{1,18}$'
         or (v_item->>'minor_unit_scale') !~ '^[0-6]$'
         or (v_item->>'currency') !~ '^[A-Z]{3}$'
         or nullif(v_item->>'provider_state','') is null then
        raise exception 'rewardful_commission_invalid_normalized_fields';
      end if;

      insert into private.affiliate_provider_commissions(
        sale_id,provider_id,provider_commission_id,amount_minor,currency,
        minor_unit_scale,provider_state
      ) values (
        v_sale_id,v_provider,v_item->>'provider_commission_id',
        (v_item->>'amount_minor')::bigint,v_item->>'currency',
        (v_item->>'minor_unit_scale')::smallint,v_item->>'provider_state'
      ) on conflict(provider_id,provider_commission_id) do nothing
      returning id into v_commission_id;

      if v_commission_id is null then
        select * into v_commission from private.affiliate_provider_commissions c
        where c.provider_id=v_provider
          and c.provider_commission_id=v_item->>'provider_commission_id'
        for update;
        if v_commission.sale_id<>v_sale_id
           or v_commission.amount_minor<>(v_item->>'amount_minor')::bigint
           or v_commission.currency<>v_item->>'currency'
           or v_commission.minor_unit_scale<>(v_item->>'minor_unit_scale')::smallint then
          raise exception 'rewardful_commission_financial_basis_conflict';
        end if;
      end if;
    end loop;

  elsif v_kind='sale_adjustment' then
    if (p_normalized_event - array[
      'kind','provider_sale_id','provider_adjustment_id','adjustment_type',
      'amount_minor','currency','minor_unit_scale','effective_at'
    ]) <> '{}'::jsonb then
      raise exception 'rewardful_sale_adjustment_unknown_fields';
    end if;
    if nullif(p_normalized_event->>'provider_sale_id','') is null
       or nullif(p_normalized_event->>'provider_adjustment_id','') is null
       or p_normalized_event->>'adjustment_type' not in ('refund','reversal','correction')
       or (p_normalized_event->>'amount_minor') !~ '^[1-9][0-9]{0,17}$'
       or (p_normalized_event->>'currency') !~ '^[A-Z]{3}$'
       or (p_normalized_event->>'minor_unit_scale') !~ '^[0-6]$' then
      raise exception 'rewardful_sale_adjustment_invalid_fields';
    end if;

    select * into v_sale from private.affiliate_provider_sales s
    where s.provider_id=v_provider and s.provider_sale_id=p_normalized_event->>'provider_sale_id'
    for key share;
    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='sale_mapping_missing',processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,'sale_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_sale_adjustments(
      sale_id,provider_id,provider_adjustment_id,adjustment_type,amount_minor,
      currency,minor_unit_scale,source_event_id,effective_at
    ) values (
      v_sale.id,v_provider,p_normalized_event->>'provider_adjustment_id',
      p_normalized_event->>'adjustment_type',(p_normalized_event->>'amount_minor')::bigint,
      p_normalized_event->>'currency',(p_normalized_event->>'minor_unit_scale')::smallint,
      p_provider_event_id,nullif(p_normalized_event->>'effective_at','')::timestamptz
    ) on conflict(provider_id,provider_adjustment_id) do nothing
    returning id into v_adjustment_id;

    if v_adjustment_id is null then
      select * into v_existing_sale_adjustment
      from private.affiliate_sale_adjustments a
      where a.provider_id=v_provider
        and a.provider_adjustment_id=p_normalized_event->>'provider_adjustment_id'
      for key share;
      if v_existing_sale_adjustment.sale_id<>v_sale.id
         or v_existing_sale_adjustment.adjustment_type<>p_normalized_event->>'adjustment_type'
         or v_existing_sale_adjustment.amount_minor<>(p_normalized_event->>'amount_minor')::bigint
         or v_existing_sale_adjustment.currency<>p_normalized_event->>'currency'
         or v_existing_sale_adjustment.minor_unit_scale<>(p_normalized_event->>'minor_unit_scale')::smallint then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='sale_adjustment_identity_conflict',processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,'sale_adjustment_identity_conflict'::text;
        return;
      end if;
    end if;

  elsif v_kind='commission_adjustment' then
    if (p_normalized_event - array[
      'kind','provider_commission_id','provider_adjustment_id','adjustment_type',
      'amount_minor','currency','minor_unit_scale','provider_state','effective_at'
    ]) <> '{}'::jsonb then
      raise exception 'rewardful_commission_adjustment_unknown_fields';
    end if;
    if nullif(p_normalized_event->>'provider_commission_id','') is null
       or nullif(p_normalized_event->>'provider_adjustment_id','') is null
       or p_normalized_event->>'adjustment_type' not in ('refund','reversal','correction')
       or (p_normalized_event->>'amount_minor') !~ '^[1-9][0-9]{0,17}$'
       or (p_normalized_event->>'currency') !~ '^[A-Z]{3}$'
       or (p_normalized_event->>'minor_unit_scale') !~ '^[0-6]$' then
      raise exception 'rewardful_commission_adjustment_invalid_fields';
    end if;

    select * into v_commission from private.affiliate_provider_commissions c
    where c.provider_id=v_provider
      and c.provider_commission_id=p_normalized_event->>'provider_commission_id'
    for key share;
    if not found then
      update private.affiliate_provider_event_receipts_v2
      set processing_state='quarantined',outcome_code='commission_mapping_missing',processed_at=now()
      where id=v_receipt_id;
      return query select 'quarantined'::text,v_receipt_id,'commission_mapping_missing'::text;
      return;
    end if;

    insert into private.affiliate_commission_adjustments(
      commission_id,provider_id,provider_adjustment_id,adjustment_type,amount_minor,
      currency,minor_unit_scale,provider_state,source_event_id,effective_at
    ) values (
      v_commission.id,v_provider,p_normalized_event->>'provider_adjustment_id',
      p_normalized_event->>'adjustment_type',(p_normalized_event->>'amount_minor')::bigint,
      p_normalized_event->>'currency',(p_normalized_event->>'minor_unit_scale')::smallint,
      p_normalized_event->>'provider_state',p_provider_event_id,
      nullif(p_normalized_event->>'effective_at','')::timestamptz
    ) on conflict(provider_id,provider_adjustment_id) do nothing
    returning id into v_adjustment_id;

    if v_adjustment_id is null then
      select * into v_existing_commission_adjustment
      from private.affiliate_commission_adjustments a
      where a.provider_id=v_provider
        and a.provider_adjustment_id=p_normalized_event->>'provider_adjustment_id'
      for key share;
      if v_existing_commission_adjustment.commission_id<>v_commission.id
         or v_existing_commission_adjustment.adjustment_type<>p_normalized_event->>'adjustment_type'
         or v_existing_commission_adjustment.amount_minor<>(p_normalized_event->>'amount_minor')::bigint
         or v_existing_commission_adjustment.currency<>p_normalized_event->>'currency'
         or v_existing_commission_adjustment.minor_unit_scale<>(p_normalized_event->>'minor_unit_scale')::smallint then
        update private.affiliate_provider_event_receipts_v2
        set processing_state='quarantined',outcome_code='commission_adjustment_identity_conflict',processed_at=now()
        where id=v_receipt_id;
        return query select 'quarantined'::text,v_receipt_id,'commission_adjustment_identity_conflict'::text;
        return;
      end if;
    end if;
  end if;

  update private.affiliate_provider_event_receipts_v2
  set processing_state='processed',outcome_code='applied',processed_at=now()
  where id=v_receipt_id;

  return query select 'processed'::text,v_receipt_id,'applied'::text;
end
$$;

revoke all on function private.ingest_rewardful_event_v1(text,text,text,bytea,jsonb)
  from public,anon,authenticated;
grant execute on function private.ingest_rewardful_event_v1(text,text,text,bytea,jsonb)
  to service_role;

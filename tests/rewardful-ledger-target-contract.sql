-- Disposable PostgreSQL 17 contract for Rewardful target ledger DDL.
-- This creates only local fixture tables/roles inside the CI service database.
-- The transaction is rolled back. Never point this at Supabase or Production.

begin;

do $roles$
begin
  if not exists(select 1 from pg_roles where rolname='anon') then create role anon nologin; end if;
  if not exists(select 1 from pg_roles where rolname='authenticated') then create role authenticated nologin; end if;
  if not exists(select 1 from pg_roles where rolname='service_role') then create role service_role nologin bypassrls; end if;
end
$roles$;

create schema if not exists private;
create table public.workspaces(id uuid primary key);
create table public.directions(id uuid primary key);
create table public.affiliate_clicks(
  id uuid primary key,
  workspace_id uuid not null references public.workspaces(id),
  direction_id uuid not null references public.directions(id),
  click_ref text not null unique
);

\i docs/sql/REWARDFUL-LEDGER-TARGET-DRAFT.sql
\i docs/sql/REWARDFUL-LEDGER-INTEGRITY-GUARDS-DRAFT.sql
\i docs/sql/REWARDFUL-EVENT-CONFLICTS-DRAFT.sql
\i docs/sql/REWARDFUL-ATOMIC-EVENT-INGESTION-RPC-DRAFT.sql
\i docs/sql/REWARDFUL-PROVIDER-LIFECYCLE-RECONCILIATION-DRAFT.sql

insert into public.workspaces(id)
values ('10000000-0000-4000-8000-000000000001');
insert into public.directions(id)
values ('20000000-0000-4000-8000-000000000001');
insert into public.affiliate_clicks(id,workspace_id,direction_id,click_ref)
values (
  '30000000-0000-4000-8000-000000000001',
  '10000000-0000-4000-8000-000000000001',
  '20000000-0000-4000-8000-000000000001',
  'click-contract-001'
);

insert into private.affiliate_provider_referral_attributions(
  id,provider_id,provider_referral_id,click_id,workspace_id,direction_id,
  attribution_method,verification_state
) values (
  '40000000-0000-4000-8000-000000000001',
  'rewardful','referral-contract-001',
  '30000000-0000-4000-8000-000000000001',
  '10000000-0000-4000-8000-000000000001',
  '20000000-0000-4000-8000-000000000001',
  'server_checkout_capture','pending'
);

update private.affiliate_provider_referral_attributions
set verification_state='verified',verified_at=now()
where provider_id='rewardful' and provider_referral_id='referral-contract-001';

insert into private.affiliate_provider_sales(
  id,provider_id,provider_sale_id,referral_attribution_id,click_id,
  workspace_id,direction_id,amount_minor,refund_amount_minor,currency,
  minor_unit_scale,provider_state
) values (
  '50000000-0000-4000-8000-000000000001',
  'rewardful','sale-contract-001',
  '40000000-0000-4000-8000-000000000001',
  '30000000-0000-4000-8000-000000000001',
  '10000000-0000-4000-8000-000000000001',
  '20000000-0000-4000-8000-000000000001',
  12345,0,'USD',2,'completed'
);

-- One sale may legitimately carry multiple provider commission objects.
insert into private.affiliate_provider_commissions(
  sale_id,provider_id,provider_commission_id,amount_minor,currency,
  minor_unit_scale,provider_state
) values
(
  '50000000-0000-4000-8000-000000000001',
  'rewardful','commission-contract-001',1000,'USD',2,'pending'
),
(
  '50000000-0000-4000-8000-000000000001',
  'rewardful','commission-contract-002',250,'USD',2,'pending'
);

insert into private.affiliate_commission_adjustments(
  commission_id,provider_id,provider_adjustment_id,adjustment_type,
  amount_minor,currency,minor_unit_scale,source_event_id
)
select id,'rewardful','refund-contract-001','refund',125,'USD',2,'event-contract-001'
from private.affiliate_provider_commissions
where provider_commission_id='commission-contract-001';

insert into private.affiliate_sale_adjustments(
  sale_id,provider_id,provider_adjustment_id,adjustment_type,amount_minor,
  currency,minor_unit_scale,source_event_id
) values (
  '50000000-0000-4000-8000-000000000001',
  'rewardful','sale-refund-contract-001','refund',3000,'USD',2,'event-sale-refund-001'
);

insert into private.affiliate_provider_event_receipts_v2(
  provider_id,provider_event_id,event_type,payload_sha256
) values ('rewardful','event-contract-001','sale.refunded',decode(repeat('ab',32),'hex'));

insert into private.affiliate_provider_event_conflicts(
  provider_id,provider_event_id,event_type,original_payload_sha256,
  conflicting_payload_sha256
) values ('rewardful','event-contract-001','sale.refunded',
          decode(repeat('ab',32),'hex'),decode(repeat('cd',32),'hex'));

do $assertions$
declare
  v_count integer;
  v_amount numeric;
begin
  select count(*) into v_count
  from private.affiliate_provider_commissions
  where sale_id='50000000-0000-4000-8000-000000000001';
  if v_count <> 2 then raise exception 'expected_two_commissions_for_one_sale'; end if;

  select 12345::numeric / 100::numeric into v_amount;
  if v_amount <> 123.45::numeric then raise exception 'integer_minor_unit_conversion_failed'; end if;

  if (select refund_amount_minor from private.affiliate_provider_sales
      where provider_sale_id='sale-contract-001') <> 3000 then
    raise exception 'sale_refund_snapshot_not_refreshed';
  end if;

  -- The original sale financial basis cannot be rewritten after ingestion.
  begin
    update private.affiliate_provider_sales set amount_minor=99999
    where provider_sale_id='sale-contract-001';
    raise exception 'sale_financial_basis_mutation_was_accepted';
  exception when raise_exception then
    if sqlerrm <> 'rewardful_sale_financial_basis_immutable' then raise; end if;
  end;

  -- The refund snapshot is derived only from the append-only adjustment ledger.
  begin
    update private.affiliate_provider_sales set refund_amount_minor=0
    where provider_sale_id='sale-contract-001';
    raise exception 'sale_refund_snapshot_mutation_was_accepted';
  exception when raise_exception then
    if sqlerrm <> 'rewardful_sale_refund_snapshot_mismatch' then raise; end if;
  end;

  begin
    update private.affiliate_provider_commissions set amount_minor=9999
    where provider_commission_id='commission-contract-001';
    raise exception 'commission_financial_basis_mutation_was_accepted';
  exception when raise_exception then
    if sqlerrm <> 'rewardful_commission_financial_basis_immutable' then raise; end if;
  end;

  -- Partial refunds can accumulate to, but never exceed, the sale total.
  insert into private.affiliate_sale_adjustments(
    sale_id,provider_id,provider_adjustment_id,adjustment_type,amount_minor,
    currency,minor_unit_scale,source_event_id
  ) values (
    '50000000-0000-4000-8000-000000000001',
    'rewardful','sale-refund-contract-002','refund',9345,'USD',2,'event-sale-refund-002'
  );
  if (select refund_amount_minor from private.affiliate_provider_sales
      where provider_sale_id='sale-contract-001') <> 12345 then
    raise exception 'cumulative_sale_refund_snapshot_wrong';
  end if;

  begin
    insert into private.affiliate_sale_adjustments(
      sale_id,provider_id,provider_adjustment_id,adjustment_type,amount_minor,
      currency,minor_unit_scale,source_event_id
    ) values (
      '50000000-0000-4000-8000-000000000001',
      'rewardful','sale-refund-overflow','refund',1,'USD',2,'event-sale-refund-overflow'
    );
    raise exception 'sale_refund_overflow_was_accepted';
  exception when raise_exception then
    if sqlerrm <> 'rewardful_cumulative_sale_refund_exceeds_sale' then raise; end if;
  end;

  begin
    update private.affiliate_sale_adjustments set amount_minor=2999
    where provider_adjustment_id='sale-refund-contract-001';
    raise exception 'sale_adjustment_mutation_was_accepted';
  exception when raise_exception then
    if sqlerrm <> 'rewardful_adjustments_are_append_only' then raise; end if;
  end;

  begin
    insert into private.affiliate_commission_adjustments(
      commission_id,provider_id,provider_adjustment_id,adjustment_type,
      amount_minor,currency,minor_unit_scale,source_event_id
    ) select id,'rewardful','commission-overflow','reversal',876,'USD',2,'event-overflow'
      from private.affiliate_provider_commissions
      where provider_commission_id='commission-contract-001';
    raise exception 'commission_adjustment_overflow_was_accepted';
  exception when raise_exception then
    if sqlerrm <> 'rewardful_cumulative_commission_adjustment_exceeds_commission' then raise; end if;
  end;

  begin
    insert into private.affiliate_provider_sales(
      provider_id,provider_sale_id,referral_attribution_id,click_id,
      workspace_id,direction_id,amount_minor,currency,minor_unit_scale,provider_state
    ) values (
      'rewardful','sale-wrong-tenant','40000000-0000-4000-8000-000000000001',
      '30000000-0000-4000-8000-000000000001',
      '10000000-0000-4000-8000-000000000099',
      '20000000-0000-4000-8000-000000000001',100,'USD',2,'completed'
    );
    raise exception 'cross_workspace_sale_lineage_was_accepted';
  exception when raise_exception then
    if sqlerrm <> 'rewardful_sale_click_lineage_mismatch' then raise; end if;
  end;

  if not exists (
    select 1 from pg_class c join pg_namespace n on n.oid=c.relnamespace
    where n.nspname='private' and c.relname='affiliate_provider_sales'
      and c.relrowsecurity and c.relforcerowsecurity
  ) then raise exception 'sales_ledger_rls_force_not_enabled'; end if;

  begin
    insert into private.affiliate_provider_event_conflicts(
      provider_id,provider_event_id,event_type,original_payload_sha256,
      conflicting_payload_sha256
    ) values ('rewardful','event-contract-001','sale.refunded',
              decode(repeat('ab',32),'hex'),decode(repeat('cd',32),'hex'));
    raise exception 'duplicate_event_digest_conflict_was_accepted';
  exception when unique_violation then
    null;
  end;

  begin
    update private.affiliate_provider_event_conflicts
    set provider_request_id='mutated'
    where provider_event_id='event-contract-001';
    raise exception 'event_digest_conflict_mutation_was_accepted';
  exception when raise_exception then
    if sqlerrm <> 'rewardful_event_conflicts_are_append_only' then raise; end if;
  end;

  begin
    insert into private.affiliate_provider_event_receipts_v2(
      provider_id,provider_event_id,event_type,payload_sha256
    ) values ('rewardful','event-contract-001','sale.refunded',decode(repeat('cd',32),'hex'));
    raise exception 'duplicate_provider_event_identity_was_accepted';
  exception when unique_violation then
    null;
  end;

  -- Conflict rows must reference a durable receipt and its exact original digest.
  begin
    insert into private.affiliate_provider_event_conflicts(
      provider_id,provider_event_id,event_type,original_payload_sha256,
      conflicting_payload_sha256
    ) values ('rewardful','orphan-event-001','sale.refunded',
              decode(repeat('ab',32),'hex'),decode(repeat('ef',32),'hex'));
    raise exception 'orphan_event_conflict_was_accepted';
  exception when raise_exception then
    if sqlerrm <> 'rewardful_event_conflict_receipt_missing' then raise; end if;
  end;

  begin
    insert into private.affiliate_provider_event_conflicts(
      provider_id,provider_event_id,event_type,original_payload_sha256,
      conflicting_payload_sha256
    ) values ('rewardful','event-contract-001','sale.refunded',
              decode(repeat('ee',32),'hex'),decode(repeat('ef',32),'hex'));
    raise exception 'mismatched_original_event_digest_was_accepted';
  exception when raise_exception then
    if sqlerrm <> 'rewardful_event_conflict_original_digest_mismatch' then raise; end if;
  end;

  begin
    insert into private.affiliate_provider_referral_attributions(
      provider_id,provider_referral_id,click_id,workspace_id,direction_id,
      attribution_method,verification_state
    ) values (
      'rewardful','referral-contract-001',
      '30000000-0000-4000-8000-000000000001',
      '10000000-0000-4000-8000-000000000001',
      '20000000-0000-4000-8000-000000000001',
      'server_checkout_capture','pending'
    );
    raise exception 'duplicate_referral_identity_was_accepted';
  exception when unique_violation then
    null;
  end;


  if not has_function_privilege('service_role',
       'private.ingest_rewardful_event_v1(text,text,text,bytea,jsonb)','EXECUTE')
     or has_function_privilege('anon',
       'private.ingest_rewardful_event_v1(text,text,text,bytea,jsonb)','EXECUTE')
     or has_function_privilege('authenticated',
       'private.ingest_rewardful_event_v1(text,text,text,bytea,jsonb)','EXECUTE') then
    raise exception 'rewardful_rpc_execute_grants_not_service_only';
  end if;

  begin
    perform * from private.ingest_rewardful_event_v1(
      'rpc-missing-kind-001',null,'normalized.unknown',
      decode(repeat('88',32),'hex'),
      jsonb_build_object('provider_sale_id','sale-no-kind')
    );
    raise exception 'rpc_missing_kind_was_accepted';
  exception when raise_exception then
    if sqlerrm <> 'rewardful_ingest_unsupported_normalized_kind' then raise; end if;
  end;

  if exists(select 1 from private.affiliate_provider_event_receipts_v2
            where provider_event_id='rpc-missing-kind-001') then
    raise exception 'rpc_unsupported_kind_created_receipt';
  end if;

  -- A failure after receipt insertion must roll back the receipt as well.
  begin
    perform * from private.ingest_rewardful_event_v1(
      'rpc-rollback-event-001',null,'normalized.sale.created',
      decode(repeat('77',32),'hex'),
      jsonb_build_object(
        'kind','sale','provider_sale_id','sale-invalid-financial',
        'provider_referral_id','referral-contract-001',
        'currency','USD','minor_unit_scale','2','provider_state','completed',
        'commissions','[]'::jsonb
      )
    );
    raise exception 'rpc_invalid_sale_was_accepted';
  exception when raise_exception then
    if sqlerrm <> 'rewardful_sale_invalid_financial_fields' then raise; end if;
  end;

  if exists(select 1 from private.affiliate_provider_event_receipts_v2
            where provider_event_id='rpc-rollback-event-001') then
    raise exception 'rpc_failure_did_not_rollback_receipt';
  end if;

  -- Atomic RPC creates one sale and its commissions with a single receipt.
  if (select outcome from private.ingest_rewardful_event_v1(
      'rpc-sale-event-001',null,'normalized.sale.created',
      decode(repeat('11',32),'hex'),
      jsonb_build_object(
        'kind','sale','provider_sale_id','sale-rpc-001',
        'provider_referral_id','referral-contract-001',
        'amount_minor','1000','currency','USD','minor_unit_scale','2',
        'provider_state','completed',
        'commissions',jsonb_build_array(jsonb_build_object(
          'provider_commission_id','commission-rpc-001','amount_minor','300',
          'currency','USD','minor_unit_scale','2','provider_state','pending'
        ))
      )
    )) <> 'processed' then raise exception 'rpc_sale_event_not_processed'; end if;

  if (select count(*) from private.affiliate_provider_sales
      where provider_sale_id='sale-rpc-001') <> 1
     or (select count(*) from private.affiliate_provider_commissions
      where provider_commission_id='commission-rpc-001') <> 1 then
    raise exception 'rpc_sale_and_commission_atomic_write_missing';
  end if;

  if (select outcome from private.ingest_rewardful_event_v1(
      'rpc-sale-event-001',null,'normalized.sale.created',
      decode(repeat('11',32),'hex'),
      jsonb_build_object('kind','sale','provider_sale_id','sale-rpc-001')
    )) <> 'duplicate' then raise exception 'rpc_exact_redelivery_not_duplicate'; end if;

  if (select outcome from private.ingest_rewardful_event_v1(
      'rpc-sale-event-001',null,'normalized.sale.created',
      decode(repeat('22',32),'hex'),
      jsonb_build_object('kind','sale','provider_sale_id','tampered')
    )) <> 'conflict' then raise exception 'rpc_digest_conflict_not_detected'; end if;

  if (select count(*) from private.affiliate_provider_event_conflicts
      where provider_event_id='rpc-sale-event-001') <> 1 then
    raise exception 'rpc_digest_conflict_not_durable';
  end if;

  if (select outcome from private.ingest_rewardful_event_v1(
      'rpc-sale-no-referral-001',null,'normalized.sale.created',
      decode(repeat('33',32),'hex'),
      jsonb_build_object(
        'kind','sale','provider_sale_id','sale-no-referral',
        'provider_referral_id','not-verified','amount_minor','100',
        'currency','USD','minor_unit_scale','2','provider_state','completed',
        'commissions','[]'::jsonb
      )
    )) <> 'quarantined' then raise exception 'rpc_unverified_referral_not_quarantined'; end if;

  if exists(select 1 from private.affiliate_provider_sales
            where provider_sale_id='sale-no-referral') then
    raise exception 'rpc_quarantine_created_partial_sale';
  end if;

  if (select outcome from private.ingest_rewardful_event_v1(
      'rpc-sale-refund-001',null,'normalized.sale.refunded',
      decode(repeat('44',32),'hex'),
      jsonb_build_object(
        'kind','sale_adjustment','provider_sale_id','sale-rpc-001',
        'provider_adjustment_id','sale-refund-rpc-001','adjustment_type','refund',
        'amount_minor','100','currency','USD','minor_unit_scale','2'
      )
    )) <> 'processed' then raise exception 'rpc_sale_adjustment_not_processed'; end if;

  if (select refund_amount_minor from private.affiliate_provider_sales
      where provider_sale_id='sale-rpc-001') <> 100 then
    raise exception 'rpc_sale_adjustment_snapshot_not_updated';
  end if;

  if (select outcome from private.ingest_rewardful_event_v1(
      'rpc-commission-adjustment-001',null,'normalized.commission.adjusted',
      decode(repeat('55',32),'hex'),
      jsonb_build_object(
        'kind','commission_adjustment','provider_commission_id','commission-rpc-001',
        'provider_adjustment_id','commission-adjustment-rpc-001',
        'adjustment_type','reversal','amount_minor','50','currency','USD',
        'minor_unit_scale','2','provider_state','reversed'
      )
    )) <> 'processed' then raise exception 'rpc_commission_adjustment_not_processed'; end if;

  -- Repeated provider adjustment identity with matching financial content is
  -- harmless and must not add a second ledger row.
  if (select outcome from private.ingest_rewardful_event_v1(
      'rpc-sale-refund-redelivery-001',null,'normalized.sale.refunded',
      decode(repeat('66',32),'hex'),
      jsonb_build_object(
        'kind','sale_adjustment','provider_sale_id','sale-rpc-001',
        'provider_adjustment_id','sale-refund-rpc-001','adjustment_type','refund',
        'amount_minor','100','currency','USD','minor_unit_scale','2'
      )
    )) <> 'processed' then raise exception 'rpc_matching_adjustment_redelivery_failed'; end if;

  if (select count(*) from private.affiliate_sale_adjustments
      where provider_adjustment_id='sale-refund-rpc-001') <> 1 then
    raise exception 'rpc_matching_adjustment_redelivery_double_counted';
  end if;


  -- Lifecycle reconciliation: newer updates apply, stale updates are ignored,
  -- equal timestamps use deterministic event-ID ordering, and conflicts quarantine.
  if private.reconcile_rewardful_provider_lifecycle_v1(
    'sale','sale-rpc-001','completed',false,null,
    '2026-12-09T10:00:00Z','2026-12-09T10:01:00Z','sale-life-b'
  ) <> 'applied' then raise exception 'lifecycle_newer_sale_update_not_applied'; end if;

  if private.reconcile_rewardful_provider_lifecycle_v1(
    'sale','sale-rpc-001','pending',false,null,
    '2026-12-09T09:59:00Z','2026-12-09T10:02:00Z','sale-life-z'
  ) <> 'stale_ignored' then raise exception 'lifecycle_stale_sale_update_not_ignored'; end if;

  if (select provider_state from private.affiliate_provider_sales
      where provider_sale_id='sale-rpc-001') <> 'completed' then
    raise exception 'lifecycle_stale_event_overwrote_newer_sale_state';
  end if;

  if private.reconcile_rewardful_provider_lifecycle_v1(
    'sale','sale-rpc-001','pending',false,null,
    '2026-12-09T10:00:00Z','2026-12-09T10:01:00Z','sale-life-a'
  ) <> 'stale_ignored' then raise exception 'lifecycle_equal_timestamp_tie_break_failed'; end if;

  if private.reconcile_rewardful_provider_lifecycle_v1(
    'sale','sale-rpc-001','pending',false,null,
    '2026-12-09T10:00:00Z','2026-12-09T10:01:00Z','sale-life-b'
  ) <> 'quarantined_same_watermark_conflict' then
    raise exception 'lifecycle_same_watermark_conflict_not_quarantined';
  end if;

  if private.reconcile_rewardful_provider_lifecycle_v1(
    'sale','sale-rpc-001','deleted',true,null,
    '2026-12-09T10:03:00Z','2026-12-09T10:04:00Z','sale-life-delete'
  ) <> 'applied' then raise exception 'lifecycle_sale_tombstone_not_applied'; end if;

  if private.reconcile_rewardful_provider_lifecycle_v1(
    'sale','sale-rpc-001','completed',false,null,
    '2026-12-09T10:05:00Z','2026-12-09T10:06:00Z','sale-life-restore'
  ) <> 'quarantined_tombstone_restore' then
    raise exception 'lifecycle_sale_tombstone_was_cleared';
  end if;

  -- Existing object timestamp without a persisted event watermark cannot be ordered safely.
  update private.affiliate_provider_commissions
  set provider_updated_at='2026-12-09T10:07:00Z'
  where provider_commission_id='commission-contract-002';

  if private.reconcile_rewardful_provider_lifecycle_v1(
    'commission','commission-contract-002','due',false,null,
    '2026-12-09T10:07:00Z','2026-12-09T10:08:00Z','commission-missing-watermark'
  ) <> 'quarantined_missing_watermark' then
    raise exception 'lifecycle_missing_existing_watermark_not_quarantined';
  end if;

  if (select provider_state from private.affiliate_provider_commissions
      where provider_commission_id='commission-contract-002') <> 'pending'
     or (select provider_event_id from private.affiliate_provider_commissions
      where provider_commission_id='commission-contract-002') is not null then
    raise exception 'lifecycle_missing_watermark_mutated_commission';
  end if;

  if private.reconcile_rewardful_provider_lifecycle_v1(
    'commission','commission-rpc-001','paid',false,
    '2026-12-09T10:10:00Z','2026-12-09T10:09:00Z',
    '2026-12-09T10:11:00Z','commission-life-paid'
  ) <> 'applied' then raise exception 'lifecycle_commission_paid_not_applied'; end if;

  if (select provider_state from private.affiliate_provider_commissions
      where provider_commission_id='commission-rpc-001') <> 'paid'
     or (select paid_at from private.affiliate_provider_commissions
      where provider_commission_id='commission-rpc-001') is null
     or (select payable_eligible from private.affiliate_provider_commissions
      where provider_commission_id='commission-rpc-001') then
    raise exception 'lifecycle_provider_paid_leaked_into_internal_payout';
  end if;

  if has_function_privilege('anon',
       'private.reconcile_rewardful_provider_lifecycle_v1(text,text,text,boolean,timestamp with time zone,timestamp with time zone,timestamp with time zone,text)','EXECUTE')
     or has_function_privilege('authenticated',
       'private.reconcile_rewardful_provider_lifecycle_v1(text,text,text,boolean,timestamp with time zone,timestamp with time zone,timestamp with time zone,text)','EXECUTE')
     or not has_function_privilege('service_role',
       'private.reconcile_rewardful_provider_lifecycle_v1(text,text,text,boolean,timestamp with time zone,timestamp with time zone,timestamp with time zone,text)','EXECUTE') then
    raise exception 'lifecycle_rpc_grants_not_service_only';
  end if;

  -- At an equal provider object timestamp, event.created_at outranks the
  -- opaque event ID. A later envelope timestamp must win even when its ID
  -- sorts lexically before the previously accepted event ID.
  if private.reconcile_rewardful_provider_lifecycle_v1(
    'sale','sale-contract-001','completed',false,null,
    '2026-12-09T11:00:00Z','2026-12-09T11:00:00Z','z-event-first'
  ) <> 'applied' then raise exception 'lifecycle_initial_event_time_watermark_failed'; end if;

  if private.reconcile_rewardful_provider_lifecycle_v1(
    'sale','sale-contract-001','pending',false,null,
    '2026-12-09T11:00:00Z','2026-12-09T11:01:00Z','a-event-later'
  ) <> 'applied' then raise exception 'lifecycle_later_event_created_not_applied'; end if;

  if private.reconcile_rewardful_provider_lifecycle_v1(
    'sale','sale-contract-001','completed',false,null,
    '2026-12-09T11:00:00Z','2026-12-09T11:00:30Z','zz-event-middle'
  ) <> 'stale_ignored' then raise exception 'lifecycle_earlier_event_created_not_ignored'; end if;

  if (select provider_state from private.affiliate_provider_sales
      where provider_sale_id='sale-contract-001') <> 'pending'
     or (select provider_event_id from private.affiliate_provider_sales
      where provider_sale_id='sale-contract-001') <> 'a-event-later' then
    raise exception 'lifecycle_event_created_watermark_did_not_converge';
  end if;

  -- Missing incoming ordering timestamps must quarantine lifecycle mutation
  -- while allowing the outer receipt transaction to commit its quarantine.
  if private.reconcile_rewardful_provider_lifecycle_v1(
    'sale','sale-contract-001','completed',false,null,
    null,'2026-12-09T11:02:00Z','missing-object-updated-at'
  ) <> 'quarantined_missing_watermark' then
    raise exception 'lifecycle_missing_object_updated_at_not_quarantined';
  end if;

  if private.reconcile_rewardful_provider_lifecycle_v1(
    'sale','sale-contract-001','completed',false,null,
    '2026-12-09T11:02:00Z',null,'missing-event-created-at'
  ) <> 'quarantined_missing_watermark' then
    raise exception 'lifecycle_missing_event_created_at_not_quarantined';
  end if;

  if (select provider_state from private.affiliate_provider_sales
      where provider_sale_id='sale-contract-001') <> 'pending'
     or (select provider_event_id from private.affiliate_provider_sales
      where provider_sale_id='sale-contract-001') <> 'a-event-later' then
    raise exception 'lifecycle_missing_incoming_timestamp_mutated_sale';
  end if;

  raise notice 'PASS: Rewardful ledger schema, tenant lineage, serialized refund bounds, append-only adjustments, immutable financial bases, durable event digest conflicts, multi-commission sale, exact cents, RLS and provider idempotency constraints, atomic RPC receipt and business writes, durable conflicts, quarantine and adjustment redelivery';
end
$assertions$;

rollback;

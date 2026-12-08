-- G31 review-only concurrency-safe event receipt algorithm (G32 refinement).
-- Do not apply to current Supabase; this is a design fragment only.

-- Important: do not SELECT-then-INSERT. Two concurrent deliveries can both see no row.
-- Insert first under the unique provider/event key. ON CONFLICT waits for the winner.
insert into private.payout_settlement_inbox(
 provider_key,provider_event_id,body_sha256,provider_account_key,
 provider_execution_ref,provider_outcome,settlement_reference,amount,currency,
 provider_occurred_at,workspace_id,payout_id,state
)
values(
 p_provider_key,p_event_id,p_body_sha256,p_account_key,
 p_execution_ref,p_outcome,p_settlement_reference,p_amount,p_currency,
 p_occurred_at,v_workspace_id,v_payout_id,'received'
)
on conflict(provider_key,provider_event_id) do nothing
returning id into v_inserted_id;

if v_inserted_id is not null then
 return 'received';
end if;

-- A conflicting insert waits for the first transaction to commit. Lock and compare
-- the committed row; do not return a raw unique_violation to the provider.
select * into v_existing
from private.payout_settlement_inbox
where provider_key=p_provider_key and provider_event_id=p_event_id
for update;

if v_existing.body_sha256=p_body_sha256
 and v_existing.provider_account_key=p_account_key
 and v_existing.provider_execution_ref=p_execution_ref then
 return 'duplicate';
end if;

insert into private.payout_settlement_conflicts(
 provider_key,event_id,original_digest,new_digest,reason_code
) values (
 p_provider_key,p_event_id,v_existing.body_sha256,p_body_sha256,
 'event_digest_or_correlation_conflict'
);
if v_existing.state not in ('processed','quarantined') then
 update private.payout_settlement_inbox set state='quarantined'
 where id=v_existing.id;
end if;
return 'conflict';

-- apply_payout_settlement must lock the payout row before testing status.
-- The first callback changes processing -> paid/failed and appends audit + inbox
-- terminal state in one transaction. A second callback waits, then sees terminal
-- state and is quarantined. It must never apply a second transition.

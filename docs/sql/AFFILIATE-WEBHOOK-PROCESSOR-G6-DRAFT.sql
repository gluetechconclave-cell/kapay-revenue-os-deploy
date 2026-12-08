-- KAPAY Revenue OS G6 — durable inbox processor lease contract.
-- REVIEW ONLY. Do not apply to Production or run before tenant/event prerequisites.
-- This draft deliberately does NOT write affiliate_conversions or commissions:
-- the live conversion table has no workspace_id/provider-event uniqueness contract,
-- and the production schema is not yet tenant-ready.

do $preflight$
begin
  if to_regclass('public.affiliate_webhook_inbox') is null
     or to_regclass('public.workspaces') is null
     or to_regclass('public.affiliate_clicks') is null then
    raise exception 'g6_inbox_tenant_prerequisites_missing';
  end if;
  if not exists(select 1 from information_schema.columns where table_schema='public' and table_name='affiliate_webhook_inbox' and column_name='workspace_id')
     or not exists(select 1 from information_schema.columns where table_schema='public' and table_name='affiliate_webhook_inbox' and column_name='click_id')
     or not exists(select 1 from information_schema.columns where table_schema='public' and table_name='affiliate_webhook_inbox' and column_name='state') then
    raise exception 'g6_inbox_contract_columns_missing';
  end if;
  if to_regnamespace('private') is null then
    raise exception 'g6_private_schema_missing';
  end if;
end
$preflight$;

-- Replace the original state constraint with an explicit retry state.
alter table public.affiliate_webhook_inbox
  drop constraint if exists affiliate_webhook_inbox_state_check;
alter table public.affiliate_webhook_inbox
  add constraint affiliate_webhook_inbox_state_check
  check (state in ('received','processing','retry_wait','processed','rejected','quarantined'));

alter table public.affiliate_webhook_inbox
  add column if not exists attempt_count integer not null default 0
    check (attempt_count >= 0),
  add column if not exists available_at timestamptz not null default now(),
  add column if not exists lease_owner text,
  add column if not exists lease_token uuid,
  add column if not exists lease_until timestamptz,
  add column if not exists last_attempt_at timestamptz;

create index if not exists affiliate_webhook_inbox_claim_idx
  on public.affiliate_webhook_inbox(state, available_at, received_at)
  where state in ('received','retry_wait');
create index if not exists affiliate_webhook_inbox_expired_lease_idx
  on public.affiliate_webhook_inbox(lease_until)
  where state='processing';

create or replace function private.guard_affiliate_webhook_state()
returns trigger
language plpgsql
set search_path=''
as $function$
begin
  if (new.provider_key,new.external_event_id,new.body_sha256,new.workspace_id,new.click_id)
     is distinct from
     (old.provider_key,old.external_event_id,old.body_sha256,old.workspace_id,old.click_id) then
    raise exception 'affiliate_webhook_identity_is_immutable';
  end if;
  if new.state is distinct from old.state and not (
    (old.state='received' and new.state in ('processing','rejected','quarantined'))
    or (old.state='processing' and new.state in ('processing','retry_wait','processed','rejected','quarantined'))
    or (old.state='retry_wait' and new.state in ('processing','rejected','quarantined'))
  ) then
    raise exception 'affiliate_webhook_state_transition_invalid';
  end if;
  if old.state in ('processed','rejected','quarantined') and new.state is distinct from old.state then
    raise exception 'affiliate_webhook_terminal_state';
  end if;
  if new.state='processed' and new.processed_at is null then
    raise exception 'affiliate_webhook_processed_at_required';
  end if;
  if new.state='processing' and (new.lease_token is null or new.lease_until is null) then
    raise exception 'affiliate_webhook_processing_lease_required';
  end if;
  if new.state <> 'processing' and (new.lease_token is not null or new.lease_until is not null or new.lease_owner is not null) then
    raise exception 'affiliate_webhook_lease_must_be_cleared';
  end if;
  return new;
end;
$function$;

-- Atomic bounded claim. SKIP LOCKED allows independent workers to claim disjoint
-- batches. An expired processing lease is reclaimable; each claim rotates token.
create or replace function private.claim_affiliate_webhook_batch(
  p_worker_id text,
  p_limit integer default 20,
  p_lease_seconds integer default 90,
  p_max_attempts integer default 8
)
returns table(
  inbox_id uuid,
  workspace_id uuid,
  click_id uuid,
  provider_key text,
  external_event_id text,
  body_sha256 text,
  event_type text,
  provider_occurred_at timestamptz,
  attempt_count integer,
  lease_token uuid,
  lease_until timestamptz
)
language plpgsql
security definer
set search_path=''
as $function$
begin
  if p_worker_id is null or length(btrim(p_worker_id)) not between 1 and 80
     or p_limit is null or p_limit not between 1 and 100
     or p_lease_seconds is null or p_lease_seconds not between 15 and 600
     or p_max_attempts is null or p_max_attempts not between 1 and 20 then
    raise exception 'affiliate_webhook_claim_arguments_invalid';
  end if;

  -- Exhausted items are quarantined before a new claim; expired work cannot loop forever.
  update public.affiliate_webhook_inbox i
  set state='quarantined',
      failure_code='processing_attempt_limit_exceeded',
      lease_owner=null, lease_token=null, lease_until=null
  where i.attempt_count >= p_max_attempts
    and ((i.state in ('received','retry_wait') and i.available_at <= now())
      or (i.state='processing' and i.lease_until <= now()));

  return query
  with candidates as (
    select i.id
    from public.affiliate_webhook_inbox i
    where i.attempt_count < p_max_attempts
      and (
        (i.state in ('received','retry_wait') and i.available_at <= now())
        or (i.state='processing' and i.lease_until <= now())
      )
    order by i.available_at, i.received_at, i.id
    for update skip locked
    limit p_limit
  ),
  claimed as (
    update public.affiliate_webhook_inbox i
    set state='processing',
        attempt_count=i.attempt_count+1,
        last_attempt_at=now(),
        lease_owner=p_worker_id,
        lease_token=gen_random_uuid(),
        lease_until=now()+make_interval(secs=>p_lease_seconds)
    from candidates c
    where i.id=c.id
    returning i.*
  )
  select c.id,c.workspace_id,c.click_id,c.provider_key,c.external_event_id,
         c.body_sha256,c.event_type,c.provider_occurred_at,c.attempt_count,
         c.lease_token,c.lease_until
  from claimed c;
end;
$function$;

-- Retry only while holding the current lease token. The token makes stale workers
-- unable to reschedule work after another worker has reclaimed the row.
create or replace function private.retry_affiliate_webhook_event(
  p_inbox_id uuid,
  p_lease_token uuid,
  p_failure_code text,
  p_delay_seconds integer default 60,
  p_max_attempts integer default 8
)
returns boolean
language plpgsql
security definer
set search_path=''
as $function$
declare v_count integer;
begin
  if p_inbox_id is null or p_lease_token is null
     or p_failure_code is null
     or p_failure_code !~ '^[a-z0-9_]{1,64}$'
     or p_delay_seconds is null or p_delay_seconds not between 5 and 86400
     or p_max_attempts is null or p_max_attempts not between 1 and 20 then
    raise exception 'affiliate_webhook_retry_arguments_invalid';
  end if;

  update public.affiliate_webhook_inbox
  set state=case when attempt_count >= p_max_attempts then 'quarantined' else 'retry_wait' end,
      available_at=now()+make_interval(secs=>p_delay_seconds),
      failure_code=p_failure_code,
      lease_owner=null,lease_token=null,lease_until=null
  where id=p_inbox_id and state='processing' and lease_token=p_lease_token;

  get diagnostics v_count = row_count;
  return v_count=1;
end;
$function$;

revoke all on function private.claim_affiliate_webhook_batch(text,integer,integer,integer) from public,anon,authenticated;
revoke all on function private.retry_affiliate_webhook_event(uuid,uuid,text,integer,integer) from public,anon,authenticated;
-- Service-role EXECUTE grants are intentionally deferred to an isolated staging
-- migration after review of the deployed worker identity and Edge Function boundary.
-- No browser policies or grants are introduced.

-- G6 finalization is intentionally a separate gate:
-- 1) implement a provider-specific normalized event adapter;
-- 2) map workspace-safe affiliate_conversions columns and unique provider/event key;
-- 3) verify a versioned, effective-dated commission terms contract;
-- 4) insert conversion + append-only audit + mark inbox processed in ONE transaction;
-- 5) require matching lease_token and fail if the lease has expired or been reclaimed.
-- Never use callback-supplied commission amount as payable ledger value.

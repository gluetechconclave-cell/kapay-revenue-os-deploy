-- Rewardful webhook event digest-conflict ledger.
-- REVIEW DRAFT ONLY. Apply only after the target ledger in disposable PostgreSQL.
-- Stores digests and provider IDs only; never raw webhook payloads or PII.

create table if not exists private.affiliate_provider_event_conflicts (
  id uuid primary key default gen_random_uuid(),
  provider_id text not null check (provider_id ~ '^[a-z][a-z0-9_]{1,63}$'),
  provider_event_id text not null check (length(provider_event_id) between 1 and 180),
  provider_request_id text,
  event_type text not null check (length(event_type) between 1 and 120),
  original_payload_sha256 bytea not null check (octet_length(original_payload_sha256)=32),
  conflicting_payload_sha256 bytea not null check (octet_length(conflicting_payload_sha256)=32),
  first_seen_at timestamptz not null default now(),
  constraint affiliate_provider_event_conflicts_uidx
    unique(provider_id,provider_event_id,conflicting_payload_sha256),
  constraint affiliate_provider_event_conflicts_digest_diff
    check (original_payload_sha256 <> conflicting_payload_sha256)
);

create index if not exists affiliate_provider_event_conflicts_event_idx
  on private.affiliate_provider_event_conflicts(provider_id,provider_event_id,first_seen_at desc);

alter table private.affiliate_provider_event_conflicts enable row level security;
alter table private.affiliate_provider_event_conflicts force row level security;
revoke all on table private.affiliate_provider_event_conflicts from public,anon,authenticated;
grant select,insert on table private.affiliate_provider_event_conflicts to service_role;

create or replace function private.reject_rewardful_event_conflict_mutation()
returns trigger
language plpgsql
as $$
begin
  raise exception 'rewardful_event_conflicts_are_append_only';
end
$$;

drop trigger if exists trg_rewardful_event_conflict_immutable
  on private.affiliate_provider_event_conflicts;
create trigger trg_rewardful_event_conflict_immutable
before update or delete on private.affiliate_provider_event_conflicts
for each row execute function private.reject_rewardful_event_conflict_mutation();

revoke all on function private.reject_rewardful_event_conflict_mutation() from public,anon,authenticated;

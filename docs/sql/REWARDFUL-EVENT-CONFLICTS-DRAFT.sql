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
    check (original_payload_sha256 <> conflicting_payload_sha256),
  constraint affiliate_provider_event_conflicts_receipt_fk
    foreign key(provider_id,provider_event_id)
    references private.affiliate_provider_event_receipts_v2(provider_id,provider_event_id)
    on delete restrict
);

create index if not exists affiliate_provider_event_conflicts_event_idx
  on private.affiliate_provider_event_conflicts(provider_id,provider_event_id,first_seen_at desc);

-- Keep reruns safe when this review draft was installed before the FK was added.
do $fk$
begin
  if not exists (
    select 1 from pg_constraint
    where conrelid='private.affiliate_provider_event_conflicts'::regclass
      and conname='affiliate_provider_event_conflicts_receipt_fk'
  ) then
    alter table private.affiliate_provider_event_conflicts
      add constraint affiliate_provider_event_conflicts_receipt_fk
      foreign key(provider_id,provider_event_id)
      references private.affiliate_provider_event_receipts_v2(provider_id,provider_event_id)
      on delete restrict;
  end if;
end
$fk$;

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


-- The FK proves the referenced receipt exists; this trigger additionally proves
-- that the conflict's claimed original digest is the immutable receipt digest.
create or replace function private.verify_rewardful_event_conflict_original_digest()
returns trigger
language plpgsql
set search_path = pg_catalog, private
as $$
declare v_original_digest bytea;
begin
  select r.payload_sha256 into v_original_digest
  from private.affiliate_provider_event_receipts_v2 r
  where r.provider_id=new.provider_id
    and r.provider_event_id=new.provider_event_id
  for key share;

  if not found then
    raise exception 'rewardful_event_conflict_receipt_missing';
  end if;
  if new.original_payload_sha256 is distinct from v_original_digest then
    raise exception 'rewardful_event_conflict_original_digest_mismatch';
  end if;
  return new;
end
$$;

drop trigger if exists trg_rewardful_event_conflict_original_digest
  on private.affiliate_provider_event_conflicts;
create trigger trg_rewardful_event_conflict_original_digest
before insert on private.affiliate_provider_event_conflicts
for each row execute function private.verify_rewardful_event_conflict_original_digest();

revoke all on function private.verify_rewardful_event_conflict_original_digest()
  from public,anon,authenticated;

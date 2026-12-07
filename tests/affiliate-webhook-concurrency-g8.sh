#!/usr/bin/env bash
set -euo pipefail

# G8 disposable PostgreSQL concurrency contract. Never points at Supabase.
psql -v ON_ERROR_STOP=1 <<'SQL'
drop schema if exists webhook_concurrency_g8 cascade;
create schema webhook_concurrency_g8;
create table webhook_concurrency_g8.queue (
  id integer primary key,
  state text not null default 'received',
  worker text
);
insert into webhook_concurrency_g8.queue(id) values (1),(2);
SQL

# Session A holds the first row lock while Session B attempts a bounded claim.
psql -v ON_ERROR_STOP=1 -c "begin; select id from webhook_concurrency_g8.queue where id=1 for update; select pg_sleep(2); commit" >/tmp/kapay-g8-session-a.log 2>&1 &
session_a=$!
sleep 0.3
claimed="$(psql -v ON_ERROR_STOP=1 -Atqc "with candidate as (select id from webhook_concurrency_g8.queue where state='received' order by id for update skip locked limit 1) update webhook_concurrency_g8.queue q set state='processing',worker='session-b' from candidate c where q.id=c.id returning q.id")"
if [[ "$claimed" != "2" ]]; then
  echo "G8 failure: concurrent SKIP LOCKED claim expected row 2, got '$claimed'"
  wait "$session_a" || true
  exit 1
fi
wait "$session_a"
released_claim="$(psql -v ON_ERROR_STOP=1 -Atqc "with candidate as (select id from webhook_concurrency_g8.queue where state='received' order by id for update skip locked limit 1) update webhook_concurrency_g8.queue q set state='processing',worker='recovery-session' from candidate c where q.id=c.id returning q.id")"
if [[ "$released_claim" != "1" ]]; then
  echo "G8 failure: released row lock was not claimable, got '$released_claim'"
  exit 1
fi

# Two sessions submit the same provider-scoped event identity concurrently.
psql -v ON_ERROR_STOP=1 -c "create table webhook_concurrency_g8.events(provider text not null,event_id text not null,payload_digest text not null,unique(provider,event_id))" 
psql -v ON_ERROR_STOP=1 -c "insert into webhook_concurrency_g8.events values ('network-a','evt-1','digest-a') on conflict(provider,event_id) do nothing" &
insert_a=$!
psql -v ON_ERROR_STOP=1 -c "insert into webhook_concurrency_g8.events values ('network-a','evt-1','digest-a') on conflict(provider,event_id) do nothing" &
insert_b=$!
wait "$insert_a"
wait "$insert_b"
event_count="$(psql -v ON_ERROR_STOP=1 -Atqc "select count(*) from webhook_concurrency_g8.events where provider='network-a' and event_id='evt-1'")"
if [[ "$event_count" != "1" ]]; then
  echo "G8 failure: concurrent duplicate event produced $event_count rows"
  exit 1
fi

# A failed finalization transaction must leave no partial conversion/audit/inbox state.
psql -v ON_ERROR_STOP=1 <<'SQL'
create table webhook_concurrency_g8.inbox(id integer primary key,state text not null);
create table webhook_concurrency_g8.conversions(event_id text primary key);
create table webhook_concurrency_g8.audit(event_id text not null);
insert into webhook_concurrency_g8.inbox values (1,'processing');
begin;
insert into webhook_concurrency_g8.conversions values ('evt-rollback');
insert into webhook_concurrency_g8.audit values ('evt-rollback');
update webhook_concurrency_g8.inbox set state='processed' where id=1;
rollback;
do $$
begin
  if exists(select 1 from webhook_concurrency_g8.conversions)
     or exists(select 1 from webhook_concurrency_g8.audit)
     or (select state from webhook_concurrency_g8.inbox where id=1) <> 'processing' then
    raise exception 'G8 rollback left partial finalization state';
  end if;
end $$;
drop schema webhook_concurrency_g8 cascade;
SQL

echo "G8 concurrency, duplicate-event and rollback contracts passed."

#!/usr/bin/env bash
set -euo pipefail

# G32 uses only the disposable PostgreSQL 17 service configured in GitHub Actions.
psql -v ON_ERROR_STOP=1 <<'SQL'
drop schema if exists finance_concurrency_g32 cascade;
create schema finance_concurrency_g32;
create table finance_concurrency_g32.inbox(
 provider_key text not null,event_id text not null,digest text not null,
 payout_id integer,state text not null default 'received',
 primary key(provider_key,event_id)
);
create table finance_concurrency_g32.conflicts(
 id bigint generated always as identity primary key,provider_key text,event_id text,
 original_digest text,new_digest text,reason text not null
);
create function finance_concurrency_g32.reject_conflict_mutation() returns trigger language plpgsql as $trigger$ begin raise exception 'conflict_log_append_only' using errcode='23514'; end $trigger$;
create trigger conflict_log_immutable before update or delete on finance_concurrency_g32.conflicts for each row execute function finance_concurrency_g32.reject_conflict_mutation();
create table finance_concurrency_g32.payouts(
 id integer primary key,status text not null check(status in ('processing','paid','failed'))
);
create table finance_concurrency_g32.audit(
 payout_id integer not null,event_id text not null,status_after text not null
);
create function finance_concurrency_g32.receive_event(
 p_provider text,p_event text,p_digest text,p_payout integer,p_hold boolean default false
) returns text language plpgsql as $$
declare v_inserted text; v_existing finance_concurrency_g32.inbox%rowtype;
begin
 insert into finance_concurrency_g32.inbox(provider_key,event_id,digest,payout_id,state)
 values(p_provider,p_event,p_digest,p_payout,'received')
 on conflict(provider_key,event_id) do nothing
 returning digest into v_inserted;
 if found then
  if p_hold then perform pg_sleep(1); end if;
  return 'accepted';
 end if;
 select * into v_existing from finance_concurrency_g32.inbox
 where provider_key=p_provider and event_id=p_event for update;
 if v_existing.digest=p_digest and v_existing.payout_id is not distinct from p_payout then
  return 'duplicate';
 end if;
 insert into finance_concurrency_g32.conflicts(provider_key,event_id,original_digest,new_digest,reason)
 values(p_provider,p_event,v_existing.digest,p_digest,'digest_or_payout_conflict');
 if v_existing.state='received' then
  update finance_concurrency_g32.inbox set state='quarantined'
  where provider_key=p_provider and event_id=p_event;
 end if;
 return 'conflict';
end $$;
create function finance_concurrency_g32.finalize(
 p_payout integer,p_event text,p_outcome text,p_hold boolean default false
) returns text language plpgsql as $$
declare v_status text;
begin
 select status into v_status from finance_concurrency_g32.payouts where id=p_payout for update;
 if not found then raise exception 'payout_missing'; end if;
 if v_status<>'processing' then
  update finance_concurrency_g32.inbox set state='quarantined'
  where event_id=p_event and payout_id=p_payout and state='received';
  return 'already_finalized';
 end if;
 if p_hold then perform pg_sleep(1); end if;
 if p_outcome not in ('paid','failed') then raise exception 'invalid_outcome'; end if;
 update finance_concurrency_g32.payouts set status=p_outcome where id=p_payout;
 insert into finance_concurrency_g32.audit(payout_id,event_id,status_after)
 values(p_payout,p_event,p_outcome);
 update finance_concurrency_g32.inbox set state='processed'
 where event_id=p_event and payout_id=p_payout and state='received';
 return 'finalized';
end $$;
insert into finance_concurrency_g32.payouts values(1,'processing');
insert into finance_concurrency_g32.inbox(provider_key,event_id,digest,payout_id)
values('mock','settle-A','a',1),('mock','settle-B','b',1);
SQL

# Concurrent duplicate delivery: session A owns the unique insert while B races it.
psql -v ON_ERROR_STOP=1 -Atqc "select finance_concurrency_g32.receive_event('mock','evt-race','same-digest',1,true)" >/tmp/g32-event-a.log 2>&1 &
event_a=$!
sleep 0.15
psql -v ON_ERROR_STOP=1 -Atqc "select finance_concurrency_g32.receive_event('mock','evt-race','same-digest',1,false)" >/tmp/g32-event-b.log 2>&1 &
event_b=$!
wait "$event_a"
wait "$event_b"
results="$(cat /tmp/g32-event-a.log /tmp/g32-event-b.log | sort | tr '\n' ' ')"
if [[ "$results" != "accepted duplicate " ]]; then
 echo "G32 failure: concurrent same-event results expected accepted+duplicate, got '$results'"
 exit 1
fi
count="$(psql -v ON_ERROR_STOP=1 -Atqc "select count(*) from finance_concurrency_g32.inbox where provider_key='mock' and event_id='evt-race'")"
[[ "$count" == "1" ]] || { echo "G32 failure: expected one inbox row, got $count"; exit 1; }

# A changed digest is quarantined and creates an append-only conflict.
conflict="$(psql -v ON_ERROR_STOP=1 -Atqc "select finance_concurrency_g32.receive_event('mock','evt-race','changed-digest',1,false)")"
[[ "$conflict" == "conflict" ]] || { echo "G32 failure: changed digest not conflicted"; exit 1; }
state="$(psql -v ON_ERROR_STOP=1 -Atqc "select state from finance_concurrency_g32.inbox where event_id='evt-race'")"
[[ "$state" == "quarantined" ]] || { echo "G32 failure: pending conflict not quarantined"; exit 1; }
conflicts="$(psql -v ON_ERROR_STOP=1 -Atqc "select count(*) from finance_concurrency_g32.conflicts where event_id='evt-race'")"
[[ "$conflicts" == "1" ]] || { echo "G32 failure: conflict record missing"; exit 1; }
if psql -v ON_ERROR_STOP=1 -c "update finance_concurrency_g32.conflicts set reason='tampered' where event_id='evt-race'" >/tmp/g32-conflict-mutation.log 2>&1; then
 echo "G32 failure: append-only conflict log accepted mutation"
 exit 1
fi

# Two distinct callback events compete to finalize the same payout.
psql -v ON_ERROR_STOP=1 -Atqc "select finance_concurrency_g32.finalize(1,'settle-A','paid',true)" >/tmp/g32-payout-a.log 2>&1 &
payout_a=$!
sleep 0.15
psql -v ON_ERROR_STOP=1 -Atqc "select finance_concurrency_g32.finalize(1,'settle-B','failed',false)" >/tmp/g32-payout-b.log 2>&1 &
payout_b=$!
wait "$payout_a"
wait "$payout_b"
pa="$(cat /tmp/g32-payout-a.log)"
pb="$(cat /tmp/g32-payout-b.log)"
if [[ "$pa" != "finalized" || "$pb" != "already_finalized" ]]; then
 echo "G32 failure: competing finalizers expected finalized/already_finalized, got '$pa'/'$pb'"
 exit 1
fi
status="$(psql -v ON_ERROR_STOP=1 -Atqc "select status from finance_concurrency_g32.payouts where id=1")"
audits="$(psql -v ON_ERROR_STOP=1 -Atqc "select count(*) from finance_concurrency_g32.audit where payout_id=1")"
loser="$(psql -v ON_ERROR_STOP=1 -Atqc "select state from finance_concurrency_g32.inbox where event_id='settle-B'")"
[[ "$status" == "paid" && "$audits" == "1" && "$loser" == "quarantined" ]] || {
 echo "G32 failure: final payout state/audit/loser quarantine invariant failed"
 exit 1
}

# Audit failure must roll back the payout transition and inbox state together.
psql -v ON_ERROR_STOP=1 <<'SQL'
insert into finance_concurrency_g32.payouts values(2,'processing');
insert into finance_concurrency_g32.inbox(provider_key,event_id,digest,payout_id)
values('mock','settle-rollback','c',2);
alter table finance_concurrency_g32.audit add constraint reject_rollback_fixture
 check(event_id<>'settle-rollback') not valid;
SQL
if psql -v ON_ERROR_STOP=1 <<'SQL' >/tmp/g32-rollback.log 2>&1
begin;
select finance_concurrency_g32.finalize(2,'settle-rollback','paid',false);
commit;
SQL
then
 echo "G32 failure: injected audit constraint unexpectedly allowed finalization"
 exit 1
fi
rollback_state="$(psql -v ON_ERROR_STOP=1 -Atqc "select status||':'||(select state from finance_concurrency_g32.inbox where event_id='settle-rollback') from finance_concurrency_g32.payouts where id=2")"
[[ "$rollback_state" == "processing:received" ]] || {
 echo "G32 failure: audit error left partial state '$rollback_state'"
 exit 1
}
psql -v ON_ERROR_STOP=1 -c "drop schema finance_concurrency_g32 cascade" >/dev/null
echo "G32 concurrent event delivery, single payout finalization and rollback contracts passed."

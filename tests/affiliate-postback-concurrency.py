#!/usr/bin/env python3
"""Independent-session PostgreSQL 17 concurrency tests for the draft postback RPC."""
import os, subprocess, threading

os.environ.setdefault("PGOPTIONS", "-c statement_timeout=20s -c lock_timeout=10s")

DSN = os.environ.get("DATABASE_URL")
if not DSN:
    # GitHub Actions service-container defaults.
    DSN = "postgresql://postgres:postgres@localhost:5432/kapay_affiliate_concurrency"
PSQL = ["psql", DSN, "-X", "-v", "ON_ERROR_STOP=1", "-v", "VERBOSITY=verbose", "-Atq"]
ROLE = "set role service_role; "
CLICK = "concurrency-click"
TS = "2026-12-08T10:00:00Z"

def call_sql(event, digest, conversion, status="pending", commission="12.00", amount="120.00"):
    cm = "null,null" if commission is None else f"{commission},'USD'"
    return (f"select outcome || '|' || coalesce(conversion_id::text,'') "
            f"from private.ingest_affiliate_conversion('rewardful','{event}',decode(repeat('{digest}',32),'hex'),"
            f"'{CLICK}','{conversion}','sale','{status}',{amount},'USD',{cm},'{TS}');")

def run_pair(case, calls):
    outputs = [None, None]
    errors = [None, None]
    def psql(sql, timeout=20):
        return subprocess.run(PSQL + ["-c", sql], text=True, capture_output=True, timeout=timeout)
    def worker(i):
        # Each barrier stage is a separate psql invocation, so the ready row
        # commits before the worker waits for its peer.
        ready=psql(f"insert into public.concurrency_barrier values ('{case}','w{i}')")
        if ready.returncode:
            errors[i]=ready.stderr.strip()
            return
        gate=(f"do $$ declare until_at timestamptz := clock_timestamp()+interval '15 seconds'; "
              f"begin loop exit when (select count(*) from public.concurrency_barrier where case_key='{case}')=2; "
              f"if clock_timestamp()>until_at then raise exception 'barrier_timeout'; end if; "
              f"perform pg_sleep(0.005); end loop; end $$;")
        waited=psql(gate)
        if waited.returncode:
            errors[i]=waited.stderr.strip()
            return
        result=psql(ROLE+calls[i],timeout=25)
        outputs[i]=result.stdout.strip()
        errors[i]=result.stderr.strip() if result.returncode else None
    threads=[threading.Thread(target=worker,args=(i,)) for i in range(2)]
    for t in threads: t.start()
    for t in threads: t.join()
    return outputs, errors

def scalar(sql):
    r = subprocess.run(PSQL + ["-c", sql], text=True, capture_output=True, timeout=15)
    if r.returncode: raise AssertionError(r.stderr)
    return r.stdout.strip()

def assert_counts(conversion, receipts, commissions=1):
    assert scalar(f"select count(*) from public.affiliate_conversions where external_conversion_id='{conversion}'") == "1"
    assert scalar(f"select count(*) from private.affiliate_provider_event_receipts where provider_event_id like 'evt-{conversion}-%' and state='processed'") == str(receipts)
    assert scalar(f"select count(*) from public.affiliate_commissions c join public.affiliate_conversions v on v.id=c.conversion_id where v.external_conversion_id='{conversion}'") == str(commissions)

def require_no_errors(errors):
    bad=[e for e in errors if e]
    if bad: raise AssertionError("Concurrent worker SQL failed: " + " | ".join(bad))

# 1. Same provider event and same digest: exactly one accepted and one duplicate.
out,err=run_pair("same-event-same-digest",[
    call_sql("evt-conv-same-1","11","conv-same"),
    call_sql("evt-conv-same-1","11","conv-same")])
require_no_errors(err)
assert sorted(x.split("|")[0] for x in out)==["accepted","duplicate"], (out,err)
assert_counts("conv-same",1)

# 2. Same provider event but different digest: one winner, one conflict.
out,err=run_pair("same-event-different-digest",[
    call_sql("evt-conv-conflict-1","22","conv-conflict"),
    call_sql("evt-conv-conflict-1","33","conv-conflict")])
require_no_errors(err)
assert sorted(x.split("|")[0] for x in out)==["accepted","conflict"], (out,err)
assert_counts("conv-conflict",1)

# 3. Different event IDs race to create the same conversion identity.
# A unique-index loser may raise 23505; its transaction must roll back its receipt.
out,err=run_pair("distinct-events-same-conversion",[
    call_sql("evt-conv-identity-a","44","conv-identity"),
    call_sql("evt-conv-identity-b","44","conv-identity")])
for i,e in enumerate(err):
    if e and "affiliate_conversions_source_external_conversion_id_key" not in e:
        raise AssertionError("Unexpected SQL error in identity race: "+e)
    if e and "affiliate_conversions_source_external_conversion_id_key" in e:
        retry=subprocess.run(PSQL+["-c",ROLE+call_sql(
            "evt-conv-identity-"+("a" if i==0 else "b"),"44","conv-identity")],
            text=True,capture_output=True,timeout=20)
        if retry.returncode: raise AssertionError("Retry after unique violation failed: "+retry.stderr)
        out[i]=retry.stdout.strip()
assert all(x.startswith("accepted|") for x in out), (out,err)
assert scalar("select count(*) from public.affiliate_conversions where external_conversion_id='conv-identity'")=="1"
assert scalar("select count(*) from public.affiliate_commissions c join public.affiliate_conversions v on v.id=c.conversion_id where v.external_conversion_id='conv-identity'")=="1"
assert scalar("select count(*) from private.affiliate_provider_event_receipts where provider_event_id in ('evt-conv-identity-a','evt-conv-identity-b') and state='processed'")=="2"

# 4. Two valid but mutually exclusive transitions race from pending.
# Seed the existing conversion first so this specifically tests row-lock serialization.
seed=subprocess.run(PSQL+["-c",ROLE+call_sql("evt-conv-status-seed","54","conv-status")],text=True,capture_output=True,timeout=20)
if seed.returncode or not seed.stdout.strip().startswith("accepted|"):
    raise AssertionError("Could not seed pending conversion for transition race: "+seed.stderr)
# Row locking must allow one transition and reject the stale competing transition.
out,err=run_pair("status-transition-race",[
    call_sql("evt-conv-status-approved","55","conv-status","approved"),
    call_sql("evt-conv-status-rejected","66","conv-status","rejected")])
statuses=[x.split("|")[0] for x in out if x]
assert statuses.count("accepted")==1, (out,err)
# The losing transition is an expected transaction error and its receipt must roll back.
if not any(e and "affiliate_conversion_status_transition_invalid" in e for e in err):
    raise AssertionError("Expected stale concurrent status transition to be rejected: "+str((out,err)))
assert scalar("select count(*) from public.affiliate_conversions where external_conversion_id='conv-status'")=="1"
assert scalar("select count(*) from public.affiliate_commissions c join public.affiliate_conversions v on v.id=c.conversion_id where v.external_conversion_id='conv-status' and c.status=v.status")=="1"
assert scalar("select count(*) from private.affiliate_provider_event_receipts where provider_event_id in ('evt-conv-status-approved','evt-conv-status-rejected') and state='processed'")=="1"

# 5. Commission failure must roll back receipt and conversion; retry same event after removing fault.
failed=subprocess.run(PSQL+["-c",ROLE+call_sql("evt-conv-rollback-1","77","conv-rollback","pending","13.37")],
    text=True,capture_output=True,timeout=20)
if failed.returncode==0 or "simulated_commission_insert_failure" not in failed.stderr:
    raise AssertionError("Injected commission failure was not observed: "+failed.stderr)
assert scalar("select count(*) from private.affiliate_provider_event_receipts where provider_event_id='evt-conv-rollback-1'")=="0"
assert scalar("select count(*) from public.affiliate_conversions where external_conversion_id='conv-rollback'")=="0"
subprocess.run(PSQL+["-c","drop trigger fail_test_commission_insert on public.affiliate_commissions;"],check=True,capture_output=True,text=True)
retry=subprocess.run(PSQL+["-c",ROLE+call_sql("evt-conv-rollback-1","77","conv-rollback")],
    text=True,capture_output=True,timeout=20)
if retry.returncode or not retry.stdout.strip().startswith("accepted|"):
    raise AssertionError("Retry after rollback did not succeed: "+retry.stderr)
assert_counts("conv-rollback",1)

print("PASS: five independent-session postback concurrency/rollback scenarios")

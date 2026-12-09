#!/usr/bin/env python3
"""Independent-session identity/idempotency races for Rewardful's atomic RPC."""
import json
import os
import subprocess
import threading

DSN = os.environ["REWARDFUL_CONCURRENCY_DATABASE_URL"]
PSQL = ["psql", DSN, "-X", "-v", "ON_ERROR_STOP=1", "-Atq"]
os.environ.setdefault("PGOPTIONS", "-c statement_timeout=20s -c lock_timeout=10s")


def psql(sql, timeout=25):
    return subprocess.run(PSQL + ["-c", sql], text=True, capture_output=True, timeout=timeout)


def scalar(sql):
    result = psql(sql, 15)
    if result.returncode:
        raise AssertionError(result.stderr)
    return result.stdout.strip()


def run_pair(case, statements):
    outputs = [None, None]
    errors = [None, None]

    def worker(index):
        ready = psql(
            "insert into public.rewardful_concurrency_barrier "
            f"values ('{case}', 'w{index}')"
        )
        if ready.returncode:
            errors[index] = ready.stderr.strip()
            return
        gate = (
            "do $$ declare until_at timestamptz := clock_timestamp()+interval '15 seconds'; "
            "begin loop exit when (select count(*) from public.rewardful_concurrency_barrier "
            f"where case_key='{case}')=2; "
            "if clock_timestamp()>until_at then raise exception 'barrier_timeout'; end if; "
            "perform pg_sleep(0.005); end loop; end $$;"
        )
        waited = psql(gate)
        if waited.returncode:
            errors[index] = waited.stderr.strip()
            return
        result = psql(statements[index])
        outputs[index] = result.stdout.strip()
        errors[index] = None if result.returncode == 0 else result.stderr.strip()

    threads = [threading.Thread(target=worker, args=(i,)) for i in range(2)]
    for thread in threads:
        thread.start()
    for thread in threads:
        thread.join()
    return outputs, errors


def rpc_sale(event_id, digest_nibble, sale_id, commission_id):
    payload = {
        "kind": "sale",
        "provider_sale_id": sale_id,
        "provider_referral_id": "referral-rpc-race",
        "amount_minor": "1000",
        "currency": "USD",
        "minor_unit_scale": "2",
        "provider_state": "completed",
        "commissions": [{
            "provider_commission_id": commission_id,
            "amount_minor": "300",
            "currency": "USD",
            "minor_unit_scale": "2",
            "provider_state": "pending"
        }]
    }
    payload_sql = "$rewardful_json$" + json.dumps(payload, separators=(",", ":")) + "$rewardful_json$::jsonb"
    return (
        "select outcome from private.ingest_rewardful_event_v1("
        f"'{event_id}',null,'normalized.sale',decode(repeat('{digest_nibble}',64),'hex'),{payload_sql});"
    )


def rpc_adjustment(event_id, digest_nibble, adjustment_id):
    payload = {
        "kind": "sale_adjustment",
        "provider_sale_id": "sale-rpc-race",
        "provider_adjustment_id": adjustment_id,
        "adjustment_type": "refund",
        "amount_minor": "100",
        "currency": "USD",
        "minor_unit_scale": "2"
    }
    payload_sql = "$rewardful_json$" + json.dumps(payload, separators=(",", ":")) + "$rewardful_json$::jsonb"
    return (
        "select outcome from private.ingest_rewardful_event_v1("
        f"'{event_id}',null,'normalized.sale.refunded',decode(repeat('{digest_nibble}',64),'hex'),{payload_sql});"
    )


# Two distinct event IDs describe the same sale and same commission object.
# Both deliveries must be processed without duplicate business rows.
out, err = run_pair("same-sale-object-different-events", [
    rpc_sale("sale-object-event-a", "a", "sale-identity-race", "commission-identity-race"),
    rpc_sale("sale-object-event-b", "b", "sale-identity-race", "commission-identity-race")
])
if any(error is not None for error in err) or out != ["processed", "processed"]:
    raise AssertionError(f"same sale/commission identity race failed: out={out}, err={err}")
if scalar("select count(*) from private.affiliate_provider_sales where provider_sale_id='sale-identity-race'") != "1":
    raise AssertionError("same provider sale identity created duplicate sale rows")
if scalar("select count(*) from private.affiliate_provider_commissions where provider_commission_id='commission-identity-race'") != "1":
    raise AssertionError("same provider commission identity created duplicate commission rows")

# Two event IDs carry the same provider adjustment identity and exact content.
# Both events are durably processed, but the append-only adjustment is inserted once.
out, err = run_pair("same-adjustment-object-different-events", [
    rpc_adjustment("same-adjustment-event-a", "c", "same-provider-adjustment"),
    rpc_adjustment("same-adjustment-event-b", "d", "same-provider-adjustment")
])
if any(error is not None for error in err) or out != ["processed", "processed"]:
    raise AssertionError(f"same adjustment identity race failed: out={out}, err={err}")
if scalar("select count(*) from private.affiliate_sale_adjustments where provider_adjustment_id='same-provider-adjustment'") != "1":
    raise AssertionError("same provider adjustment identity was double-counted")

# Same event ID + same digest: exactly one first processing and one duplicate.
payload = {
    "kind": "sale_adjustment",
    "provider_sale_id": "sale-rpc-race",
    "provider_adjustment_id": "same-event-exact-adjustment",
    "adjustment_type": "refund",
    "amount_minor": "50",
    "currency": "USD",
    "minor_unit_scale": "2"
}
payload_sql = "$rewardful_json$" + json.dumps(payload, separators=(",", ":")) + "$rewardful_json$::jsonb"
same_event_sql = (
    "select outcome from private.ingest_rewardful_event_v1("
    "'same-event-exact-id',null,'normalized.sale.refunded',decode(repeat('e',64),'hex'),"
    f"{payload_sql});"
)
out, err = run_pair("same-event-same-digest", [same_event_sql, same_event_sql])
if any(error is not None for error in err) or sorted(out) != ["duplicate", "processed"]:
    raise AssertionError(f"same event exact redelivery race failed: out={out}, err={err}")

# Same event ID + different digest: one event wins; the other must be recorded
# as a durable conflict rather than overwriting the original receipt.
payload_a = dict(payload, provider_adjustment_id="conflict-adjustment-a")
payload_b = dict(payload, provider_adjustment_id="conflict-adjustment-b")
def event_sql(payload_value, nibble):
    encoded = "$rewardful_json$" + json.dumps(payload_value, separators=(",", ":")) + "$rewardful_json$::jsonb"
    return (
        "select outcome from private.ingest_rewardful_event_v1("
        "'same-event-conflicting-id',null,'normalized.sale.refunded',"
        f"decode(repeat('{nibble}',64),'hex'),{encoded});"
    )
out, err = run_pair("same-event-different-digest", [
    event_sql(payload_a, "1"),
    event_sql(payload_b, "2")
])
if any(error is not None for error in err) or sorted(out) != ["conflict", "processed"]:
    raise AssertionError(f"same event conflicting digest race failed: out={out}, err={err}")
if scalar("select count(*) from private.affiliate_provider_event_conflicts where provider_event_id='same-event-conflicting-id'") != "1":
    raise AssertionError("concurrent event digest conflict was not durably recorded")


# Concurrent provider lifecycle updates: the final row must hold the maximal
# provider_updated_at watermark regardless of which independent session wins.
def lifecycle_sale(event_id, state, object_updated, event_created):
    return (
        "select private.reconcile_rewardful_provider_lifecycle_v1("
        "'sale','sale-rpc-race','%s',false,null,"
        "'%s'::timestamptz,'%s'::timestamptz,'%s');"
        % (state, object_updated, event_created, event_id)
    )

out, err = run_pair("sale-lifecycle-order-race", [
    lifecycle_sale("sale-life-older", "older_state", "2026-12-09T11:00:00Z", "2026-12-09T11:01:00Z"),
    lifecycle_sale("sale-life-newer", "newer_state", "2026-12-09T12:00:00Z", "2026-12-09T12:01:00Z")
])
if any(error is not None for error in err):
    raise AssertionError(f"lifecycle race SQL failed: out={out}, err={err}")
if scalar("select provider_state from private.affiliate_provider_sales where provider_sale_id='sale-rpc-race'") != "newer_state":
    raise AssertionError(f"stale lifecycle event overwrote newer state: {out}")
if scalar("select provider_updated_at::text from private.affiliate_provider_sales where provider_sale_id='sale-rpc-race'") != "2026-12-09 12:00:00+00":
    raise AssertionError("lifecycle watermark did not converge to newest provider_updated_at")

# Concurrent commission lifecycle updates use the same row-lock and watermark rules.
def lifecycle_commission(event_id, state, object_updated, event_created):
    return (
        "select private.reconcile_rewardful_provider_lifecycle_v1("
        "'commission','commission-rpc-race','%s',false,null,"
        "'%s'::timestamptz,'%s'::timestamptz,'%s');"
        % (state, object_updated, event_created, event_id)
    )

out, err = run_pair("commission-lifecycle-order-race", [
    lifecycle_commission("commission-life-older", "pending", "2026-12-09T11:00:00Z", "2026-12-09T11:01:00Z"),
    lifecycle_commission("commission-life-newer", "due", "2026-12-09T12:00:00Z", "2026-12-09T12:01:00Z")
])
if any(error is not None for error in err):
    raise AssertionError(f"commission lifecycle race SQL failed: out={out}, err={err}")
if scalar("select provider_state from private.affiliate_provider_commissions where provider_commission_id='commission-rpc-race'") != "due":
    raise AssertionError(f"stale commission lifecycle event overwrote newer state: {out}")
if scalar("select provider_updated_at::text from private.affiliate_provider_commissions where provider_commission_id='commission-rpc-race'") != "2026-12-09 12:00:00+00":
    raise AssertionError("commission lifecycle watermark did not converge to newest provider_updated_at")

print("PASS: four independent-session Rewardful RPC identity races plus sale and commission lifecycle ordering (sale/commission identity, adjustment identity, exact event replay, conflicting event digest)")

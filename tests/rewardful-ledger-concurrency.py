#!/usr/bin/env python3
"""Independent PostgreSQL sessions for Rewardful refund/commission adjustment races."""
import os, subprocess, threading, json

DSN=os.environ["REWARDFUL_CONCURRENCY_DATABASE_URL"]
PSQL=["psql",DSN,"-X","-v","ON_ERROR_STOP=1","-Atq"]
os.environ.setdefault("PGOPTIONS","-c statement_timeout=20s -c lock_timeout=10s")

def run_pair(case, statements):
    out=[None,None]; err=[None,None]
    def worker(i):
        def p(sql):
            return subprocess.run(PSQL+["-c",sql],text=True,capture_output=True,timeout=25)
        ready=p(f"insert into public.rewardful_concurrency_barrier values ('{case}','w{i}')")
        if ready.returncode: err[i]=ready.stderr.strip(); return
        gate=(f"do $$ declare until_at timestamptz := clock_timestamp()+interval '15 seconds'; "
              f"begin loop exit when (select count(*) from public.rewardful_concurrency_barrier where case_key='{case}')=2; "
              f"if clock_timestamp()>until_at then raise exception 'barrier_timeout'; end if; "
              f"perform pg_sleep(0.005); end loop; end $$;")
        waited=p(gate)
        if waited.returncode: err[i]=waited.stderr.strip(); return
        result=p(statements[i])
        out[i]=result.stdout.strip()
        err[i]=None if result.returncode==0 else result.stderr.strip()
    ts=[threading.Thread(target=worker,args=(i,)) for i in range(2)]
    for t in ts:t.start()
    for t in ts:t.join()
    return out,err

def scalar(sql):
    r=subprocess.run(PSQL+["-c",sql],text=True,capture_output=True,timeout=15)
    if r.returncode: raise AssertionError(r.stderr)
    return r.stdout.strip()

def insert_sale_adjustment(pid, amount, event):
    return ("insert into private.affiliate_sale_adjustments("
      "sale_id,provider_id,provider_adjustment_id,adjustment_type,amount_minor,"
      "currency,minor_unit_scale,source_event_id) "
      "select id,'rewardful','%s','refund',%s,'USD',2,'%s' "
      "from private.affiliate_provider_sales where provider_sale_id='sale-refund-race';"%
      (pid,amount,event))

def insert_commission_adjustment(pid, amount, event):
    return ("insert into private.affiliate_commission_adjustments("
      "commission_id,provider_id,provider_adjustment_id,adjustment_type,amount_minor,"
      "currency,minor_unit_scale,source_event_id) "
      "select id,'rewardful','%s','refund',%s,'USD',2,'%s' "
      "from private.affiliate_provider_commissions where provider_commission_id='commission-refund-race';"%
      (pid,amount,event))

# Sale is 10,000 minor units, with 6,000 already refunded. Two concurrent
# 3,000 refunds would total 12,000; exactly one must commit and one must fail.
out,err=run_pair("sale-refund-race",[
    insert_sale_adjustment("sale-refund-race-a",3000,"event-sale-race-a"),
    insert_sale_adjustment("sale-refund-race-b",3000,"event-sale-race-b")])
success=sum(e is None for e in err)
rejected=sum(bool(e and "rewardful_cumulative_sale_refund_exceeds_sale" in e) for e in err)
if success!=1 or rejected!=1:
    raise AssertionError(f"Sale race must have one commit and one cap rejection: out={out}, err={err}")
if scalar("select refund_amount_minor from private.affiliate_provider_sales where provider_sale_id='sale-refund-race'")!="9000":
    raise AssertionError("Sale refund snapshot must equal 9,000 after the serialized race")
if scalar("select count(*) from private.affiliate_sale_adjustments where sale_id=(select id from private.affiliate_provider_sales where provider_sale_id='sale-refund-race')")!="2":
    raise AssertionError("Expected seed plus exactly one concurrent sale adjustment")

# Same sale provider adjustment identity must be unique even if concurrent
# deliveries use different source event IDs.
out,err=run_pair("duplicate-sale-adjustment-id",[
    insert_sale_adjustment("sale-refund-duplicate-id",100,"event-sale-duplicate-a"),
    insert_sale_adjustment("sale-refund-duplicate-id",100,"event-sale-duplicate-b")])
success=sum(e is None for e in err)
duplicate=sum(bool(e and "affiliate_sale_adjustments_provider_uidx" in e) for e in err)
if success!=1 or duplicate!=1:
    raise AssertionError(f"Duplicate sale adjustment identity was not serialized by unique key: {out}, {err}")

# Commission is 1,000, with 600 already adjusted. Two concurrent 300
# adjustments would total 1,200; exactly one must commit and one must fail.
out,err=run_pair("commission-adjustment-race",[
    insert_commission_adjustment("commission-adjustment-race-a",300,"event-commission-race-a"),
    insert_commission_adjustment("commission-adjustment-race-b",300,"event-commission-race-b")])
success=sum(e is None for e in err)
rejected=sum(bool(e and "rewardful_cumulative_commission_adjustment_exceeds_commission" in e) for e in err)
if success!=1 or rejected!=1:
    raise AssertionError(f"Commission race must have one commit and one cap rejection: {out}, {err}")
if scalar("select count(*) from private.affiliate_commission_adjustments where commission_id=(select id from private.affiliate_provider_commissions where provider_commission_id='commission-refund-race')")!="2":
    raise AssertionError("Expected seed plus exactly one concurrent commission adjustment")


# Exercise the actual atomic RPC from two independent sessions. Parent rows are
# locked FOR UPDATE by the RPC before adjustment triggers run; one competing
# refund must commit and the other must be rejected by the cumulative cap.
def rpc_adjustment(event_id, digest_byte, kind, target_id, adjustment_id, amount):
    target_key = "provider_sale_id" if kind=="sale_adjustment" else "provider_commission_id"
    payload = {
      "kind": kind,
      target_key: target_id,
      "provider_adjustment_id": adjustment_id,
      "adjustment_type": "refund",
      "amount_minor": str(amount),
      "currency": "USD",
      "minor_unit_scale": "2"
    }
    payload_sql = "$rewardful_json$" + json.dumps(payload, separators=(",", ":")) + "$rewardful_json$::jsonb"
    return ("select outcome from private.ingest_rewardful_event_v1("
      "'%s',null,'normalized.%s',decode(repeat('%s',32),'hex'),%s);" %
      (event_id, kind, digest_byte, payload_sql))

out,err=run_pair("rpc-sale-adjustment-race",[
    rpc_adjustment("rpc-sale-race-event-a","a","sale_adjustment","sale-rpc-race","rpc-sale-race-a",3000),
    rpc_adjustment("rpc-sale-race-event-b","b","sale_adjustment","sale-rpc-race","rpc-sale-race-b",3000)])
success=sum(e is None and o=="processed" for o,e in zip(out,err))
rejected=sum(bool(e and "rewardful_cumulative_sale_refund_exceeds_sale" in e) for e in err)
if success!=1 or rejected!=1:
    raise AssertionError(f"Atomic RPC sale race failed: out={out}, err={err}")
if scalar("select refund_amount_minor from private.affiliate_provider_sales where provider_sale_id='sale-rpc-race'")!="9000":
    raise AssertionError("Atomic RPC sale race did not serialize to 9,000")

out,err=run_pair("rpc-commission-adjustment-race",[
    rpc_adjustment("rpc-commission-race-event-a","c","commission_adjustment","commission-rpc-race","rpc-commission-race-a",300),
    rpc_adjustment("rpc-commission-race-event-b","d","commission_adjustment","commission-rpc-race","rpc-commission-race-b",300)])
success=sum(e is None and o=="processed" for o,e in zip(out,err))
rejected=sum(bool(e and "rewardful_cumulative_commission_adjustment_exceeds_commission" in e) for e in err)
if success!=1 or rejected!=1:
    raise AssertionError(f"Atomic RPC commission race failed: out={out}, err={err}")
if scalar("select count(*) from private.affiliate_commission_adjustments where commission_id=(select id from private.affiliate_provider_commissions where provider_commission_id='commission-rpc-race')")!="2":
    raise AssertionError("Atomic RPC commission race did not leave seed plus one adjustment")

print("PASS: five independent-session Rewardful adjustment races including atomic RPC sale and commission lock ordering")


# frozen_string_literal: true
require "json"
require_relative "../scripts/acat-cross-system-evidence-gate"
G=ACAT::EvidenceExchangeGate
def ck(n,v);raise "FAIL #{n}" unless v;puts "PASS #{n}";end
def d(c);"sha256:"+c*64;end
def fx
 {"event"=>{"event_id"=>"evt.001","event_type"=>"evidence.claim.updated","source"=>"satellite.research","target"=>"satellite.verification","correlation_id"=>"corr.001","idempotency_key"=>"idem.001","schema_version"=>"1.0","sequence"=>12,"payload_digest"=>d("a"),"provenance_digest"=>d("b"),"capability_review_digest"=>d("c"),"classification"=>"internal","emitted_at"=>"2026-12-15T06:00:00Z","expires_at"=>"2026-12-15T07:00:00Z"},
 "policy"=>{"allowed_event_types"=>["evidence.claim.updated"],"allowed_sources"=>["satellite.research"],"allowed_targets"=>["satellite.verification"],"sequence_floor"=>{"satellite.research"=>10},"seen_event_ids"=>[],"seen_idempotency_keys"=>[],"max_classification"=>"restricted"}}
end
s=fx;ck("eligible envelope",G.evaluate(s)["decision"]=="evidence_event_eligible_for_human_review")
s=fx;ck("deterministic",G.evaluate(s)["report_digest"]==G.evaluate(s)["report_digest"])
s=fx;ck("no dispatch authority",G.evaluate(s).dig("transport_contract","event_dispatched")==false)
s=fx;s["event"]["event_type"]="unknown.event";ck("unknown event quarantined",G.evaluate(s)["decision"]=="quarantine")
s=fx;s["event"]["source"]="untrusted.source";ck("unknown source quarantined",G.evaluate(s)["decision"]=="quarantine")
s=fx;s["event"]["target"]="unregistered.target";ck("unknown target quarantined",G.evaluate(s)["decision"]=="quarantine")
s=fx;s["event"]["sequence"]=9;ck("sequence rollback quarantined",G.evaluate(s)["decision"]=="quarantine")
s=fx;s["policy"]["seen_event_ids"]=["evt.001"];ck("duplicate event quarantined",G.evaluate(s)["decision"]=="quarantine")
s=fx;s["policy"]["seen_idempotency_keys"]=["idem.001"];ck("duplicate idempotency quarantined",G.evaluate(s)["decision"]=="quarantine")
s=fx;s["event"]["payload_digest"]="bad";ck("invalid digest held",G.evaluate(s)["decision"]=="hold")
s=fx;s["event"]["classification"]="secret";ck("invalid classification held",G.evaluate(s)["decision"]=="hold")
s=fx;s["event"]["classification"]="restricted";s["policy"]["max_classification"]="internal";ck("classification escalation quarantined",G.evaluate(s)["decision"]=="quarantine")
s=fx;s["event"]["expires_at"]="2026-12-17T06:00:00Z";ck("long TTL held",G.evaluate(s)["decision"]=="hold")
s=fx;s["event"]["api_key"]="leak";ck("secret field quarantined",G.evaluate(s)["decision"]=="quarantine")
s=fx;s["event"]["schema_version"]="2.0";ck("unsupported schema held",G.evaluate(s)["decision"]=="hold")
ck("malformed fails closed",G.evaluate({"bad"=>true})["decision"]=="quarantine")
puts "16 tests, 16 assertions"

# frozen_string_literal: true
require "json"
require_relative "../scripts/acat-federated-capability-gate"
G=ACAT::CapabilityRequestGate
def ck(n,v);raise "FAIL #{n}" unless v;puts "PASS #{n}";end
def d(c);"sha256:"+c*64;end
def fx
 {"request"=>{"request_id"=>"req.001","subject_id"=>"satellite.research","adapter_id"=>"github.adapter","resource"=>"repo.acat","action"=>"read","purpose"=>"evidence_retrieval","audience"=>"github.adapter","requested_scopes"=>["github:contents:read"],"issued_at"=>"2026-12-15T06:00:00Z","expires_at"=>"2026-12-15T06:30:00Z","budget"=>{"max_calls"=>10,"max_cost_microunits"=>0}},
 "policy"=>{"allowed_scopes"=>["github:contents:read"],"adapter_audience"=>"github.adapter","policy_digest"=>d("a"),"revocation_snapshot_digest"=>d("b"),"allowed_purposes"=>["evidence_retrieval"],"budget_ceiling"=>{"max_calls"=>20,"max_cost_microunits"=>0}}}
end
s=fx;ck("eligible read request",G.evaluate(s)["decision"]=="capability_request_eligible_for_human_review")
s=fx;ck("deterministic digest",G.evaluate(s)["report_digest"]==G.evaluate(s)["report_digest"])
s=fx;ck("no authority granted",G.evaluate(s).dig("authority","scope_granted")==false)
s=fx;s["request"]["requested_scopes"]=["github:contents:read","cloudflare:workers:read"];ck("scope escalation denied",G.evaluate(s)["decision"]=="deny")
s=fx;s["request"]["requested_scopes"]=["*"];ck("wildcard denied",G.evaluate(s)["decision"]=="deny")
s=fx;s["request"]["action"]="deploy";ck("deploy denied",G.evaluate(s)["decision"]=="deny")
s=fx;s["request"]["expires_at"]="2026-12-15T08:00:00Z";ck("long TTL held",G.evaluate(s)["decision"]=="hold")
s=fx;s["request"]["expires_at"]="bad";ck("bad time held",G.evaluate(s)["decision"]=="hold")
s=fx;s["request"]["audience"]="other.adapter";ck("audience mismatch held",G.evaluate(s)["decision"]=="hold")
s=fx;s["request"]["budget"]["max_calls"]=21;ck("budget ceiling denied",G.evaluate(s)["decision"]=="deny")
s=fx;s["policy"]["revocation_snapshot_digest"]="bad";ck("revocation pin held",G.evaluate(s)["decision"]=="hold")
s=fx;s["request"]["purpose"]="unapproved";ck("purpose held",G.evaluate(s)["decision"]=="hold")
s=fx;s["request"]["requested_scopes"]=["github:pull_requests:create_draft"];s["policy"]["allowed_scopes"]<< "github:pull_requests:create_draft";ck("write without human approval held",G.evaluate(s)["decision"]=="hold")
s=fx;s["request"]["requested_scopes"]=["github:pull_requests:create_draft"];s["policy"]["allowed_scopes"]<< "github:pull_requests:create_draft";s["request"]["approval"]={"approved"=>true,"reviewer_id"=>"human.01","decision_id"=>"approval.01","evidence_digest"=>d("c")};ck("write with approval eligible",G.evaluate(s)["decision"]=="capability_request_eligible_for_human_review")
s=fx;s["request"]["approval"]={"approved"=>false};ck("rejected approval denied",G.evaluate(s)["decision"]=="deny")
s=fx;s["request"]["requested_scopes"]=["github:contents:read","github:contents:read"];ck("duplicate scope denied",G.evaluate(s)["decision"]=="deny")
ck("malformed input denied",G.evaluate({"broken"=>true})["decision"]=="deny")
puts "17 tests, 17 assertions"

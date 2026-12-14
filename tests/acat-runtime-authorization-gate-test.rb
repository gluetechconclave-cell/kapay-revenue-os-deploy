# frozen_string_literal: true
require "json"
require_relative "../scripts/acat-runtime-authorization-gate"
G = ACAT::RuntimeAuthorizationGate
def check(name, value)
  raise "FAIL #{name}" unless value
  puts "PASS #{name}"
end
def fixture
  x = {
    "evaluation_time"=>"2026-12-14T10:00:00Z",
    "kill_switch_active"=>false,
    "request"=>{
      "request_id"=>"req-001","correlation_id"=>"corr-001","nonce"=>"nonce-001",
      "actor_id"=>"human:reviewer","service_id"=>"acat:github-observer",
      "issuer"=>"acat-control-plane","audience"=>"github-readonly-adapter",
      "capability_id"=>"github.pull_request.read","resource"=>"repo:gluetechconclave-cell/kapay-revenue-os-deploy:pulls",
      "action_class"=>"observe","data_classification"=>"internal","policy_epoch"=>7,
      "estimated_cost"=>0,"human_approved"=>true
    },
    "grant"=>{
      "grant_id"=>"grant-001","status"=>"active","actor_id"=>"human:reviewer",
      "service_id"=>"acat:github-observer","issuer"=>"acat-control-plane",
      "audience"=>"github-readonly-adapter","capability_id"=>"github.pull_request.read",
      "resource_scope"=>"repo:gluetechconclave-cell/kapay-revenue-os-deploy:pulls",
      "actions"=>["observe"],"max_data_classification"=>"internal","policy_epoch"=>7,
      "approved"=>true,"expires_at"=>"2026-12-14T11:00:00Z","budget_ceiling"=>0
    },
    "revocation_snapshot"=>{
      "complete"=>true,"policy_epoch"=>7,"observed_at"=>"2026-12-14T09:59:00Z",
      "max_age_seconds"=>300,"revoked_grant_ids"=>[],"revoked_actor_ids"=>[],"revoked_service_ids"=>[]
    },
    "replay_ledger"=>[]
  }
  x["request"]["request_digest"] = G.digest(x["request"])
  x
end
s=fixture;r=G.evaluate(s)
check("valid exact-scope request reaches shadow only",r["decision"]=="allow_shadow" && r.dig("execution","execution_authorized")==false)
check("report digest deterministic",r["report_digest"]==G.evaluate(s)["report_digest"])
s=fixture;s["request"]["resource"]="repo:*";s["request"]["request_digest"]=G.digest(s["request"].reject{|k,_|k=="request_digest"})
check("wildcard resource denied",G.evaluate(s)["decision"]=="deny")
s=fixture;s["request"]["actor_id"]="human:other";s["request"]["request_digest"]=G.digest(s["request"].reject{|k,_|k=="request_digest"})
check("actor mismatch denied",G.evaluate(s)["decision"]=="deny")
s=fixture;s["request"]["audience"]="other";s["request"]["request_digest"]=G.digest(s["request"].reject{|k,_|k=="request_digest"})
check("audience mismatch denied",G.evaluate(s)["decision"]=="deny")
s=fixture;s["request"]["action_class"]="execute";s["request"]["request_digest"]=G.digest(s["request"].reject{|k,_|k=="request_digest"})
check("execute action denied",G.evaluate(s)["decision"]=="deny")
s=fixture;s["grant"]["policy_epoch"]=6
check("policy epoch mismatch denied",G.evaluate(s)["decision"]=="deny")
s=fixture;s["revocation_snapshot"]["observed_at"]="2026-12-14T09:50:00Z"
check("stale revocation snapshot denied",G.evaluate(s)["decision"]=="deny")
s=fixture;s["revocation_snapshot"]["revoked_grant_ids"]=["grant-001"]
check("revoked grant denied",G.evaluate(s)["decision"]=="deny")
s=fixture;s["kill_switch_active"]=true
check("independent kill switch denies",G.evaluate(s)["decision"]=="deny")
s=fixture;s["kill_switch_active"]=nil
check("unknown kill switch state denies",G.evaluate(s)["decision"]=="deny")
s=fixture;s["replay_ledger"]=[{"actor_id"=>"human:reviewer","service_id"=>"acat:github-observer","nonce"=>"nonce-001"}]
check("replayed nonce quarantined",G.evaluate(s)["decision"]=="quarantine")
s=fixture;s["request"]["estimated_cost"]=1;s["request"]["request_digest"]=G.digest(s["request"].reject{|k,_|k=="request_digest"})
check("budget overrun denied",G.evaluate(s)["decision"]=="deny")
s=fixture;s["request"]["data_classification"]="restricted";s["request"]["request_digest"]=G.digest(s["request"].reject{|k,_|k=="request_digest"})
check("classification escalation denied",G.evaluate(s)["decision"]=="deny")
s=fixture;s["grant"]["expires_at"]="2026-12-14T09:00:00Z"
check("expired grant denied",G.evaluate(s)["decision"]=="deny")
s=fixture;s["request"]["request_digest"]="sha256:"+"0"*64
check("request tampering detected",G.evaluate(s)["decision"]=="deny")
s=fixture;s["request"]["human_approved"]=false;s["request"]["request_digest"]=G.digest(s["request"].reject{|k,_|k=="request_digest"})
check("missing human approval denied",G.evaluate(s)["decision"]=="deny")
puts "16 tests, 16 assertions"

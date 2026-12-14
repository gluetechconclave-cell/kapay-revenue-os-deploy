# frozen_string_literal: true
require "json"
require_relative "../scripts/acat-federated-capability-governance"
E = ACAT::FederatedCapabilityGovernance
def check(name, value)
  raise "FAIL #{name}" unless value
  puts "PASS #{name}"
end
def fixture
  {"evaluation_time"=>"2026-12-14T10:00:00Z","satellites"=>[{
    "id"=>"github-observer","service_identity"=>"acat.github.observer","identity_verified"=>true,
    "capabilities"=>["read_repository_metadata"],"action_class"=>"observe","data_classification"=>"internal",
    "cost_class"=>"existing_quota","resource_scopes"=>["repo:gluetechconclave-cell/kapay-revenue-os-deploy:pulls"],
    "evidence"=>[{"id"=>"ev-1","source_id"=>"github","digest"=>"sha256:"+"a"*64,"verified"=>true,"observed_at"=>"2026-12-14T09:55:00Z"}],
    "revoked"=>false,"human_reviewed"=>true,"rollback_defined"=>true,"budget_ceiling"=>0,"expires_at"=>"2026-12-14T11:00:00Z"
  }],"transfer"=>{},"coordination"=>{"correlation_id"=>"corr-1","mode"=>"proposal_only","automatic_execution"=>false,"automatic_failover"=>false}}
end
s=fixture;r=E.evaluate(s)
check("valid read-only contract eligible for shadow",r["decision"]=="eligible_for_shadow")
check("digest deterministic",r["report_digest"]==E.evaluate(s)["report_digest"])
check("execution never authorized",r.dig("authority","execution_authorized")==false)
check("all seven governance planes present",r["governance_planes"].length==7)
s=fixture;s["satellites"][0]["identity_verified"]=false
check("unverified identity holds",E.evaluate(s)["decision"]=="hold")
s=fixture;s["satellites"][0]["resource_scopes"]=["*"]
check("wildcard scope holds",E.evaluate(s)["decision"]=="hold")
s=fixture;s["satellites"][0]["cost_class"]="unknown"
check("unknown cost holds",E.evaluate(s)["decision"]=="hold")
s=fixture;s["satellites"][0]["revoked"]=true
check("revoked satellite holds",E.evaluate(s)["decision"]=="hold")
s=fixture;s["satellites"][0]["evidence"][0]["digest"]="sha256:bad"
check("invalid evidence digest holds",E.evaluate(s)["decision"]=="hold")
s=fixture;s["transfer"]["credentials"]=true
check("credential transfer quarantined",E.evaluate(s)["decision"]=="quarantine")
s=fixture;s["coordination"]["automatic_execution"]=true
check("automatic execution holds",E.evaluate(s)["decision"]=="hold")
s=fixture;s["satellites"] << s["satellites"][0].dup
check("duplicate satellite identity quarantined",E.evaluate(s)["decision"]=="quarantine")
s=fixture;s["satellites"][0]["expires_at"]="2026-12-14T09:00:00Z"
check("expired authorization holds",E.evaluate(s)["decision"]=="hold")
s=fixture;s["satellites"][0]["action_class"]="execute"
check("execution class requires separate gate",E.evaluate(s)["decision"]=="hold")
puts "12 tests, 12 assertions"

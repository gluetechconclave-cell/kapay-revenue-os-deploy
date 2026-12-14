# frozen_string_literal: true
require "json"
require_relative "../scripts/acat-runtime-attestation-gate"
G=ACAT::RuntimeAttestationGate
def check(n,v); raise "FAIL #{n}" unless v; puts "PASS #{n}"; end
def fixture
  source={"decision"=>"eligible_for_shadow","report_digest"=>"sha256:"+"a"*64,"plan_id"=>"plan-38","correlation_id"=>"corr-38"}
  e={"environment_id"=>"ephemeral-1","run_id"=>"run-1","provider"=>"isolated-runner",
    "disposable"=>true,"ephemeral_identity"=>true,"network_egress"=>"deny_all","provider_dispatch"=>"deny_all",
    "production_access"=>false,"credential_material_present"=>false,"persistent_storage"=>false,
    "resource_allowlist"=>["synthetic-fixture"],"cleanup"=>{"guaranteed"=>true,"ttl_seconds"=>300},
    "source_report_digest"=>source["report_digest"],"correlation_id"=>"corr-38","execution_enabled"=>false,
    "issued_at"=>"2026-12-14T09:00:00Z","expires_at"=>"2026-12-14T10:00:00Z",
    "signature_verified"=>true,"issuer"=>"test-issuer"}
  e["attestation_digest"]=G.digest(e)
  v={"verifier_id"=>"independent-reviewer","independent"=>true,"decision"=>"pass",
    "attestation_digest"=>e["attestation_digest"],"report_digest"=>"sha256:"+"b"*64}
  {"evaluation_time"=>"2026-12-14T09:30:00Z","source_plan"=>source,"environment_attestation"=>e,"independent_verifier"=>v}
end
s=fixture
check("valid disposable environment eligible",G.evaluate(s)["decision"]=="eligible_for_isolated_shadow_review")
check("deterministic report digest",G.evaluate(s)["report_digest"]==G.evaluate(s)["report_digest"])
s=fixture;s["environment_attestation"]["network_egress"]="allow";s["environment_attestation"]["attestation_digest"]=G.digest(s["environment_attestation"].reject{|k,_|k=="attestation_digest"})
check("network egress not denied held",G.evaluate(s)["decision"]=="hold")
s=fixture;s["environment_attestation"]["production_access"]=true;s["environment_attestation"]["attestation_digest"]=G.digest(s["environment_attestation"].reject{|k,_|k=="attestation_digest"})
check("production access quarantined",G.evaluate(s)["decision"]=="quarantine")
s=fixture;s["environment_attestation"]["credential_material_present"]=true;s["environment_attestation"]["attestation_digest"]=G.digest(s["environment_attestation"].reject{|k,_|k=="attestation_digest"})
check("credentials quarantined",G.evaluate(s)["decision"]=="quarantine")
s=fixture;s["environment_attestation"]["persistent_storage"]=true;s["environment_attestation"]["attestation_digest"]=G.digest(s["environment_attestation"].reject{|k,_|k=="attestation_digest"})
check("persistent storage held",G.evaluate(s)["decision"]=="hold")
s=fixture;s["environment_attestation"]["disposable"]=false;s["environment_attestation"]["attestation_digest"]=G.digest(s["environment_attestation"].reject{|k,_|k=="attestation_digest"})
check("non disposable environment held",G.evaluate(s)["decision"]=="hold")
s=fixture;s["environment_attestation"]["execution_enabled"]=true;s["environment_attestation"]["attestation_digest"]=G.digest(s["environment_attestation"].reject{|k,_|k=="attestation_digest"})
check("execution enabled held",G.evaluate(s)["decision"]=="hold")
s=fixture;s["environment_attestation"]["expires_at"]="2026-12-14T09:10:00Z";s["environment_attestation"]["attestation_digest"]=G.digest(s["environment_attestation"].reject{|k,_|k=="attestation_digest"})
check("expired attestation held",G.evaluate(s)["decision"]=="hold")
s=fixture;s["environment_attestation"]["source_report_digest"]="sha256:"+"c"*64;s["environment_attestation"]["attestation_digest"]=G.digest(s["environment_attestation"].reject{|k,_|k=="attestation_digest"})
check("source binding mismatch held",G.evaluate(s)["decision"]=="hold")
s=fixture;s["independent_verifier"]["independent"]=false
check("non independent reviewer held",G.evaluate(s)["decision"]=="hold")
s=fixture;s["independent_verifier"]["decision"]="quarantine"
check("reviewer quarantine propagated",G.evaluate(s)["decision"]=="quarantine")
s=fixture;s["environment_attestation"]["signature_verified"]=false;s["environment_attestation"]["attestation_digest"]=G.digest(s["environment_attestation"].reject{|k,_|k=="attestation_digest"})
check("signature attestation missing held",G.evaluate(s)["decision"]=="hold")
s=fixture;s["source_plan"]["decision"]="hold"
check("source plan hold propagated",G.evaluate(s)["decision"]=="hold")
s=fixture;s["environment_attestation"]["cleanup"]["ttl_seconds"]=90000;s["environment_attestation"]["attestation_digest"]=G.digest(s["environment_attestation"].reject{|k,_|k=="attestation_digest"})
check("cleanup ttl bounded",G.evaluate(s)["decision"]=="hold")
s=fixture;s["environment_attestation"]["correlation_id"]="other";s["environment_attestation"]["attestation_digest"]=G.digest(s["environment_attestation"].reject{|k,_|k=="attestation_digest"})
check("correlation binding mismatch held",G.evaluate(s)["decision"]=="hold")
s=fixture;s["environment_attestation"]["resource_allowlist"]=[]
s["environment_attestation"]["attestation_digest"]=G.digest(s["environment_attestation"].reject{|k,_|k=="attestation_digest"})
check("empty resource allowlist held",G.evaluate(s)["decision"]=="hold")
s=fixture;s["environment_attestation"]["attestation_digest"]="sha256:"+"0"*64
check("tampered attestation digest held",G.evaluate(s)["decision"]=="hold")
puts "17 tests, 17 assertions"

# frozen_string_literal: true
require "json"; require "openssl"; require "base64"
require_relative "../scripts/acat-signed-release-lineage"
L=ACAT::SignedReleaseLineage; C=ACAT::CryptographicAttestation
def check(name,ok); raise "FAIL #{name}" unless ok; puts "PASS #{name}"; end
def fixture
 now="2026-12-15T06:00:00Z"; keys={}
 key_entries=%w[github cloudflare].map do |provider|
  k=OpenSSL::PKey.generate_key("ED25519"); keys[provider]=k
  {"key_id"=>"key-#{provider}","provider"=>provider,"issuer"=>"#{provider}-issuer","algorithm"=>"Ed25519",
   "public_key_pem"=>k.public_to_pem,"valid_from"=>"2026-12-14T00:00:00Z","valid_until"=>"2026-12-16T00:00:00Z"}
 end
 manifest={"schema"=>"acat.signed-release-manifest","version"=>1,"release_id"=>"test-release",
  "source"=>{"repository"=>"owner/repo","branch"=>"release/test","commit_sha"=>"a"*40},
  "cloudflare"=>{"project"=>"pages-test","environment"=>"preview","deployment_id"=>"deploy-1","deployment_sha"=>"a"*40},
  "supabase"=>{"project_ref"=>"project-test",
   "migrations"=>[{"version"=>"20261215060000","name"=>"release_test","source_path"=>"supabase/migrations/test.sql",
    "git_blob_sha"=>"b"*40,"source_sha256"=>"sha256:"+"c"*64,"runtime_sha256"=>"sha256:"+"c"*64}],
   "edge_functions"=>[{"name"=>"affiliate-click","version"=>1,"source_sha256"=>"sha256:"+"d"*64}]}}
 trust={"issued_at"=>"2026-12-14T00:00:00Z","expires_at"=>"2026-12-16T00:00:00Z","keys"=>key_entries}
 rev={"observed_at"=>"2026-12-15T05:55:00Z","expires_at"=>"2026-12-15T07:00:00Z","revoked_key_ids"=>[]}
 evidence=%w[github cloudflare].map.with_index do |p,i|
  e={"evidence_id"=>"sig-#{i}","provider"=>p,"issuer"=>"#{p}-issuer","correlation_id"=>"test-release",
   "observed_at"=>"2026-12-15T05:59:00Z","expires_at"=>"2026-12-15T06:30:00Z","payload"=>manifest,
   "payload_digest"=>C.sha256(C.canonical_json(manifest)),
   "signature"=>{"algorithm"=>"Ed25519","key_id"=>"key-#{p}","value"=>""}}
  e["signature"]["value"]=Base64.strict_encode64(keys[p].sign(nil,C.signed_bytes(e))); e
 end
 att={"evaluation_time"=>now,"policy"=>{"max_evidence_age_seconds"=>3600,"max_revocation_age_seconds"=>3600,
  "minimum_independent_providers"=>2,"allowed_providers"=>%w[github cloudflare]},
  "trust_registry"=>trust,"expected_trust_registry_digest"=>C.sha256(C.canonical_json(trust)),
  "revocation_snapshot"=>rev,"evidence"=>evidence}
 live={"github"=>{"repository"=>"owner/repo","branch"=>"release/test","commit_sha"=>"a"*40,
  "required_ci"=>{"exact_head"=>true,"total"=>10,"completed"=>10,"successful"=>10,"failed"=>0,"pending"=>0}},
  "cloudflare"=>{"project"=>"pages-test","environment"=>"preview","deployment_id"=>"deploy-1",
   "deployment_sha"=>"a"*40,"deployment_status"=>"success","source_repository"=>"owner/repo","production_branch"=>"main"},
  "supabase"=>{"project_ref"=>"project-test","project_status"=>"ACTIVE_HEALTHY",
   "applied_migrations"=>[{"version"=>"20261215060000","name"=>"release_test"}],
   "edge_functions"=>[{"name"=>"affiliate-click","version"=>1,"status"=>"ACTIVE","live_sha256"=>"sha256:"+"d"*64,
    "repo_source_sha256"=>"sha256:"+"d"*64,"source_exact_match"=>true,"auth_review_status"=>"approved"}]}}
 [{"manifest"=>manifest,"attestation_input"=>att,"live_evidence"=>live},keys]
end
i,_=fixture
check("signed release eligible for human review",L.evaluate(i)["decision"]=="eligible_for_human_review")
check("deterministic report digest",L.evaluate(i)["report_digest"]==L.evaluate(i)["report_digest"])
check("all authority flags false",L.evaluate(i)["runtime_actions"].values.all?{|v|v==false})
i,_=fixture; i["live_evidence"]["cloudflare"]["deployment_sha"]="e"*40
check("deployment mismatch quarantined",L.evaluate(i)["decision"]=="quarantine")
i,keys=fixture; i["manifest"]["supabase"]["migrations"][0]["runtime_sha256"]=nil
i["attestation_input"]["evidence"].each{|e|e["payload"]=i["manifest"];e["payload_digest"]=C.sha256(C.canonical_json(e["payload"]));e["signature"]["value"]=Base64.strict_encode64(keys[e["provider"]].sign(nil,C.signed_bytes(e)))}
check("missing migration runtime digest held",L.evaluate(i)["decision"]=="hold")
i,_=fixture; i["live_evidence"]["supabase"]["edge_functions"][0]["live_sha256"]="sha256:"+"e"*64
check("function source mismatch quarantined",L.evaluate(i)["decision"]=="quarantine")
i,_=fixture; i["live_evidence"]["supabase"]["edge_functions"][0]["auth_review_status"]="pending"
check("function auth review pending held",L.evaluate(i)["decision"]=="hold")
i,_=fixture; i["attestation_input"]["evidence"][0]["signature"]["value"]=Base64.strict_encode64("x"*64)
check("tampered signature quarantined",L.evaluate(i)["decision"]=="quarantine")
i,_=fixture; i["attestation_input"]["revocation_snapshot"]["revoked_key_ids"]<< "key-github"
check("revoked signer quarantined",L.evaluate(i)["decision"]=="quarantine")
i,_=fixture; i.delete("attestation_input")
check("unsigned manifest held",L.evaluate(i)["decision"]=="hold")
puts "8/8 signed release lineage tests passed"

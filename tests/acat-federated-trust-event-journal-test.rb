# frozen_string_literal: true
require "json"
require "openssl"
require "base64"
require_relative "../scripts/acat-federated-trust-event-journal"
J=ACAT::FederatedTrustEventJournal
def check(n,v); raise "FAIL: #{n}" unless v; puts "PASS: #{n}"; end
def fixture
  now="2026-12-15T06:00:00Z"; key=OpenSSL::PKey.generate_key("ED25519")
  trust={"keys"=>[{"key_id"=>"test-key","issuer"=>"test-issuer","provider"=>"test-provider","algorithm"=>"Ed25519","public_key_pem"=>key.public_to_pem,"valid_from"=>"2026-12-14T00:00:00Z","valid_until"=>"2026-12-16T00:00:00Z"}]}
  rev={"observed_at"=>"2026-12-15T05:59:00Z","expires_at"=>"2026-12-15T07:00:00Z","revoked_key_ids"=>[]}
  input={"evaluation_time"=>now,"policy"=>{"max_revocation_age_seconds"=>3600},"trust_registry"=>trust,
    "expected_trust_registry_digest"=>J.sha256(J.canonical_json(trust)),"revocation_snapshot"=>rev,"journals"=>[]}
  build=lambda do |seq,prev,id|
    e={"journal_id"=>"satellite-research","event_id"=>id,"sequence"=>seq,"event_type"=>"snapshot_attested","issuer"=>"test-issuer",
      "provider"=>"test-provider","key_id"=>"test-key","occurred_at"=>now,"correlation_id"=>"corr-#{id}",
      "previous_event_digest"=>prev,"payload"=>{"snapshot_digest"=>"sha256:"+"a"*64},
      "signature"=>{"algorithm"=>"Ed25519","key_id"=>"test-key","value"=>""}}
    e["signature"]["value"]=Base64.strict_encode64(key.sign(nil,J.signed_bytes(e)))
    e["event_digest"]=J.digest_event(e); e
  end
  a=build.call(1,"GENESIS","event-1"); b=build.call(2,a["event_digest"],"event-2")
  input["journals"]=[{"journal_id"=>"satellite-research","events"=>[a,b]}]
  [input,build]
end
input,build=fixture
g=J.evaluate(input)
check("valid signed chain accepted",g["decision"]=="journal_coherent_for_review")
check("both signatures verified",g["cryptographically_verified_event_count"]==2)
check("deterministic digest",g["report_digest"]==J.evaluate(input)["report_digest"])
check("no autonomous side effects",g["authority"]["automatic_execution"]==false && g["authority"]["database_writes"]==false)
x=Marshal.load(Marshal.dump(input)); x["journals"][0]["events"][0]["payload"]["snapshot_digest"]="tampered"
check("payload tampering quarantined",J.evaluate(x)["decision"]=="quarantine")
x=Marshal.load(Marshal.dump(input)); x["journals"][0]["events"].reverse!
check("out of order quarantined",J.evaluate(x)["quarantine_reasons"].any?{|r|r.start_with?("journal_out_of_order:")})
x=Marshal.load(Marshal.dump(input)); first=x["journals"][0]["events"][0]; x["journals"][0]["events"][1]=build.call(3,first["event_digest"],"event-3")
check("sequence gap held",J.evaluate(x)["decision"]=="hold")
x=Marshal.load(Marshal.dump(input)); x["journals"][0]["events"][1]["previous_event_digest"]="sha256:"+"f"*64
check("chain fork quarantined",J.evaluate(x)["quarantine_reasons"].any?{|r|r.start_with?("journal_previous_digest_fork:")})
x=Marshal.load(Marshal.dump(input)); x["journals"][0]["events"]<<Marshal.load(Marshal.dump(x["journals"][0]["events"][0]))
check("duplicate replay quarantined",J.evaluate(x)["decision"]=="quarantine")
x=Marshal.load(Marshal.dump(input)); x["revocation_snapshot"]["revoked_key_ids"]=["test-key"]
check("revoked issuer quarantined",J.evaluate(x)["decision"]=="quarantine")
x=Marshal.load(Marshal.dump(input)); x["expected_trust_registry_digest"]="sha256:"+"0"*64
check("unpinned registry quarantined",J.evaluate(x)["decision"]=="quarantine")
x=Marshal.load(Marshal.dump(input)); x["revocation_snapshot"]["observed_at"]="2026-12-15T04:00:00Z"
check("stale revocation held",J.evaluate(x)["decision"]=="hold")
x=Marshal.load(Marshal.dump(input)); x["journals"][0]["events"][0]["signature"]["value"]=Base64.strict_encode64("z"*64)
check("invalid signature quarantined",J.evaluate(x)["decision"]=="quarantine")
x=Marshal.load(Marshal.dump(input)); x["journals"][0]["events"]=[build.call(2,"GENESIS","event-start-2")]
check("initial sequence gap held",J.evaluate(x)["decision"]=="hold")
puts "All federated trust/event journal checks passed."

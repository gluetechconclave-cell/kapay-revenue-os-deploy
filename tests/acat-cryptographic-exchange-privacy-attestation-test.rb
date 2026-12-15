# frozen_string_literal: true
require "json";require "base64";require "openssl";require_relative "../scripts/acat-cryptographic-exchange-privacy-attestation"
E=ACAT::CryptographicExchangePrivacyAttestation
def ck(n,v);raise "FAIL #{n}" unless v;puts "PASS #{n}";end
def fixture
 k=OpenSSL::PKey.generate_key("ED25519")
 e={"protocol"=>"acat.federated_cognitive_interoperability","protocol_version"=>1,"exchange_id"=>"exchange-001","correlation_id"=>"corr-001","idempotency_key"=>"idem-001","task_id"=>"task-001","task_revision"=>2,"requester_id"=>"cognitive-core","provider_id"=>"research-satellite","capability"=>"research.summarize","scopes"=>["public.read"],"data_classification"=>"internal","created_at"=>"2026-12-15T04:00:00Z","expires_at"=>"2026-12-15T04:30:00Z","evidence_refs"=>[{"evidence_id"=>"ev-001","digest"=>"sha256:#{"a"*64}","source"=>"public-source","classification"=>"public"}],"data_minimization"=>{"included_fields"=>%w[exchange_id correlation_id task_id provider_id],"omitted_sensitive_fields_count"=>3}}
 key={"key_id"=>"key-1","issuer"=>"research-issuer","provider"=>"research-satellite","algorithm"=>"Ed25519","public_key_pem"=>k.public_to_pem,"valid_from"=>"2026-12-01T00:00:00Z","valid_until"=>"2027-01-01T00:00:00Z","revoked"=>false}
 tr={"issued_at"=>"2026-12-01T00:00:00Z","expires_at"=>"2027-01-01T00:00:00Z","keys"=>[key]}
 rv={"observed_at"=>"2026-12-15T03:59:00Z","expires_at"=>"2026-12-15T05:00:00Z","revoked_key_ids"=>[]}
 rp={"sequence"=>8,"seen_idempotency_keys"=>["idem-old"]}
 p={"allowed_classifications"=>%w[public internal],"required_minimal_fields"=>%w[exchange_id correlation_id task_id provider_id],"max_envelope_age_seconds"=>3600,"max_envelope_ttl_seconds"=>3600,"max_revocation_age_seconds"=>3600,"max_envelope_bytes"=>32768}
 s={"algorithm"=>"Ed25519","key_id"=>"key-1","issuer"=>"research-issuer","value"=>Base64.strict_encode64(k.sign(nil,E.json(e)))}
 [{"evaluation_time"=>"2026-12-15T04:10:00Z","envelope"=>e,"signature"=>s,"trust_registry"=>tr,"expected_trust_registry_digest"=>E.sha(tr),"revocation_snapshot"=>rv,"expected_revocation_snapshot_digest"=>E.sha(rv),"replay_guard"=>rp,"expected_replay_guard_digest"=>E.sha(rp),"minimum_replay_sequence"=>8,"policy"=>p},k]
end
x,k=fixture;r=E.evaluate(x)
ck("valid signed envelope",r["decision"]=="cryptographic_exchange_attested_for_privacy_review")
ck("key identified",r["verified_key_id"]=="key-1")
ck("authority disabled",r["authority"].values_at("envelope_acceptance","provider_invocation","task_execution","event_dispatch","memory_write","production_mutation").all?{|v|v==false})
ck("deterministic report",r["report_digest"]==E.evaluate(x)["report_digest"])
y=Marshal.load(Marshal.dump(x));y["envelope"]["task_id"]="tampered";ck("tamper rejected",E.evaluate(y)["quarantine_reasons"].include?("envelope_signature_invalid"))
y=Marshal.load(Marshal.dump(x));y["signature"]["issuer"]="other";ck("issuer spoof rejected",E.evaluate(y)["quarantine_reasons"].include?("signer_issuer_binding_mismatch"))
y=Marshal.load(Marshal.dump(x));y["signature"]["value"]=Base64.strict_encode64("x"*64);ck("bad signature rejected",E.evaluate(y)["quarantine_reasons"].include?("envelope_signature_invalid"))
y=Marshal.load(Marshal.dump(x));y["envelope"]["idempotency_key"]="idem-old";y["signature"]["value"]=Base64.strict_encode64(k.sign(nil,E.json(y["envelope"])));ck("replay detected",E.evaluate(y)["quarantine_reasons"].include?("replayed_idempotency_key"))
y=Marshal.load(Marshal.dump(x));y["minimum_replay_sequence"]=9;ck("sequence rollback detected",E.evaluate(y)["quarantine_reasons"].include?("replay_guard_sequence_rollback"))
y=Marshal.load(Marshal.dump(x));y["expected_trust_registry_digest"]="sha256:#{"0"*64}";ck("trust pin enforced",E.evaluate(y)["quarantine_reasons"].include?("trust_registry_pin_mismatch"))
y=Marshal.load(Marshal.dump(x));y["revocation_snapshot"]["revoked_key_ids"]=["key-1"];y["expected_revocation_snapshot_digest"]=E.sha(y["revocation_snapshot"]);ck("revoked key rejected",E.evaluate(y)["quarantine_reasons"].include?("signing_key_revoked_in_snapshot"))
y=Marshal.load(Marshal.dump(x));y["envelope"]["password"]="redacted";y["signature"]["value"]=Base64.strict_encode64(k.sign(nil,E.json(y["envelope"])));ck("sensitive field rejected",E.evaluate(y)["quarantine_reasons"].include?("sensitive_or_raw_data_detected"))
y=Marshal.load(Marshal.dump(x));y["envelope"]["evidence_refs"][0]["payload"]={"text"=>"raw"};y["signature"]["value"]=Base64.strict_encode64(k.sign(nil,E.json(y["envelope"])));ck("raw payload rejected",E.evaluate(y)["quarantine_reasons"].include?("raw_evidence_payload_detected"))
y=Marshal.load(Marshal.dump(x));y["envelope"]["data_classification"]="restricted";y["signature"]["value"]=Base64.strict_encode64(k.sign(nil,E.json(y["envelope"])));ck("classification policy enforced",E.evaluate(y)["quarantine_reasons"].include?("classification_not_allowed"))
y=Marshal.load(Marshal.dump(x));y["envelope"]["expires_at"]="2026-12-15T06:00:00Z";y["signature"]["value"]=Base64.strict_encode64(k.sign(nil,E.json(y["envelope"])));ck("TTL bounded",E.evaluate(y)["quarantine_reasons"].include?("envelope_ttl_exceeds_policy"))
y=Marshal.load(Marshal.dump(x));y["replay_guard"]["sequence"]=7;y["expected_replay_guard_digest"]=E.sha(y["replay_guard"]);ck("stale replay guard rejected",E.evaluate(y)["quarantine_reasons"].include?("replay_guard_sequence_rollback"))
puts "All ACAT 3A.51 cryptographic exchange and privacy tests passed."

# frozen_string_literal: true
require "json"; require "digest"; require "base64"; require "openssl"; require "time"
module ACAT
 module CryptographicExchangePrivacyAttestation
  VERSION=1
  CLASSIFICATIONS=%w[public internal confidential restricted].freeze
  ALLOWED=%w[protocol protocol_version exchange_id correlation_id idempotency_key task_id task_revision requester_id provider_id capability scopes data_classification created_at expires_at evidence_refs data_minimization request_digest response_digest policy_digest].freeze
  FORBIDDEN=%w[password secret token access_token refresh_token api_key private_key service_role_key credential credentials authorization cookie raw_payload customer_email customer_phone government_id].freeze
  module_function
  def canonical(v);case v;when Hash then v.keys.sort.each_with_object({}){|k,o|o[k]=canonical(v[k])};when Array then v.map{|x|canonical(x)};else v end;end
  def json(v);JSON.generate(canonical(v));end
  def sha(v);"sha256:#{Digest::SHA256.hexdigest(v.is_a?(String) ? v : json(v))}";end
  def valid_digest?(v);v.is_a?(String)&&v.match?(/\Asha256:[0-9a-f]{64}\z/);end
  def time(v);Time.iso8601(v.to_s);rescue ArgumentError,TypeError;nil;end
  def forbidden?(v);case v;when Hash then v.any?{|k,x|FORBIDDEN.include?(k.to_s.downcase)||forbidden?(x)};when Array then v.any?{|x|forbidden?(x)};else false end;end
  def verify(envelope,sig,key)
   return false unless sig.is_a?(Hash)&&sig["algorithm"]=="Ed25519"&&sig["key_id"]==key["key_id"]&&sig["issuer"]==key["issuer"]
   OpenSSL::PKey.read(key["public_key_pem"].to_s).verify(nil,Base64.strict_decode64(sig["value"].to_s),json(envelope))
  rescue OpenSSL::PKey::PKeyError,OpenSSL::OpenSSLError,ArgumentError;false;end
  def report(decision,reasons,bad,digest,key_id,seq)
   r={"schema"=>"acat.cryptographic-exchange-privacy-attestation-report","version"=>1,"decision"=>decision,"envelope_digest"=>digest,"verified_key_id"=>key_id,"replay_guard_sequence"=>seq,"reasons"=>reasons.uniq.sort,"quarantine_reasons"=>bad.uniq.sort,
   "authority"=>{"envelope_acceptance"=>false,"provider_invocation"=>false,"task_execution"=>false,"event_dispatch"=>false,"memory_write"=>false,"trust_change"=>false,"permission_change"=>false,"production_mutation"=>false,"human_approval_required"=>true},
   "limitations"=>["offline_verification_only_no_transport_or_provider_enforcement","trust_and_revocation_registry_authenticity_depends_on_out_of_band_pins","replay_guard_is_a_read_only_snapshot_not_atomic_nonce_consumption","valid_signature_proves_key_possession_and_integrity_not_claim_truth","privacy_checks_do_not_replace_data_controller_or_legal_review"]}
   r["report_digest"]=sha(json(r));r
  end
  def evaluate(i)
   return report("quarantine",["input_not_object"],[],nil,nil,nil) unless i.is_a?(Hash)
   h=[];b=[];now=time(i["evaluation_time"]);h<<"evaluation_time_invalid" unless now
   e=i["envelope"].is_a?(Hash) ? i["envelope"] : {};s=i["signature"].is_a?(Hash) ? i["signature"] : {};tr=i["trust_registry"].is_a?(Hash) ? i["trust_registry"] : {};rv=i["revocation_snapshot"].is_a?(Hash) ? i["revocation_snapshot"] : {};rp=i["replay_guard"].is_a?(Hash) ? i["replay_guard"] : {};p=i["policy"].is_a?(Hash) ? i["policy"] : {}
   b<<"envelope_missing" if e.empty?;b<<"envelope_contains_unapproved_fields" unless (e.keys-ALLOWED).empty?;b<<"sensitive_or_raw_data_detected" if forbidden?(e)
   %w[protocol protocol_version exchange_id correlation_id idempotency_key task_id task_revision requester_id provider_id capability scopes data_classification created_at expires_at data_minimization].each{|f|b<<"envelope_#{f}_missing" unless e.key?(f)}
   b<<"protocol_version_unsupported" unless e["protocol"]=="acat.federated_cognitive_interoperability"&&e["protocol_version"]==1
   %w[exchange_id correlation_id idempotency_key task_id requester_id provider_id capability].each{|f|b<<"envelope_#{f}_invalid" unless e[f].is_a?(String)&&!e[f].strip.empty?}
   b<<"task_revision_invalid" unless e["task_revision"].is_a?(Integer)&&e["task_revision"]>=0
   scopes=e["scopes"];b<<"scopes_invalid" unless scopes.is_a?(Array)&&scopes.all?{|x|x.is_a?(String)&&!x.empty?}&&scopes.uniq==scopes
   cls=e["data_classification"];b<<"classification_invalid" unless CLASSIFICATIONS.include?(cls)
   allowed=p["allowed_classifications"].is_a?(Array) ? p["allowed_classifications"] : %w[public internal];b<<"classification_not_allowed" unless allowed.include?(cls)
   created=time(e["created_at"]);expires=time(e["expires_at"]);h<<"envelope_time_invalid" unless created&&expires
   if now&&created;b<<"envelope_future_dated" if created>now;h<<"envelope_stale" if now-created>(p["max_envelope_age_seconds"].is_a?(Integer) ? p["max_envelope_age_seconds"] : 3600);end
   b<<"envelope_expired" if now&&expires&&expires<=now;b<<"envelope_expiry_not_after_creation" if created&&expires&&expires<=created
   ttl=p["max_envelope_ttl_seconds"].is_a?(Integer) ? p["max_envelope_ttl_seconds"] : 3600;b<<"envelope_ttl_exceeds_policy" if created&&expires&&expires-created>ttl
   m=e["data_minimization"].is_a?(Hash) ? e["data_minimization"] : {};inc=m["included_fields"];b<<"data_minimization_manifest_invalid" unless inc.is_a?(Array)&&inc.all?{|x|x.is_a?(String)}&&inc.uniq==inc
   b<<"omitted_sensitive_fields_count_invalid" unless m["omitted_sensitive_fields_count"].is_a?(Integer)&&m["omitted_sensitive_fields_count"]>=0
   req=p["required_minimal_fields"].is_a?(Array) ? p["required_minimal_fields"] : %w[exchange_id correlation_id task_id provider_id];b<<"required_minimal_fields_missing" unless req.all?{|x|inc.is_a?(Array)&&inc.include?(x)}
   max=p["max_envelope_bytes"].is_a?(Integer) ? p["max_envelope_bytes"] : 32768;b<<"envelope_size_exceeds_policy" if json(e).bytesize>max
   b<<"raw_evidence_payload_detected" if e["evidence_refs"].is_a?(Array)&&e["evidence_refs"].any?{|x|!x.is_a?(Hash)||(x.keys&%w[payload raw_content body content]).any?}
   b<<"trust_registry_pin_mismatch" unless valid_digest?(i["expected_trust_registry_digest"])&&i["expected_trust_registry_digest"]==sha(tr)
   ti=time(tr["issued_at"]);tx=time(tr["expires_at"]);h<<"trust_registry_time_invalid" unless ti&&tx;b<<"trust_registry_not_current" if now&&ti&&ti>now;b<<"trust_registry_expired" if now&&tx&&tx<=now
   keys=tr["keys"].is_a?(Array) ? tr["keys"] : [];km={};keys.each{|k|next unless k.is_a?(Hash);id=k["key_id"].to_s;b<<"trust_registry_duplicate_or_missing_key_id" if id.empty?||km.key?(id);km[id]=k unless id.empty?||km.key?(id)}
   kid=s["key_id"].to_s;k=km[kid];b<<"signing_key_unknown" unless k;b<<"signing_key_revoked" if k&&k["revoked"]==true
   b<<"revocation_snapshot_pin_mismatch" unless valid_digest?(i["expected_revocation_snapshot_digest"])&&i["expected_revocation_snapshot_digest"]==sha(rv)
   ro=time(rv["observed_at"]);rx=time(rv["expires_at"]);h<<"revocation_snapshot_time_invalid" unless ro&&rx
   age=p["max_revocation_age_seconds"].is_a?(Integer) ? p["max_revocation_age_seconds"] : 3600;b<<"revocation_snapshot_stale_or_future" if now&&ro&&(ro>now||now-ro>age);b<<"revocation_snapshot_expired" if now&&rx&&rx<=now
   b<<"signing_key_revoked_in_snapshot" if rv["revoked_key_ids"].is_a?(Array)&&rv["revoked_key_ids"].include?(kid)
   if k
    kf=time(k["valid_from"]);ku=time(k["valid_until"]);h<<"signing_key_validity_invalid" unless kf&&ku;b<<"signing_key_not_valid_at_evaluation" if now&&kf&&ku&&!(kf<=now&&ku>now)
    b<<"signer_issuer_binding_mismatch" unless s["issuer"]==k["issuer"]&&e["provider_id"]==k["provider"];b<<"signing_key_algorithm_unsupported" unless k["algorithm"]=="Ed25519"&&s["algorithm"]=="Ed25519"
   end
   ed=sha(json(e));ok=k&&verify(e,s,k);b<<"envelope_signature_invalid" if k&&!ok
   b<<"replay_guard_pin_mismatch" unless valid_digest?(i["expected_replay_guard_digest"])&&i["expected_replay_guard_digest"]==sha(rp)
   seq=rp["sequence"];floor=i["minimum_replay_sequence"];b<<"replay_guard_sequence_rollback" if seq.is_a?(Integer)&&floor.is_a?(Integer)&&seq<floor;h<<"replay_guard_sequence_floor_missing" unless seq.is_a?(Integer)&&floor.is_a?(Integer)
   seen=rp["seen_idempotency_keys"].is_a?(Array) ? rp["seen_idempotency_keys"] : [];b<<"replayed_idempotency_key" if seen.include?(e["idempotency_key"]);b<<"replay_guard_duplicate_keys" if seen.uniq!=seen
   decision=b.any? ? "quarantine" : h.any?||!ok ? "hold" : "cryptographic_exchange_attested_for_privacy_review"
   report(decision,h,b,ed,ok ? kid : nil,seq)
  end
 end
end
if $PROGRAM_NAME==__FILE__;puts JSON.pretty_generate(ACAT::CryptographicExchangePrivacyAttestation.evaluate(JSON.parse(File.read(ARGV.fetch(0)))));end

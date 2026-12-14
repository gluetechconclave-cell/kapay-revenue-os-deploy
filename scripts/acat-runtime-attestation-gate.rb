#!/usr/bin/env ruby
# frozen_string_literal: true
require "json"
require "digest"
require "time"

module ACAT
  module RuntimeAttestationGate
    module_function

    def canonical(v)
      case v
      when Hash then v.keys.sort.each_with_object({}){|k,h|h[k]=canonical(v[k])}
      when Array then v.map{|x|canonical(x)}
      else v
      end
    end
    def digest(v)
      "sha256:#{Digest::SHA256.hexdigest(JSON.generate(canonical(v)))}"
    end
    def valid_digest?(v)
      v.to_s.match?(/\Asha256:[0-9a-f]{64}\z/)
    end
    def time(v)
      Time.iso8601(v.to_s)
    rescue ArgumentError, TypeError
      nil
    end

    def evaluate(input, now: nil)
      reasons=[]
      quarantine=[]
      source=input["source_plan"]||{}
      env=input["environment_attestation"]||{}
      verifier=input["independent_verifier"]||{}
      now ||= input["evaluation_time"]
      at=time(now)
      reasons << "evaluation_time_invalid" unless at
      reasons << "source_plan_not_shadow_eligible" unless source["decision"]=="eligible_for_shadow"
      reasons << "source_plan_digest_invalid" unless valid_digest?(source["report_digest"])
      reasons << "source_plan_id_missing" if source["plan_id"].to_s.empty?
      reasons << "correlation_id_missing" if source["correlation_id"].to_s.empty?

      reasons << "environment_id_missing" if env["environment_id"].to_s.empty?
      reasons << "run_id_missing" if env["run_id"].to_s.empty?
      reasons << "provider_missing" if env["provider"].to_s.empty?
      reasons << "environment_not_disposable" unless env["disposable"]==true
      reasons << "ephemeral_identity_not_attested" unless env["ephemeral_identity"]==true
      reasons << "network_egress_not_denied" unless env["network_egress"]=="deny_all"
      reasons << "provider_dispatch_not_denied" unless env["provider_dispatch"]=="deny_all"
      reasons << "production_access_not_denied" unless env["production_access"]==false
      quarantine << "production_resource_access_detected" if env["production_access"]==true
      quarantine << "credential_material_present" if env["credential_material_present"]==true
      reasons << "credential_material_absence_unverified" unless env["credential_material_present"]==false
      reasons << "persistent_storage_not_disabled" unless env["persistent_storage"]==false
      reasons << "resource_allowlist_missing" unless env["resource_allowlist"].is_a?(Array) && !env["resource_allowlist"].empty?
      reasons << "cleanup_attestation_missing" unless env["cleanup"]["guaranteed"]==true && env["cleanup"]["ttl_seconds"].is_a?(Integer) && env["cleanup"]["ttl_seconds"].between?(1,86400)
      reasons << "source_plan_binding_mismatch" unless env["source_report_digest"]==source["report_digest"]
      reasons << "correlation_binding_mismatch" unless env["correlation_id"]==source["correlation_id"]
      reasons << "execution_must_remain_disabled" unless env["execution_enabled"]==false

      issued=time(env["issued_at"])
      expires=time(env["expires_at"])
      reasons << "attestation_timestamps_invalid" unless issued && expires && at
      if issued && expires && at
        reasons << "attestation_not_yet_valid" if issued > at
        reasons << "attestation_expired" if expires <= at
        reasons << "attestation_ttl_exceeded" if expires <= issued || expires-issued > 86400
      end
      reasons << "attestation_digest_invalid" unless valid_digest?(env["attestation_digest"])
      if env["attestation_digest"]
        reasons << "attestation_digest_mismatch" if env["attestation_digest"] != digest(env.reject{|k,_|k=="attestation_digest"})
      end
      reasons << "signature_verification_not_attested" unless env["signature_verified"]==true
      reasons << "attestation_issuer_missing" if env["issuer"].to_s.empty?
      reasons << "independent_verifier_missing" if verifier["verifier_id"].to_s.empty?
      reasons << "independent_verifier_not_independent" unless verifier["independent"]==true
      reasons << "independent_verifier_not_passed" unless verifier["decision"]=="pass"
      reasons << "verifier_source_digest_mismatch" unless verifier["attestation_digest"]==env["attestation_digest"]
      reasons << "verifier_report_digest_invalid" unless valid_digest?(verifier["report_digest"])
      quarantine << "verifier_quarantine" if verifier["decision"]=="quarantine"

      decision= if quarantine.any? then "quarantine"
      elsif reasons.any? then "hold"
      else "eligible_for_isolated_shadow_review"
      end
      report={
        "schema"=>"acat.runtime-attestation-report","version"=>1,"decision"=>decision,
        "source_plan_id"=>source["plan_id"],"correlation_id"=>source["correlation_id"],
        "environment_id"=>env["environment_id"],"provider"=>env["provider"],
        "reasons"=>reasons.uniq.sort,"quarantine_reasons"=>quarantine.uniq.sort,
        "runtime_actions"=>{"environment_created"=>false,"code_executed"=>false,"network_used"=>false,
          "provider_called"=>false,"credentials_used"=>false,"persistent_state_written"=>false,
          "production_accessed"=>false,"cleanup_executed"=>false,"execution_authorized"=>false},
        "limitations"=>["offline_attestation_evaluation_only","signature_cryptography_not_performed_here",
          "issuer_and_verifier_trust_are_external","no_runtime_is_created_or_probed",
          "cleanup_and_isolation_are_attested_not_independently_observed"]
      }
      report["report_digest"]=digest(report)
      report
    end
  end
end

if $PROGRAM_NAME==__FILE__
  f=JSON.parse(File.read(ARGV[0]||"tests/fixtures/acat-runtime-attestation-valid.json"))
  puts JSON.pretty_generate(ACAT::RuntimeAttestationGate.evaluate(f))
end

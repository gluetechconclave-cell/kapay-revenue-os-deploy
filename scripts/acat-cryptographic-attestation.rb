#!/usr/bin/env ruby
# frozen_string_literal: true
require "json"
require "digest"
require "time"
require "base64"
require "openssl"

module ACAT
  module CryptographicAttestation
    module_function

    def canonical(value)
      case value
      when Hash
        value.keys.sort.each_with_object({}) { |key, out| out[key] = canonical(value[key]) }
      when Array
        value.map { |item| canonical(item) }
      else
        value
      end
    end

    def canonical_json(value)
      JSON.generate(canonical(value))
    end

    def sha256(value)
      "sha256:#{Digest::SHA256.hexdigest(value)}"
    end

    def parse_time(value)
      Time.iso8601(value.to_s)
    rescue ArgumentError, TypeError
      nil
    end

    def signed_bytes(envelope)
      unsigned = envelope.reject { |key, _| key == "signature" }
      canonical_json(unsigned)
    end

    def evaluate(input)
      now = parse_time(input["evaluation_time"])
      policy = input["policy"].is_a?(Hash) ? input["policy"] : {}
      trust = input["trust_registry"].is_a?(Hash) ? input["trust_registry"] : {}
      revocations = input["revocation_snapshot"].is_a?(Hash) ? input["revocation_snapshot"] : {}
      evidence = input["evidence"].is_a?(Array) ? input["evidence"] : []
      reasons = []
      quarantine = []
      verified = []
      providers = {}

      reasons << "evaluation_time_invalid" unless now
      expected_registry_digest = input["expected_trust_registry_digest"].to_s
      actual_registry_digest = sha256(canonical_json(trust))
      if expected_registry_digest.empty? || expected_registry_digest != actual_registry_digest
        quarantine << "trust_registry_digest_mismatch"
      end

      registry_issued = parse_time(trust["issued_at"])
      registry_expires = parse_time(trust["expires_at"])
      reasons << "trust_registry_issued_at_invalid" unless registry_issued
      reasons << "trust_registry_expiry_invalid" unless registry_expires
      if now && registry_issued && registry_issued > now
        reasons << "trust_registry_future_dated"
      end
      reasons << "trust_registry_expired" if now && registry_expires && registry_expires <= now

      revocation_observed = parse_time(revocations["observed_at"])
      revocation_expires = parse_time(revocations["expires_at"])
      reasons << "revocation_snapshot_missing_or_invalid" unless revocation_observed && revocation_expires
      if now && revocation_observed
        reasons << "revocation_snapshot_future_dated" if revocation_observed > now
      end
      reasons << "revocation_snapshot_stale" if now && revocation_observed && now - revocation_observed > (policy["max_revocation_age_seconds"] || 3600)
      reasons << "revocation_snapshot_expired" if now && revocation_expires && revocation_expires <= now

      revoked = revocations["revoked_key_ids"].is_a?(Array) ? revocations["revoked_key_ids"] : []
      key_entries = trust["keys"].is_a?(Array) ? trust["keys"] : []
      keys = key_entries.each_with_object({}) do |entry, out|
        next unless entry.is_a?(Hash)
        id = entry["key_id"].to_s
        if id.empty? || out.key?(id)
          quarantine << "trust_registry_duplicate_or_missing_key_id"
        else
          out[id] = entry
        end
      end

      seen = {}
      evidence.each_with_index do |item, index|
        e = item.is_a?(Hash) ? item : {}
        label = "evidence_#{index}"
        id = e["evidence_id"].to_s
        quarantine << "duplicate_evidence_id:#{id}" if !id.empty? && seen[id]
        seen[id] = true unless id.empty?
        reasons << "#{label}_id_missing" if id.empty?

        sig = e["signature"].is_a?(Hash) ? e["signature"] : {}
        key_id = sig["key_id"].to_s
        key = keys[key_id]
        if key_id.empty? || !key
          reasons << "#{label}_unknown_signing_key"
          next
        end
        if revoked.include?(key_id) || key["revoked"] == true
          quarantine << "#{label}_signing_key_revoked"
          next
        end
        if sig["algorithm"] != "Ed25519" || key["algorithm"] != "Ed25519"
          reasons << "#{label}_unsupported_signature_algorithm"
          next
        end
        if e["issuer"] != key["issuer"] || e["provider"] != key["provider"]
          quarantine << "#{label}_issuer_provider_binding_mismatch"
          next
        end

        key_from = parse_time(key["valid_from"])
        key_until = parse_time(key["valid_until"])
        observed = parse_time(e["observed_at"])
        expires = parse_time(e["expires_at"])
        reasons << "#{label}_key_validity_invalid" unless key_from && key_until
        reasons << "#{label}_key_not_yet_valid" if now && key_from && key_from > now
        reasons << "#{label}_key_expired" if now && key_until && key_until <= now
        reasons << "#{label}_evidence_time_invalid" unless observed && expires
        reasons << "#{label}_evidence_future_dated" if now && observed && observed > now
        reasons << "#{label}_evidence_expired" if now && expires && expires <= now
        reasons << "#{label}_evidence_stale" if now && observed && now - observed > (policy["max_evidence_age_seconds"] || 86_400)
        reasons << "#{label}_correlation_missing" if e["correlation_id"].to_s.empty?
        reasons << "#{label}_payload_missing" unless e["payload"].is_a?(Hash)
        reasons << "#{label}_payload_digest_mismatch" unless e["payload"].is_a?(Hash) && e["payload_digest"] == sha256(canonical_json(e["payload"]))

        begin
          public_key = OpenSSL::PKey.read(key["public_key_pem"].to_s)
          signature = Base64.strict_decode64(sig["value"].to_s)
          signature_ok = public_key.verify(nil, signature, signed_bytes(e))
          quarantine << "#{label}_signature_invalid" unless signature_ok
        rescue OpenSSL::PKey::PKeyError, ArgumentError, OpenSSL::OpenSSLError
          signature_ok = false
          quarantine << "#{label}_signature_verification_error"
        end

        provider = e["provider"].to_s
        allowed = policy["allowed_providers"]
        reasons << "#{label}_provider_not_allowlisted" if allowed.is_a?(Array) && !allowed.include?(provider)

        if signature_ok && key_from && key_until && now && key_from <= now && key_until > now &&
           observed && expires && observed <= now && expires > now &&
           now - observed <= (policy["max_evidence_age_seconds"] || 86_400) &&
           e["payload"].is_a?(Hash) && e["payload_digest"] == sha256(canonical_json(e["payload"])) &&
           !provider.empty? && (!allowed.is_a?(Array) || allowed.include?(provider))
          verified << e
          providers[provider] = true
        end
      end

      minimum = policy["minimum_independent_providers"].is_a?(Integer) ? policy["minimum_independent_providers"] : 2
      reasons << "verified_provider_quorum_not_met" if providers.length < minimum
      decision = if quarantine.any?
        "quarantine"
      elsif reasons.any? || verified.length != evidence.length
        "hold"
      else
        "eligible_for_cryptographic_shadow_review"
      end

      report = {
        "schema" => "acat.cryptographic-attestation-report",
        "version" => 1,
        "decision" => decision,
        "evidence_count" => evidence.length,
        "cryptographically_verified_count" => verified.length,
        "verified_providers" => providers.keys.sort,
        "trust_registry_digest" => actual_registry_digest,
        "reasons" => reasons.uniq.sort,
        "quarantine_reasons" => quarantine.uniq.sort,
        "runtime_actions" => {
          "provider_calls" => false, "database_writes" => false,
          "dispatch_performed" => false, "skill_promoted" => false,
          "authority_transferred" => false, "production_mutations" => false
        },
        "limitations" => [
          "trust_registry_authenticity_depends_on_out_of_band_pinned_digest",
          "revocation_snapshot_authenticity_is_not_verified_in_this_offline_evaluator",
          "distinct_provider_keys_do_not_prove_organizational_independence",
          "cryptographic_validity_does_not_prove_claim_truth",
          "eligible_result_grants_shadow_review_only_not_execution_authority"
        ]
      }
      report["report_digest"] = sha256(canonical_json(report))
      report
    end
  end
end

if $PROGRAM_NAME == __FILE__
  input = JSON.parse(File.read(ARGV[0] || "tests/fixtures/acat-cryptographic-attestation-valid.json"))
  puts JSON.pretty_generate(ACAT::CryptographicAttestation.evaluate(input))
end

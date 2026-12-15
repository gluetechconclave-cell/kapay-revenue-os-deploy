#!/usr/bin/env ruby
# frozen_string_literal: true
require "json"
require "digest"
require "base64"
require "time"
require "openssl"

module ACAT
  module TrustContinuity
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

    def digest(value)
      "sha256:#{Digest::SHA256.hexdigest(canonical_json(value))}"
    end

    def parse_time(value)
      Time.iso8601(value.to_s)
    rescue ArgumentError, TypeError
      nil
    end

    def verify_document(document, kind:, roots:, now:, minimum_epoch:, max_age_seconds:)
      result = { "kind" => kind, "verified" => false, "reasons" => [], "quarantine_reasons" => [] }
      unless document.is_a?(Hash) && document["payload"].is_a?(Hash) && document["signature"].is_a?(Hash)
        result["reasons"] << "#{kind}_envelope_invalid"
        return result
      end

      payload = document["payload"]
      signature = document["signature"]
      key_id = signature["key_id"].to_s
      root = roots.find { |entry| entry.is_a?(Hash) && entry["key_id"] == key_id }
      unless root
        result["reasons"] << "#{kind}_unknown_root_key"
        return result
      end
      unless signature["algorithm"] == "Ed25519" && root["algorithm"] == "Ed25519"
        result["reasons"] << "#{kind}_unsupported_algorithm"
        return result
      end

      issued_at = parse_time(payload["issued_at"])
      expires_at = parse_time(payload["expires_at"])
      root_from = parse_time(root["valid_from"])
      root_until = parse_time(root["valid_until"])
      result["reasons"] << "#{kind}_timestamps_invalid" unless issued_at && expires_at && root_from && root_until
      result["reasons"] << "#{kind}_expiry_not_after_issue" if issued_at && expires_at && expires_at <= issued_at
      result["reasons"] << "#{kind}_future_dated" if now && issued_at && issued_at > now
      result["reasons"] << "#{kind}_expired" if now && expires_at && expires_at <= now
      result["reasons"] << "#{kind}_stale" if now && issued_at && now - issued_at > max_age_seconds
      if issued_at && root_from && root_until && !(root_from <= issued_at && issued_at < root_until)
        result["reasons"] << "#{kind}_root_key_outside_validity"
      end
      epoch = payload["epoch"]
      if !epoch.is_a?(Integer) || epoch < 1
        result["reasons"] << "#{kind}_epoch_invalid"
      elsif epoch < minimum_epoch
        result["reasons"] << "#{kind}_epoch_rollback"
      end
      result["reasons"] << "#{kind}_issuer_missing" if payload["issuer"].to_s.empty?
      result["reasons"] << "#{kind}_schema_invalid" unless payload["schema"] == "acat.#{kind}" && payload["version"] == 1

      begin
        public_key = OpenSSL::PKey.read(root["public_key_pem"].to_s)
        raw_signature = Base64.strict_decode64(signature["value"].to_s)
        valid_signature = public_key.verify(nil, raw_signature, canonical_json(payload))
        result["quarantine_reasons"] << "#{kind}_signature_invalid" unless valid_signature
      rescue OpenSSL::PKey::PKeyError, OpenSSL::OpenSSLError, ArgumentError
        valid_signature = false
        result["quarantine_reasons"] << "#{kind}_signature_verification_error"
      end

      if kind == "trust-registry"
        keys = payload["keys"]
        result["reasons"] << "trust_registry_keys_invalid" unless keys.is_a?(Array) && !keys.empty?
        if keys.is_a?(Array)
          ids = keys.filter_map { |entry| entry["key_id"] if entry.is_a?(Hash) }
          result["quarantine_reasons"] << "trust_registry_duplicate_key_ids" unless ids.uniq.length == ids.length
        end
      elsif kind == "revocation-snapshot"
        revoked = payload["revoked_key_ids"]
        result["reasons"] << "revocation_key_list_invalid" unless revoked.is_a?(Array) && revoked.all? { |id| id.is_a?(String) && !id.empty? }
        result["quarantine_reasons"] << "revocation_duplicate_key_ids" if revoked.is_a?(Array) && revoked.uniq.length != revoked.length
      end

      result["verified"] = valid_signature && result["reasons"].empty? && result["quarantine_reasons"].empty?
      result["epoch"] = epoch if epoch.is_a?(Integer)
      result["issuer"] = payload["issuer"] if payload["issuer"].is_a?(String)
      result["digest"] = digest(payload)
      result
    end

    def evaluate(input)
      now = parse_time(input["evaluation_time"])
      roots = input["trusted_root_keys"].is_a?(Array) ? input["trusted_root_keys"] : []
      minimum = input["minimum_epochs"].is_a?(Hash) ? input["minimum_epochs"] : {}
      policy = input["policy"].is_a?(Hash) ? input["policy"] : {}
      max_age = policy["max_age_seconds"].is_a?(Integer) ? policy["max_age_seconds"] : 86_400
      reasons = []
      quarantine = []
      reasons << "evaluation_time_invalid" unless now
      reasons << "trusted_root_keys_missing" if roots.empty?

      registry = verify_document(input["trust_registry"], kind: "trust-registry", roots: roots, now: now,
        minimum_epoch: minimum.fetch("trust_registry", 1), max_age_seconds: max_age)
      revocations = verify_document(input["revocation_snapshot"], kind: "revocation-snapshot", roots: roots, now: now,
        minimum_epoch: minimum.fetch("revocation_snapshot", 1), max_age_seconds: max_age)

      [registry, revocations].each do |item|
        reasons.concat(item["reasons"])
        quarantine.concat(item["quarantine_reasons"])
      end

      if registry["verified"] && revocations["verified"]
        registry_keys = input.dig("trust_registry", "payload", "keys")
        revoked_ids = input.dig("revocation_snapshot", "payload", "revoked_key_ids")
        registry_ids = registry_keys.filter_map { |entry| entry["key_id"] if entry.is_a?(Hash) }
        quarantine << "revocation_references_unknown_key" unless (revoked_ids - registry_ids).empty?
      end

      decision = if quarantine.any?
        "quarantine"
      elsif reasons.any? || !registry["verified"] || !revocations["verified"]
        "hold"
      else
        "eligible_for_trust_state_shadow_review"
      end

      report = {
        "schema" => "acat.trust-continuity-report", "version" => 1, "decision" => decision,
        "trust_registry" => registry, "revocation_snapshot" => revocations,
        "reasons" => reasons.uniq.sort, "quarantine_reasons" => quarantine.uniq.sort,
        "runtime_actions" => {
          "provider_calls" => false, "network_access" => false, "key_storage" => false,
          "database_writes" => false, "dispatch_performed" => false,
          "authority_transferred" => false, "production_mutations" => false
        },
        "limitations" => [
          "trusted_root_public_keys_and_minimum_epochs_are_caller_supplied",
          "anti_rollback_state_is_not_persisted_by_this_offline_evaluator",
          "valid_signatures_prove_integrity_and_key_possession_not_factual_truth",
          "shadow_review_eligibility_does_not_authorize_execution"
        ]
      }
      report["report_digest"] = digest(report)
      report
    end
  end
end

if $PROGRAM_NAME == __FILE__
  puts JSON.pretty_generate(ACAT::TrustContinuity.evaluate(JSON.parse($stdin.read)))
end

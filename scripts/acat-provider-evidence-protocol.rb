#!/usr/bin/env ruby
# frozen_string_literal: true
require "json"
require "digest"
require "time"

module ACAT
  module ProviderEvidenceProtocol
    module_function

    def canonical(value)
      case value
      when Hash then value.keys.sort.each_with_object({}) { |k, h| h[k] = canonical(value[k]) }
      when Array then value.map { |v| canonical(v) }
      else value
      end
    end

    def digest(value)
      "sha256:#{Digest::SHA256.hexdigest(JSON.generate(canonical(value)))}"
    end

    def valid_digest?(value)
      value.to_s.match?(/\Asha256:[0-9a-f]{64}\z/)
    end

    def parse_time(value)
      Time.iso8601(value.to_s)
    rescue ArgumentError, TypeError
      nil
    end

    def evaluate(input)
      now = parse_time(input["evaluation_time"])
      policy = input["policy"].is_a?(Hash) ? input["policy"] : {}
      envelopes = input["evidence"].is_a?(Array) ? input["evidence"] : []
      reasons = []
      quarantine = []
      reasons << "evaluation_time_invalid" unless now
      max_age = policy["max_age_seconds"].is_a?(Integer) ? policy["max_age_seconds"] : 86_400
      required = policy["minimum_independent_providers"].is_a?(Integer) ? policy["minimum_independent_providers"] : 2
      allowed = policy["allowed_providers"].is_a?(Array) ? policy["allowed_providers"] : []
      expected_corr = input["correlation_id"].to_s
      reasons << "correlation_id_missing" if expected_corr.empty?
      reasons << "evidence_missing" if envelopes.empty?

      seen_ids = {}
      accepted = []
      provider_sources = {}
      claim_values = Hash.new { |h, k| h[k] = {} }

      envelopes.each_with_index do |e, i|
        e = {} unless e.is_a?(Hash)
        prefix = "evidence_#{i}"
        id = e["evidence_id"].to_s
        provider = e["provider"].to_s
        reasons << "#{prefix}_id_missing" if id.empty?
        if !id.empty? && seen_ids[id]
          quarantine << "duplicate_evidence_id:#{id}"
        end
        seen_ids[id] = true unless id.empty?
        reasons << "#{prefix}_provider_missing" if provider.empty?
        reasons << "#{prefix}_provider_not_allowlisted" if !allowed.empty? && !allowed.include?(provider)
        reasons << "#{prefix}_correlation_mismatch" unless e["correlation_id"] == expected_corr
        observed = parse_time(e["observed_at"])
        expires = parse_time(e["expires_at"])
        reasons << "#{prefix}_timestamp_invalid" unless observed
        reasons << "#{prefix}_expiry_invalid" unless expires
        if now && observed
          reasons << "#{prefix}_future_dated" if observed > now
          reasons << "#{prefix}_stale" if now - observed > max_age
        end
        reasons << "#{prefix}_expired" if now && expires && expires <= now
        reasons << "#{prefix}_digest_invalid" unless valid_digest?(e["payload_digest"])
        reasons << "#{prefix}_signature_unverified" unless e["signature_verified"] == true
        reasons << "#{prefix}_issuer_missing" if e["issuer"].to_s.empty?
        reasons << "#{prefix}_classification_missing" if e["classification"].to_s.empty?
        reasons << "#{prefix}_source_missing" if e["source"].to_s.empty?

        claims = e["claims"].is_a?(Hash) ? e["claims"] : {}
        claims.each do |key, value|
          claim_values[key][value] = true
        end
        if !id.empty? && !provider.empty? && e["correlation_id"] == expected_corr &&
           observed && expires && now && observed <= now && now - observed <= max_age &&
           expires > now && valid_digest?(e["payload_digest"]) && e["signature_verified"] == true &&
           !e["issuer"].to_s.empty? && !e["classification"].to_s.empty? && !e["source"].to_s.empty? &&
           (allowed.empty? || allowed.include?(provider))
          accepted << e
          provider_sources[provider] ||= []
          provider_sources[provider] << e["source"]
        end
      end

      claim_values.each do |key, values|
        quarantine << "cross_provider_claim_conflict:#{key}" if values.keys.length > 1
      end
      independent = provider_sources.keys.length
      reasons << "independent_provider_quorum_not_met" if independent < required

      decision = if !quarantine.empty?
        "quarantine"
      elsif !reasons.empty? || accepted.length != envelopes.length
        "hold"
      else
        "eligible_for_cross_system_shadow_review"
      end

      report = {
        "schema" => "acat.provider-evidence-report",
        "version" => 1,
        "decision" => decision,
        "correlation_id" => expected_corr.empty? ? nil : expected_corr,
        "evidence_count" => envelopes.length,
        "accepted_evidence_count" => accepted.length,
        "independent_provider_count" => independent,
        "providers" => provider_sources.keys.sort,
        "reasons" => reasons.uniq.sort,
        "quarantine_reasons" => quarantine.uniq.sort,
        "runtime_actions" => {
          "provider_calls" => false, "database_writes" => false,
          "dispatch_performed" => false, "skill_promoted" => false,
          "authority_transferred" => false, "production_mutations" => false
        },
        "limitations" => [
          "offline_structural_evaluation_only",
          "signature_verified_is_an_external_assertion_not_cryptographic_verification",
          "provider_independence_is_inferred_from_distinct_provider_ids_not_proven",
          "payload_digest_format_is_checked_but_payload_bytes_are_not_retrieved",
          "shadow_review_eligibility_grants_no_execution_or_promotion_authority"
        ]
      }
      report["report_digest"] = digest(report)
      report
    end
  end
end

if $PROGRAM_NAME == __FILE__
  input = JSON.parse(File.read(ARGV[0] || "tests/fixtures/acat-provider-evidence-valid.json"))
  puts JSON.pretty_generate(ACAT::ProviderEvidenceProtocol.evaluate(input))
end

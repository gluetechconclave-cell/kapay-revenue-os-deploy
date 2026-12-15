#!/usr/bin/env ruby
# frozen_string_literal: true
require "json"
require "digest"
require "time"

module ACAT
  module FederatedIntegrationAlignment
    module_function

    STATUSES = %w[observed unavailable stale not_observed not_connected].freeze
    REQUIRED_FALSE = %w[provider_writes automatic_merge automatic_rebase automatic_cherry_pick production_deploy supabase_migrations rls_changes secret_access paid_actions].freeze

    def canonical(value)
      case value
      when Hash then value.keys.sort.to_h { |key| [key, canonical(value[key])] }
      when Array then value.map { |item| canonical(item) }
      else value
      end
    end

    def audit(input)
      errors = []
      errors << "manifest_not_object" unless input.is_a?(Hash)
      return report(["manifest_not_object"], [], "quarantine") unless input.is_a?(Hash)

      errors << "schema_invalid" unless input["schema"] == "acat.federated_integration_alignment"
      errors << "version_invalid" unless input["version"] == 1
      begin
        Time.iso8601(input.fetch("snapshot_at"))
      rescue StandardError
        errors << "snapshot_at_invalid"
      end

      parent = input["canonical_parent"]
      candidate = input["candidate_line"]
      errors << "canonical_parent_missing" unless parent.is_a?(Hash) && parent["commit"].to_s.match?(/\A[0-9a-f]{40}\z/)
      errors << "candidate_line_missing" unless candidate.is_a?(Hash) && candidate["head"].to_s.match?(/\A[0-9a-f]{40}\z/)
      if candidate.is_a?(Hash)
        %w[ahead_by behind_by].each do |key|
          errors << "candidate_#{key}_invalid" unless candidate[key].is_a?(Integer) && candidate[key] >= 0
        end
        errors << "candidate_common_ancestor_invalid" unless candidate["common_ancestor"].to_s.match?(/\A[0-9a-f]{40}\z/)
      end

      policy = input["policy"]
      errors << "policy_missing" unless policy.is_a?(Hash)
      if policy.is_a?(Hash)
        REQUIRED_FALSE.each { |key| errors << "policy_#{key}_must_be_false" unless policy[key] == false }
        errors << "policy_read_only_must_be_true" unless policy["read_only"] == true
        errors << "policy_human_review_required_must_be_true" unless policy["human_review_required"] == true
      end

      providers = input["providers"]
      errors << "providers_invalid" unless providers.is_a?(Array) && !providers.empty?
      providers = [] unless providers.is_a?(Array)
      ids = []
      providers.each do |provider|
        unless provider.is_a?(Hash)
          errors << "provider_not_object"
          next
        end
        ids << provider["id"]
        errors << "provider_status_invalid" unless STATUSES.include?(provider["status"])
        errors << "provider_mutations_must_be_false" unless provider["mutations"] == false
        errors << "provider_evidence_missing" if provider["evidence"].to_s.empty?
      end
      errors << "duplicate_provider_ids" unless ids.uniq.length == ids.length

      findings = input["findings"]
      errors << "findings_invalid" unless findings.is_a?(Array)
      findings = [] unless findings.is_a?(Array)
      holds = findings.any? { |f| f.is_a?(Hash) && %w[hold quarantine].include?(f["decision"]) }
      holds ||= candidate.is_a?(Hash) && candidate["ahead_by"].to_i.positive? && candidate["behind_by"].to_i.positive?
      holds ||= providers.any? { |p| p.is_a?(Hash) && %w[stale unavailable not_observed not_connected].include?(p["status"]) }
      decision = !errors.empty? ? "quarantine" : (holds ? "hold" : "eligible_for_human_review")
      report(errors.uniq.sort, findings, decision, providers.length)
    end

    def report(errors, findings, decision, provider_count = 0)
      body = {
        "schema" => "acat.federated-integration-alignment-report",
        "version" => 1,
        "decision" => decision,
        "provider_count" => provider_count,
        "finding_count" => findings.length,
        "errors" => errors,
        "authority" => {
          "provider_writes" => false,
          "automatic_merge" => false,
          "production_deploy" => false,
          "database_mutations" => false,
          "human_review_required" => true
        }
      }
      body["report_digest"] = "sha256:#{Digest::SHA256.hexdigest(JSON.generate(canonical(body)))}"
      body
    end
  end
end

if $PROGRAM_NAME == __FILE__
  input = JSON.parse(File.read(ARGV.fetch(0)))
  puts JSON.pretty_generate(ACAT::FederatedIntegrationAlignment.audit(input))
end

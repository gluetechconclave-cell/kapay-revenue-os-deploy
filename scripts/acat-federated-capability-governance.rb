#!/usr/bin/env ruby
# frozen_string_literal: true
require "json"
require "digest"
require "time"

module ACAT
  module FederatedCapabilityGovernance
    module_function

    ACTION_CLASSES = %w[observe analyze prepare_change execute].freeze
    DATA_CLASSES = %w[public internal confidential restricted].freeze
    COST_CLASSES = %w[free existing_quota paid unknown].freeze
    DECISIONS = %w[eligible_for_shadow hold quarantine].freeze

    def evaluate(input, now: nil)
      reasons = []
      quarantine = []
      now ||= input["evaluation_time"]
      begin
        evaluated_at = Time.iso8601(now.to_s)
      rescue ArgumentError
        evaluated_at = nil
        reasons << "invalid_evaluation_time"
      end

      satellites = Array(input["satellites"])
      ids = satellites.map { |s| s["id"] }
      quarantine << "duplicate_satellite_id" if ids.compact.uniq.length != ids.compact.length
      reasons << "empty_satellite_set" if satellites.empty?

      satellites.each do |s|
        id = s["id"].to_s
        reasons << "missing_satellite_identity:#{id}" if s["service_identity"].to_s.empty?
        reasons << "identity_not_verified:#{id}" unless s["identity_verified"] == true
        reasons << "capability_missing:#{id}" if Array(s["capabilities"]).empty?
        reasons << "unknown_action_class:#{id}" unless ACTION_CLASSES.include?(s["action_class"])
        reasons << "unknown_data_classification:#{id}" unless DATA_CLASSES.include?(s["data_classification"])
        reasons << "unknown_cost_class:#{id}" unless COST_CLASSES.include?(s["cost_class"])
        reasons << "paid_or_unknown_cost_not_approved:#{id}" unless %w[free existing_quota].include?(s["cost_class"])
        reasons << "non_read_only_satellite_requires_separate_gate:#{id}" unless s["action_class"] == "observe" || s["action_class"] == "analyze"
        reasons << "production_scope_forbidden:#{id}" if Array(s["resource_scopes"]).any? { |scope| scope.to_s.match?(/production|prod|live_write/i) }
        reasons << "wildcard_scope_forbidden:#{id}" if Array(s["resource_scopes"]).any? { |scope| scope == "*" || scope.to_s.end_with?(":*") }
        reasons << "empty_resource_scope:#{id}" if Array(s["resource_scopes"]).empty?
        reasons << "evidence_missing:#{id}" if Array(s["evidence"]).empty?
        reasons << "revocation_state_unknown:#{id}" unless [true, false].include?(s["revoked"])
        reasons << "satellite_revoked:#{id}" if s["revoked"] == true
        reasons << "approval_missing:#{id}" unless s["human_reviewed"] == true
        reasons << "rollback_or_compensation_missing:#{id}" if s["rollback_defined"] != true
        reasons << "rate_or_budget_ceiling_missing:#{id}" unless s["budget_ceiling"].is_a?(Numeric) && s["budget_ceiling"] >= 0
        if evaluated_at && s["expires_at"]
          begin
            reasons << "authorization_expired:#{id}" if Time.iso8601(s["expires_at"]) <= evaluated_at
          rescue ArgumentError
            reasons << "invalid_expiry:#{id}"
          end
        else
          reasons << "authorization_expiry_missing:#{id}"
        end
        Array(s["evidence"]).each do |e|
          reasons << "evidence_unverified:#{id}:#{e["id"]}" unless e["verified"] == true
          reasons << "evidence_source_missing:#{id}:#{e["id"]}" if e["source_id"].to_s.empty?
          reasons << "evidence_digest_missing:#{id}:#{e["id"]}" unless e["digest"].to_s.match?(/\Asha256:[0-9a-f]{64}\z/)
          if evaluated_at && e["observed_at"]
            begin
              reasons << "evidence_from_future:#{id}:#{e["id"]}" if Time.iso8601(e["observed_at"]) > evaluated_at
            rescue ArgumentError
              reasons << "evidence_timestamp_invalid:#{id}:#{e["id"]}"
            end
          else
            reasons << "evidence_timestamp_missing:#{id}:#{e["id"]}"
          end
        end
      end

      # A skill or capability declaration never conveys identity, trust, credentials or execution rights.
      transfer = input["transfer"] || {}
      %w[identity trust credentials permissions kill_switch_authority budget_authority].each do |field|
        quarantine << "forbidden_transfer:#{field}" if transfer[field] == true
      end

      # Cross-satellite coordination is proposal-only; execution authority is never inferred from quorum.
      coordination = input["coordination"] || {}
      reasons << "coordination_without_correlation_id" if coordination["correlation_id"].to_s.empty?
      reasons << "coordination_action_not_proposal" unless coordination["mode"] == "proposal_only"
      reasons << "automatic_execution_forbidden" if coordination["automatic_execution"] == true
      reasons << "automatic_failover_forbidden" if coordination["automatic_failover"] == true

      decision = if !quarantine.empty?
        "quarantine"
      elsif !reasons.empty?
        "hold"
      else
        "eligible_for_shadow"
      end

      report = {
        "schema" => "acat.federated-capability-governance-report",
        "version" => 1,
        "decision" => decision,
        "satellites_checked" => satellites.length,
        "reasons" => reasons.sort,
        "quarantine_reasons" => quarantine.sort,
        "governance_planes" => %w[identity capability evidence authorization coordination evaluation evolution],
        "transfer_policy" => {
          "skills_and_artifacts_only" => true,
          "identity_trust_credentials_permissions_and_authority_transfer" => false,
          "human_review_required" => true
        },
        "execution_boundary" => {
          "network_access" => false, "provider_calls" => false,
          "database_writes" => false, "production_mutations" => false,
          "automatic_execution" => false, "automatic_promotion" => false
        },
        "authority" => {
          "shadow_design_review_only" => decision == "eligible_for_shadow",
          "execution_authorized" => false, "production_release_authorized" => false,
          "human_approval_required" => true
        },
        "limitations" => [
          "offline_contract_evaluation_only",
          "identity_and_evidence_authenticity_require_external_verification",
          "scope_string_matching_is_not_provider_policy_simulation",
          "eligible_for_shadow_is_not_live_runtime_authority"
        ]
      }
      report["report_digest"] = "sha256:#{Digest::SHA256.hexdigest(JSON.generate(deep_sort(report)))}"
      report
    end

    def deep_sort(value)
      case value
      when Hash then value.keys.sort.each_with_object({}) { |k, h| h[k] = deep_sort(value[k]) }
      when Array then value.map { |v| deep_sort(v) }
      else value
      end
    end
  end
end

if $PROGRAM_NAME == __FILE__
  path = ARGV[0] || "tests/fixtures/acat-federated-capability-governance-valid.json"
  puts JSON.pretty_generate(ACAT::FederatedCapabilityGovernance.evaluate(JSON.parse(File.read(path))))
end

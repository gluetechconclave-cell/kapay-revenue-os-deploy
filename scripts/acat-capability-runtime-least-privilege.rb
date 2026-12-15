#!/usr/bin/env ruby
# frozen_string_literal: true
require "json"
require "digest"
require "time"

module ACAT
  module CapabilityRuntimeLeastPrivilege
    module_function

    PLANES = %w[assistant_control project_runtime governance].freeze
    STATUSES = %w[connected tested discovered degraded].freeze
    SAFE_ACTIONS = %w[observe analyze].freeze
    DATA_CLASSES = %w[public internal confidential restricted].freeze
    COST_CLASSES = %w[free existing_quota paid unknown].freeze

    def deep_sort(value)
      case value
      when Hash then value.keys.sort.each_with_object({}) { |key, out| out[key] = deep_sort(value[key]) }
      when Array then value.map { |item| deep_sort(item) }
      else value
      end
    end

    def evaluate(input, now: nil)
      reasons = []
      quarantine = []
      evaluated_at = begin
        Time.iso8601((now || input["evaluation_time"]).to_s)
      rescue ArgumentError
        reasons << "invalid_evaluation_time"
        nil
      end
      max_age = input["max_evidence_age_seconds"]
      reasons << "invalid_evidence_age_limit" unless max_age.is_a?(Integer) && max_age.positive?
      satellites = Array(input["satellites"])
      reasons << "empty_satellite_inventory" if satellites.empty?
      ids = satellites.map { |sat| sat["id"] }
      quarantine << "duplicate_satellite_id" if ids.compact.uniq.length != ids.compact.length

      satellites.each do |sat|
        id = sat["id"].to_s
        reasons << "satellite_id_missing" if id.empty?
        reasons << "provider_missing:#{id}" if sat["provider"].to_s.empty?
        reasons << "resource_identity_missing:#{id}" if sat["resource_id"].to_s.empty?
        reasons << "unknown_plane:#{id}" unless PLANES.include?(sat["plane"])
        reasons << "unknown_status:#{id}" unless STATUSES.include?(sat["status"])
        reasons << "satellite_not_healthy:#{id}" if %w[discovered degraded].include?(sat["status"])
        reasons << "environment_missing:#{id}" if sat["environment"].to_s.empty?
        reasons << "data_classification_unknown:#{id}" unless DATA_CLASSES.include?(sat["data_classification"])
        reasons << "cost_class_unknown:#{id}" unless COST_CLASSES.include?(sat["cost_class"])
        reasons << "paid_or_unknown_cost_not_approved:#{id}" if %w[paid unknown].include?(sat["cost_class"])
        actions = Array(sat["actions"])
        reasons << "action_contract_missing:#{id}" if actions.empty?
        reasons << "non_read_only_action_requires_separate_gate:#{id}" unless (actions - SAFE_ACTIONS).empty?
        scopes = Array(sat["resource_scopes"])
        reasons << "resource_scope_missing:#{id}" if scopes.empty?
        quarantine << "wildcard_resource_scope:#{id}" if scopes.any? { |scope| scope == "*" || scope.to_s.end_with?(":*") }
        quarantine << "production_write_scope:#{id}" if scopes.any? { |scope| scope.to_s.match?(/production.*(write|admin)|prod:write|live_write/i) }

        auth = sat["auth"] || {}
        reasons << "auth_mode_missing:#{id}" if auth["mode"].to_s.empty?
        reasons << "provider_scope_not_verified:#{id}" unless auth["scope_verified"] == true
        quarantine << "credential_value_exposed:#{id}" if auth["credential_value_exposed"] == true
        reasons << "jwt_verification_disabled_without_review:#{id}" if auth["verify_jwt"] == false && auth["function_auth_review"] != "passed"
        reasons << "function_auth_review_incomplete:#{id}" if auth["function_auth_review"] == "pending"

        telemetry = sat["telemetry"] || {}
        reasons << "query_string_redaction_disabled:#{id}" if telemetry["query_redaction"] == false
        reasons << "sensitive_field_redaction_unverified:#{id}" unless telemetry["sensitive_fields_redacted"] == true

        observed = begin
          Time.iso8601(sat["observed_at"].to_s)
        rescue ArgumentError
          nil
        end
        if !observed || !evaluated_at
          reasons << "evidence_timestamp_invalid_or_missing:#{id}"
        else
          reasons << "evidence_from_future:#{id}" if observed > evaluated_at
          reasons << "evidence_stale:#{id}" if max_age.is_a?(Integer) && evaluated_at - observed > max_age
        end
        evidence = Array(sat["evidence"])
        reasons << "evidence_missing:#{id}" if evidence.empty?
        evidence.each do |item|
          reasons << "evidence_source_missing:#{id}" if item["source"].to_s.empty?
          reasons << "evidence_method_missing:#{id}" if item["method"].to_s.empty?
          reasons << "evidence_not_verified:#{id}" unless item["verified"] == true
        end
        Array(sat["findings"]).each do |finding|
          severity = finding["severity"].to_s
          reasons << "provider_finding_#{severity}:#{id}:#{finding["code"]}" if %w[critical high warning].include?(severity)
        end
      end

      coordination = input["coordination"] || {}
      reasons << "correlation_id_missing" if coordination["correlation_id"].to_s.empty?
      reasons << "coordination_must_be_proposal_only" unless coordination["mode"] == "proposal_only"
      reasons << "automatic_failover_forbidden" if coordination["automatic_failover"] == true
      reasons << "automatic_execution_forbidden" if coordination["automatic_execution"] == true

      decision = if quarantine.any?
        "quarantine"
      elsif reasons.any?
        "hold"
      else
        "eligible_for_shadow_review"
      end

      report = {
        "schema" => "acat.capability-runtime-least-privilege-report",
        "version" => 1,
        "decision" => decision,
        "satellites_checked" => satellites.length,
        "reasons" => reasons.uniq.sort,
        "quarantine_reasons" => quarantine.uniq.sort,
        "planes" => PLANES,
        "runtime_authority" => {
          "provider_calls" => false,
          "database_writes" => false,
          "secret_access" => false,
          "permission_changes" => false,
          "worker_or_function_deployments" => false,
          "production_mutations" => false,
          "automatic_failover" => false,
          "automatic_promotion" => false,
          "human_approval_required" => true
        },
        "limitations" => [
          "offline_inventory_evaluation_only",
          "provider_observations_are_point_in_time",
          "scope_declarations_do_not_prove_provider_side_enforcement",
          "health_and_authentication_require_independent_live_tests",
          "eligible_for_shadow_review_is_not_runtime_execution_authority"
        ]
      }
      report["report_digest"] = "sha256:#{Digest::SHA256.hexdigest(JSON.generate(deep_sort(report)))}"
      report
    end
  end
end

if $PROGRAM_NAME == __FILE__
  path = ARGV[0] || "tests/fixtures/acat-capability-runtime-least-privilege-valid.json"
  puts JSON.pretty_generate(ACAT::CapabilityRuntimeLeastPrivilege.evaluate(JSON.parse(File.read(path))))
end

#!/usr/bin/env ruby
# frozen_string_literal: true
require "json"
require "digest"

module ACAT
  module VerifiedSkillTransfer
    VERSION = 1
    FORBIDDEN_PERMISSIONS = %w[credential_access secret_access identity_transfer trust_promotion route_execution production_mutation financial_execution wallet_access fund_transfer deployment_write].freeze
    module_function

    def canonical(value)
      case value
      when Hash then value.keys.sort.each_with_object({}) { |key, out| out[key] = canonical(value[key]) }
      when Array then value.map { |item| canonical(item) }
      else value
      end
    end

    def digest(value)
      "sha256:#{Digest::SHA256.hexdigest(JSON.generate(canonical(value)))}"
    end

    def evaluate(input)
      reasons = []
      uncertainty = []
      skill = input.fetch("skill_package", {})
      target = input.fetch("target", {})
      baseline = input.fetch("baseline", {})
      transferred = input.fetch("transferred_evaluation", {})
      required = %w[skill_id version source_satellite artifact artifact_sha256 provenance compatibility declared_permissions tests rollback_ref]
      missing = required.reject { |key| skill.key?(key) }
      reasons << "missing_skill_fields:#{missing.join(',')}" unless missing.empty?

      artifact = skill["artifact"]
      expected = artifact.is_a?(String) ? "sha256:#{Digest::SHA256.hexdigest(artifact)}" : nil
      reasons << "artifact_digest_mismatch" if expected && skill["artifact_sha256"] != expected
      uncertainty << "artifact_integrity_unverifiable" unless expected

      provenance = skill["provenance"].is_a?(Hash) ? skill["provenance"] : {}
      reasons << "provenance_not_verified" unless provenance["verified"] == true && provenance["evidence_ids"].is_a?(Array) && !provenance["evidence_ids"].empty?

      compatibility = skill["compatibility"].is_a?(Hash) ? skill["compatibility"] : {}
      reasons << "target_not_declared_compatible" unless compatibility["targets"].is_a?(Array) && compatibility["targets"].include?(target["satellite_id"])
      required_caps = compatibility["required_capabilities"].is_a?(Array) ? compatibility["required_capabilities"] : []
      available_caps = target["capabilities"].is_a?(Array) ? target["capabilities"] : []
      absent = required_caps - available_caps
      reasons << "target_missing_capabilities:#{absent.join(',')}" unless absent.empty?

      permissions = skill["declared_permissions"].is_a?(Array) ? skill["declared_permissions"] : []
      forbidden = permissions & FORBIDDEN_PERMISSIONS
      reasons << "forbidden_permission_requested:#{forbidden.join(',')}" unless forbidden.empty?
      allowed = target["allowed_permissions"].is_a?(Array) ? target["allowed_permissions"] : []
      unauthorized = permissions - allowed
      reasons << "permissions_not_allowed_by_target:#{unauthorized.join(',')}" unless unauthorized.empty?

      tests = skill["tests"].is_a?(Array) ? skill["tests"] : []
      reasons << "skill_regression_tests_missing_or_failed" if tests.empty? || tests.any? { |test| !test.is_a?(Hash) || test["passed"] != true }

      base_score = numeric_score(baseline["score"])
      new_score = numeric_score(transferred["score"])
      tolerance = numeric_score(input.dig("thresholds", "max_regression")) || 0.02
      if base_score.nil? || new_score.nil?
        reasons << "baseline_or_transfer_score_missing"
      elsif new_score < base_score - tolerance
        reasons << "transfer_regression_exceeds_tolerance"
      end
      reasons << "independent_review_missing" unless transferred["independent_review"] == true
      uncertainty << "score_is_task_specific_and_not_a_general_intelligence_measure" if base_score && new_score

      decision = if reasons.include?("artifact_digest_mismatch") || forbidden.any?
        "quarantine"
      elsif reasons.empty?
        "eligible_for_shadow"
      else
        "hold"
      end
      report = {
        "schema"=>"acat.verified_skill_transfer","version"=>VERSION,"evaluation_time"=>input["evaluation_time"],"decision"=>decision,
        "skill"=>{"skill_id"=>skill["skill_id"],"version"=>skill["version"],"source_satellite"=>skill["source_satellite"],"target_satellite"=>target["satellite_id"],"artifact_sha256"=>skill["artifact_sha256"]},
        "performance"=>{"baseline_score"=>base_score,"transferred_score"=>new_score,"max_regression"=>tolerance,"delta"=>base_score && new_score ? (new_score-base_score).round(8) : nil},
        "reasons"=>reasons,"uncertainty"=>uncertainty,
        "authority"=>{"proposal_only"=>true,"human_review_required"=>true,"automatic_promotion"=>false,"credential_transfer"=>false,"trust_transfer"=>false,"execution_authority_transfer"=>false,"production_activation"=>false},
        "execution_boundary"=>{"network"=>false,"provider_calls"=>false,"credential_access"=>false,"database_writes"=>false,"production_mutations"=>false,"model_weight_transfer"=>false}
      }
      report["report_digest"] = digest(report)
      report
    end

    def numeric_score(value)
      value.to_f if value.is_a?(Numeric) && value.finite? && value >= 0 && value <= 1
    end
    private_class_method :numeric_score
  end
end

if $PROGRAM_NAME == __FILE__
  puts JSON.pretty_generate(ACAT::VerifiedSkillTransfer.evaluate(JSON.parse(STDIN.read)))
end

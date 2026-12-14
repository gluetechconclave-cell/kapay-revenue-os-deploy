#!/usr/bin/env ruby
# frozen_string_literal: true
require "json"
require "digest"
require "time"

module ACAT
  module ExecutionSandboxFirewall
    module_function

    FORBIDDEN_EFFECTS = %w[financial credential permission_change production_mutation irreversible].freeze
    ALLOWED_EFFECTS = %w[read_only sandbox_write data_mutation external_io financial credential permission_change production_mutation irreversible unknown].freeze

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

    def acyclic?(steps)
      by_id = steps.to_h { |s| [s["step_id"], s] }
      return false if by_id.size != steps.size || by_id.key?(nil)
      visiting = {}
      visited = {}
      visit = lambda do |id|
        return false if visiting[id]
        return true if visited[id]
        node = by_id[id]
        return false unless node
        visiting[id] = true
        Array(node["depends_on"]).each { |dep| return false unless visit.call(dep) }
        visiting.delete(id)
        visited[id] = true
        true
      end
      by_id.keys.all? { |id| visit.call(id) }
    end

    def evaluate(input)
      holds = []
      quarantine = []
      plan = input["plan"] || {}
      auth = input["authorization_preflight"] || {}
      steps = Array(plan["steps"])

      holds << "plan_id_missing" if plan["plan_id"].to_s.empty?
      holds << "correlation_id_missing" if plan["correlation_id"].to_s.empty?
      holds << "plan_digest_invalid" unless valid_digest?(plan["plan_digest"])
      if plan["plan_digest"]
        holds << "plan_digest_mismatch" if plan["plan_digest"] != digest(plan.reject { |k, _| k == "plan_digest" })
      end
      holds << "non_shadow_mode_forbidden" unless plan["mode"] == "shadow"
      holds << "sandbox_isolation_not_proven" unless plan["sandbox_isolated"] == true
      holds << "network_egress_not_disabled" unless plan["network_egress_disabled"] == true
      holds << "provider_dispatch_disabled_not_asserted" unless plan["provider_dispatch_disabled"] == true
      holds << "execution_not_explicitly_disabled" unless plan["execution_enabled"] == false
      holds << "empty_plan" if steps.empty?
      holds << "step_graph_invalid_or_cyclic" unless acyclic?(steps)

      case auth["decision"]
      when "allow_shadow"
        holds << "authorization_request_mismatch" unless auth["request_id"] == plan["authorization_request_id"]
        holds << "authorization_correlation_mismatch" unless auth["correlation_id"] == plan["correlation_id"]
        holds << "authorization_digest_missing" unless valid_digest?(auth["report_digest"])
        holds << "execution_authorization_must_remain_false" unless auth["execution_authorized"] == false
      when "quarantine"
        quarantine << "authorization_preflight_quarantined"
      else
        holds << "authorization_preflight_not_shadow_eligible"
      end

      seen = {}
      write_groups = Hash.new { |h, k| h[k] = [] }
      trace_ids = {}
      steps.each do |step|
        id = step["step_id"]
        holds << "step_id_missing" if id.to_s.empty?
        holds << "duplicate_step_id" if id && seen[id]
        seen[id] = true if id
        holds << "step_correlation_mismatch" unless step["correlation_id"] == plan["correlation_id"]
        holds << "trace_id_missing" if step["trace_id"].to_s.empty?
        holds << "duplicate_trace_id" if step["trace_id"] && trace_ids[step["trace_id"]]
        trace_ids[step["trace_id"]] = true if step["trace_id"]
        effect = step["effect_class"]
        holds << "unknown_effect_class" unless ALLOWED_EFFECTS.include?(effect)
        quarantine << "forbidden_side_effect_#{effect}" if FORBIDDEN_EFFECTS.include?(effect)
        holds << "unmodeled_side_effect" if effect == "unknown"
        holds << "resource_scope_missing" if step["resource_scope"].to_s.empty?
        quarantine << "production_resource_scope_forbidden" if step["resource_scope"].to_s.match?(/production|prod|live/i)
        holds << "effect_manifest_missing" unless step["expected_effects"].is_a?(Array) && !step["expected_effects"].empty?
        holds << "effect_manifest_mismatch" if step["expected_effects"].is_a?(Array) && !step["expected_effects"].include?(effect)
        if %w[sandbox_write data_mutation external_io].include?(effect)
          quarantine << "sandbox_boundary_violation" unless step["sandbox_only"] == true
          holds << "transaction_group_missing" if step["transaction_group"].to_s.empty?
          holds << "compensation_unverified" unless step.dig("compensation", "verified") == true && !step.dig("compensation", "compensation_id").to_s.empty?
          write_groups[step["transaction_group"]] << step
        end
        if step["estimated_cost"].nil? || !step["estimated_cost"].is_a?(Numeric) || step["estimated_cost"] < 0
          holds << "step_cost_unknown"
        end
      end

      max_cost = plan["budget_ceiling"]
      if !max_cost.is_a?(Numeric) || max_cost < 0
        holds << "plan_budget_ceiling_missing"
      else
        total = steps.sum { |s| s["estimated_cost"].is_a?(Numeric) ? s["estimated_cost"] : 0 }
        holds << "plan_budget_ceiling_exceeded" if total > max_cost
      end

      write_groups.each do |group, members|
        holds << "multi_step_write_group_not_atomic" if members.size > 1 && members.any? { |s| s["atomic_group_verified"] != true }
      end

      decision = if quarantine.any?
        "quarantine"
      elsif holds.any?
        "hold"
      else
        "eligible_for_shadow"
      end

      report = {
        "schema" => "acat.execution-sandbox-firewall-report",
        "version" => 1,
        "decision" => decision,
        "plan_id" => plan["plan_id"],
        "correlation_id" => plan["correlation_id"],
        "step_count" => steps.size,
        "side_effect_summary" => steps.group_by { |s| s["effect_class"] || "unknown" }.transform_values(&:size),
        "reasons" => holds.uniq.sort,
        "quarantine_reasons" => quarantine.uniq.sort,
        "execution" => {
          "sandbox_started" => false,
          "step_executed" => false,
          "provider_called" => false,
          "network_used" => false,
          "database_written" => false,
          "external_side_effect_emitted" => false,
          "production_mutated" => false,
          "execution_authorized" => false,
          "shadow_review_only" => decision == "eligible_for_shadow"
        },
        "limitations" => [
          "static_offline_plan_evaluation_only",
          "sandbox_isolation_is_declared_not_runtime_attested",
          "compensation_is_declared_not_executed_or_proven",
          "atomicity_is_attested_not_database_verified",
          "no_actual_execution_or_provider_side_effects"
        ]
      }
      report["report_digest"] = digest(report)
      report
    end
  end
end

if $PROGRAM_NAME == __FILE__
  path = ARGV[0] || "tests/fixtures/acat-execution-sandbox-valid.json"
  puts JSON.pretty_generate(ACAT::ExecutionSandboxFirewall.evaluate(JSON.parse(File.read(path))))
end

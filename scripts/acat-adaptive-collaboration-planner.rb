# frozen_string_literal: true

require "time"
require "json"
require "digest"

module Acat
  module AdaptiveCollaborationPlanner
    PROVIDERS = %w[github cloudflare supabase exa tinyfish posthog vercel n8n apps_script telegram admitad rewardful].freeze
    DATA_CLASSES = %w[public internal personal sensitive financial secret].freeze
    module_function

    def plan(task, capabilities, now: Time.now.utc)
      raise ArgumentError, "task must be an object" unless task.is_a?(Hash)
      raise ArgumentError, "capabilities must be an array" unless capabilities.is_a?(Array)
      required = %w[task_id task_type required_scopes data_class environment allow_paid]
      raise ArgumentError, "missing task fields" unless (required - task.keys).empty?
      raise ArgumentError, "invalid data class" unless DATA_CLASSES.include?(task["data_class"])
      raise ArgumentError, "invalid environment" unless %w[development preview staging production].include?(task["environment"])
      raise ArgumentError, "required_scopes must be unique strings" unless task["required_scopes"].is_a?(Array) && task["required_scopes"].all? { |s| s.is_a?(String) && !s.empty? } && task["required_scopes"].uniq == task["required_scopes"]

      identities = capabilities.map { |c| [c["provider"], c["capability_id"]] }
      raise ArgumentError, "duplicate capability identity" unless identities.uniq.length == identities.length

      candidates = capabilities.map do |cap|
        reasons = []
        provider = cap["provider"]
        reasons << "provider_not_allowlisted" unless PROVIDERS.include?(provider)
        reasons << "task_type_unsupported" unless Array(cap["task_types"]).include?(task["task_type"])
        reasons << "scope_missing" unless (task["required_scopes"] - Array(cap["scopes"])).empty?
        reasons << "data_class_unsupported" unless Array(cap["data_classes"]).include?(task["data_class"])
        reasons << "provider_unhealthy" unless cap["health"] == "healthy"
        begin
          observed = Time.iso8601(cap.fetch("observed_at")).utc
          expires = Time.iso8601(cap.fetch("expires_at")).utc
          reasons << "future_evidence" if observed > now
          reasons << "stale_evidence" if expires <= now || expires <= observed
        rescue StandardError
          reasons << "invalid_evidence_time"
        end
        cost = cap["cost_class"]
        reasons << "paid_not_permitted" if cost == "paid" && task["allow_paid"] != true
        reasons << "unknown_cost" if cost == "unknown"
        reasons << "invalid_cost_class" unless %w[free existing_quota paid unknown].include?(cost)
        eligible = reasons.empty?
        sensitive = %w[personal sensitive financial secret].include?(task["data_class"])
        side_effect = cap["read_only"] != true || task["requires_external_side_effect"] == true
        approval = side_effect || sensitive || task["environment"] == "production" || cap["requires_human_approval"] == true
        tier = if !eligible
                 "blocked"
               elsif approval
                 "approval_required"
               else
                 "automatic_read_only_candidate"
               end
        score = eligible ? (cap["reliability_score"].is_a?(Numeric) ? cap["reliability_score"].to_f : 0.0) : -1.0
        score = -1.0 unless score.between?(0.0, 1.0)
        {
          "provider" => provider.to_s,
          "capability_id" => cap["capability_id"].to_s,
          "tier" => tier,
          "eligible" => eligible,
          "reason_codes" => reasons.uniq.sort,
          "read_only" => cap["read_only"] == true,
          "cost_class" => cost.to_s,
          "reliability_score" => score,
          "idempotent" => cap["idempotent"] == true
        }
      end

      ranked = candidates.sort_by do |c|
        [c["eligible"] ? 0 : 1, c["tier"] == "automatic_read_only_candidate" ? 0 : 1,
         -c["reliability_score"], c["cost_class"] == "free" ? 0 : 1, c["provider"], c["capability_id"]]
      end
      result = {
        "schema_version" => "1.0",
        "task_id" => task["task_id"],
        "decision" => ranked.any? { |c| c["eligible"] } ? "plan_available" : "no_eligible_capability",
        "candidates" => ranked,
        "execution" => "not_executed",
        "provider_mutations" => false
      }
      result["plan_digest"] = Digest::SHA256.hexdigest(JSON.generate(result))
      result
    end
  end
end

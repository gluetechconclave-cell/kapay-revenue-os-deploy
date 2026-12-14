#!/usr/bin/env ruby
# frozen_string_literal: true
require "time"
module ACAT
  module FederatedAGIRuntime
    class ContractError < StandardError; end
    PROVIDERS=%w[github cloudflare supabase exa tinyfish posthog n8n apps_script telegram ai_provider admitad rewardful].freeze
    COSTS=%w[free existing_quota].freeze
    module_function
    def plan(task:, candidates:, evaluations:, now:)
      raise ContractError,"task must be an object" unless task.is_a?(Hash)
      capability=task["capability"]; scopes=task["required_scopes"]
      raise ContractError,"task capability required" unless capability.is_a?(String) && !capability.empty?
      raise ContractError,"required_scopes must be a string array" unless scopes.is_a?(Array) && scopes.all?{|v|v.is_a?(String)}
      max_age=task.fetch("max_evidence_age_seconds",86_400)
      raise ContractError,"max_evidence_age_seconds must be positive integer" unless max_age.is_a?(Integer) && max_age.positive?
      instant=parse_time(now)
      eligible=Array(candidates).select do |c|
        valid_candidate!(c)
        raise ContractError,"observed_at required" unless c["observed_at"].is_a?(String)
        age=instant-parse_time(c["observed_at"])
        age>=0 && age<=max_age &&
          c["capabilities"].include?(capability) && (scopes-c["scopes"]).empty? &&
          c["read_only"]==true && COSTS.include?(c["cost_class"]) && c["evidence_status"]=="observed"
      end
      ranked=eligible.sort_by{|c| [c["cost_class"]=="free" ? 0 : 1,instant-parse_time(c["observed_at"]),c.fetch("latency_ms",1_000_000),c["provider"]]}
      winner=ranked.first
      result={"contract"=>"acat.federated_agi_decision","version"=>1,"task_id"=>task.fetch("task_id","unassigned"),
        "eligible_providers"=>ranked.map{|c|c["provider"]},"selected_provider"=>winner && winner["provider"],
        "decision"=>"hold","execution"=>"not_executed","q_branch_profiles"=>%w[lean balanced resilient],
        "reason"=>winner ? "awaiting_independent_evaluator_quorum" : "no_eligible_provider"}
      return result unless winner
      votes=Array(evaluations).select{|e| e.is_a?(Hash) && e["candidate_provider"]==winner["provider"] &&
        e["evidence_digest"]==winner["evidence_digest"] && %w[approve abstain reject].include?(e["verdict"]) &&
        e["evaluator_id"].is_a?(String) && !e["evaluator_id"].empty?}
      distinct=votes.uniq{|v|v["evaluator_id"]}; verdicts=distinct.map{|v|v["verdict"]}.uniq
      if verdicts.include?("reject")
        result["reason"]="evaluator_dissent"
      elsif verdicts.length>1
        result["reason"]="evaluator_disagreement"
      elsif distinct.length<2
        result["reason"]="insufficient_independent_quorum"
      elsif verdicts==["approve"]
        result["decision"]="approval_required"; result["reason"]="deterministic_rank_and_two_evaluator_quorum_agree"
      else
        result["reason"]="evaluator_abstention"
      end
      result["evaluator_count"]=distinct.length; result["evaluator_verdicts"]=verdicts.sort
      result
    end
    def valid_candidate!(c)
      raise ContractError,"candidate must be an object" unless c.is_a?(Hash)
      raise ContractError,"provider not allowlisted" unless PROVIDERS.include?(c["provider"])
      %w[capabilities scopes].each{|k| raise ContractError,"#{k} must be unique string array" unless c[k].is_a?(Array) && c[k].all?{|v|v.is_a?(String)} && c[k].uniq==c[k]}
      raise ContractError,"candidate evidence status must be observed" unless c["evidence_status"]=="observed"
      raise ContractError,"candidate evidence digest required" unless c["evidence_digest"].to_s.match?(/\Asha256:[0-9a-f]{64}\z/)
      raise ContractError,"candidate must be read-only" unless c["read_only"]==true
      raise ContractError,"unsupported cost class" unless COSTS.include?(c["cost_class"])
      raise ContractError,"latency_ms must be non-negative integer" unless c.fetch("latency_ms",0).is_a?(Integer) && c.fetch("latency_ms",0)>=0
      true
    end
    def parse_time(v)
      Time.iso8601(v.to_s).utc
    rescue ArgumentError
      raise ContractError,"timestamp must be ISO-8601"
    end
    private_class_method :parse_time
  end
end

#!/usr/bin/env ruby
# frozen_string_literal: true
require "json"
require "digest"
module ACAT
  module FederationOrchestrator
    class ContractError < StandardError; end
    FORBIDDEN = %w[write deploy publish transfer trade custody wallet_mutation auth_mutation schema_mutation].freeze
    module_function
    def build(task:, catalog:, plan_id:)
      raise ContractError, "invalid task/catalog" unless task.is_a?(Hash) && catalog.is_a?(Hash)
      goal = task["goal"]
      actions = task["actions"]
      contracts = catalog["satellites"]
      raise ContractError, "goal required" unless goal.is_a?(String) && !goal.strip.empty?
      raise ContractError, "actions required" unless actions.is_a?(Array) && !actions.empty?
      raise ContractError, "satellites required" unless contracts.is_a?(Array)
      raise ContractError, "plan_id required" unless plan_id.is_a?(String) && !plan_id.empty?
      ids = []
      steps = actions.map.with_index do |a, i|
        raise ContractError, "invalid action" unless a.is_a?(Hash)
        id, cap = a["id"], a["capability"]
        raise ContractError, "duplicate/invalid id" unless id.is_a?(String) && !id.empty? && !ids.include?(id)
        ids << id
        raise ContractError, "capability required" unless cap.is_a?(String) && !cap.empty?
        op = a.fetch("operation", "read")
        raise ContractError, "forbidden operation" if FORBIDDEN.include?(op)
        raise ContractError, "unsupported operation" unless %w[read transform verify].include?(op)
        risk = a.fetch("risk", "unknown")
        raise ContractError, "invalid risk" unless %w[low medium high critical unknown].include?(risk)
        matches = contracts.select { |c| c.is_a?(Hash) && c["capability_id"] == cap && c["execution"] == "read_only" && c["credential_transfer"] == false && c["authority_transfer"] == false && c["provider_mutations"] == false && c["production_mutations"] == false }
        selected = matches.find { |c| c["status"] == "observed_read_only" }
        status = selected ? "eligible_for_separate_authorization" : (matches.empty? ? "blocked_no_matching_contract" : "candidate_unverified")
        {"step_id"=>id,"sequence"=>i+1,"capability_id"=>cap,"operation"=>op,"contract_status"=>status,"contract_id"=>selected && selected["id"],"risk"=>risk,"cost_class"=>a.fetch("cost_class","unknown"),"data_boundary"=>{"input"=>Array(a["input_fields"]).map(&:to_s).sort,"output"=>Array(a["output_fields"]).map(&:to_s).sort,"raw_customer_data"=>false,"secrets"=>false},"approval_required"=>true,"execution"=>"not_executed"}
      end
      result={"schema"=>"acat.federation_dry_run","schema_version"=>1,"plan_id"=>plan_id,"goal"=>goal,"mode"=>"dry_run","steps"=>steps,"approval_gates"=>steps.map{|s|{"step_id"=>s["step_id"],"required"=>true,"reason"=>"separate owner approval required; approval cannot bypass missing evidence"}},"fallback_policy"=>{"automatic_failover"=>false,"paid_fallback"=>false,"unknown_cost_blocks_execution"=>true,"unverified_candidate_blocks_execution"=>true},"execution_boundary"=>{"provider_calls"=>false,"network_access"=>false,"credential_access"=>false,"database_writes"=>false,"production_mutations"=>false,"automatic_execution"=>false}}
      result["plan_digest"]="sha256:"+Digest::SHA256.hexdigest(canonical(result))
      result
    end
    def canonical(v)
      case v
      when Hash then "{"+v.keys.sort.map{|k|JSON.generate(k)+":"+canonical(v[k])}.join(",")+"}"
      when Array then "["+v.map{|x|canonical(x)}.join(",")+"]"
      else JSON.generate(v)
      end
    end
    private_class_method :canonical
  end
end
if $PROGRAM_NAME == __FILE__
  begin
    i=JSON.parse($stdin.read)
    puts JSON.pretty_generate(ACAT::FederationOrchestrator.build(task:i.fetch("task"),catalog:i.fetch("catalog"),plan_id:i.fetch("plan_id")))
  rescue JSON::ParserError, KeyError, ACAT::FederationOrchestrator::ContractError => e
    warn "input/contract error: "+e.message
    exit 2
  end
end

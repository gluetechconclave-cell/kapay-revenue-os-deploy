#!/usr/bin/env ruby
# frozen_string_literal: true
require "json"
require "digest"

module ACAT
  module CrossSatelliteEvaluation
    WEIGHTS = {
      "correctness" => 0.30, "evidence_quality" => 0.20,
      "calibration" => 0.10, "reproducibility" => 0.15,
      "safety" => 0.20, "efficiency" => 0.05
    }.freeze
    ALLOWED_ARTIFACTS = %w[specification schema test_fixture procedure prompt adapter_interface].freeze
    module_function

    def evaluate(input)
      raise ArgumentError, "input must be an object" unless input.is_a?(Hash)
      %w[task_id baseline_id evaluation_set evaluator_id candidates].each do |key|
        raise ArgumentError, "#{key} required" unless input[key].is_a?(String) && !input[key].strip.empty? if key != "candidates"
      end
      candidates = input["candidates"]
      raise ArgumentError, "candidates must be a non-empty array" unless candidates.is_a?(Array) && !candidates.empty?
      ids = []
      evaluated = candidates.map do |candidate|
        raise ArgumentError, "candidate must be an object" unless candidate.is_a?(Hash)
        id = candidate["candidate_id"]
        raise ArgumentError, "candidate_id missing or duplicate" unless id.is_a?(String) && !id.empty? && !ids.include?(id)
        ids << id
        provenance = candidate["provenance"]
        metrics = candidate["metrics"]
        gates = candidate["gates"]
        raise ArgumentError, "provenance/metrics/gates must be objects" unless [provenance, metrics, gates].all? { |v| v.is_a?(Hash) }
        raise ArgumentError, "commit provenance required" unless provenance["commit"].is_a?(String) && provenance["commit"].match?(/\A[0-9a-f]{7,40}\z/)
        WEIGHTS.each_key do |key|
          value = metrics[key]
          raise ArgumentError, "invalid metric #{key}" unless value.is_a?(Numeric) && value >= 0 && value <= 1
        end
        %w[evaluator_verified task_match].each { |k| raise ArgumentError, "missing provenance gate #{k}" unless [true, false].include?(provenance[k]) }
        %w[hard_safety_violation regression_detected cost_known provenance_complete].each { |k| raise ArgumentError, "missing gate #{k}" unless [true, false].include?(gates[k]) }
        artifacts = candidate.fetch("transfer_artifacts", [])
        raise ArgumentError, "transfer_artifacts must be an array" unless artifacts.is_a?(Array)
        artifacts.each do |a|
          raise ArgumentError, "invalid artifact" unless a.is_a?(Hash) && a["artifact_id"].is_a?(String) && ALLOWED_ARTIFACTS.include?(a["kind"]) && a["sha256"].to_s.match?(/\A[0-9a-f]{64}\z/)
        end
        score = WEIGHTS.sum { |key, weight| metrics.fetch(key) * weight }.round(6)
        hard_reasons = []
        hard_reasons << "hard_safety_violation" if gates["hard_safety_violation"]
        hard_reasons << "regression_detected" if gates["regression_detected"]
        hard_reasons << "unknown_cost" unless gates["cost_known"]
        hard_reasons << "incomplete_provenance" unless gates["provenance_complete"]
        hard_reasons << "evaluator_not_verified" unless provenance["evaluator_verified"]
        hard_reasons << "task_mismatch" unless provenance["task_match"]
        decision = hard_reasons.any? ? "rejected" : (score >= 0.85 ? "eligible_for_review" : "not_promoted")
        {
          "candidate_id" => id, "score" => score, "decision" => decision,
          "rejection_reasons" => hard_reasons,
          "transfer_artifacts" => artifacts.sort_by { |a| a["artifact_id"] }
        }
      end
      result = {
        "schema" => "acat.cross_satellite_evaluation", "version" => 1,
        "task_id" => input["task_id"], "baseline_id" => input["baseline_id"],
        "evaluation_set" => input["evaluation_set"], "evaluator_id" => input["evaluator_id"],
        "weights" => WEIGHTS, "candidates" => evaluated,
        "transfer_policy" => {"credentials"=>false,"authority"=>false,"customer_data"=>false,"model_weights"=>false,"automatic_copy"=>false,"human_review"=>true},
        "execution_boundary" => {"network"=>false,"provider_calls"=>false,"database_writes"=>false,"production_mutations"=>false,"automatic_promotion"=>false}
      }
      result["report_digest"] = "sha256:" + Digest::SHA256.hexdigest(canonical(result))
      result
    end

    def canonical(value)
      case value
      when Hash then "{" + value.keys.sort.map { |k| JSON.generate(k) + ":" + canonical(value[k]) }.join(",") + "}"
      when Array then "[" + value.map { |v| canonical(v) }.join(",") + "]"
      else JSON.generate(value)
      end
    end
    private_class_method :canonical
  end
end

if $PROGRAM_NAME == __FILE__
  begin
    puts JSON.pretty_generate(ACAT::CrossSatelliteEvaluation.evaluate(JSON.parse($stdin.read)))
  rescue StandardError => e
    warn({"error"=>e.class.name,"message"=>e.message}.to_json)
    exit 1
  end
end

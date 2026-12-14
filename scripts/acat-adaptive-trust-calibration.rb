#!/usr/bin/env ruby
# frozen_string_literal: true
require "json"
require "digest"
require "time"

module ACAT
  module AdaptiveTrustCalibration
    VERDICTS = %w[accept reject abstain].freeze
    module_function

    def evaluate(input)
      raise ArgumentError, "input must be an object" unless input.is_a?(Hash)
      at = text(input, "evaluation_time")
      Time.parse(at)
      min_independent = integer(input, "minimum_independent_assessors", 2, 2)
      min_history = integer(input, "minimum_history_samples", 5, 1)
      min_accuracy = number(input, "minimum_historical_accuracy", 0.65, 0.0, 1.0)
      min_calibration = integer(input, "minimum_calibration_observations", 5, 1)

      evidence = input["evidence"]
      assessments = input["assessments"]
      histories = input["assessor_history"]
      calibration = input["calibration_observations"] || []
      candidates = input["candidate_routes"]
      [evidence, assessments, histories, calibration].each { |v| raise ArgumentError, "expected array input" unless v.is_a?(Array) }
      raise ArgumentError, "candidate_routes must be a non-empty array" unless candidates.is_a?(Array) && !candidates.empty?

      evidence_map = {}
      evidence.each do |item|
        raise ArgumentError, "evidence record must be an object" unless item.is_a?(Hash)
        id = text(item, "id")
        raise ArgumentError, "duplicate evidence id" if evidence_map.key?(id)
        digest = text(item, "digest")
        raise ArgumentError, "invalid evidence digest" unless digest.match?(/\A[a-f0-9]{64}\z/)
        source = text(item, "source_id")
        raise ArgumentError, "verified must be boolean" unless [true, false].include?(item["verified"])
        evidence_map[id] = { "digest" => digest, "source_id" => source, "verified" => item["verified"] }
      end

      history_map = {}
      histories.each do |item|
        raise ArgumentError, "assessor history must be an object" unless item.is_a?(Hash)
        id = text(item, "evaluator_id")
        raise ArgumentError, "duplicate assessor history" if history_map.key?(id)
        correct = integer(item, "correct", 0, 0)
        total = integer(item, "total", 0, 0)
        raise ArgumentError, "correct cannot exceed total" if correct > total
        history_map[id] = { "correct" => correct, "total" => total }
      end

      routes = candidates.to_h do |item|
        raise ArgumentError, "candidate route must be an object" unless item.is_a?(Hash)
        id = text(item, "route_id")
        [id, item]
      end
      raise ArgumentError, "duplicate candidate route" unless routes.length == candidates.length

      seen = {}
      by_route = Hash.new { |h, k| h[k] = [] }
      assessments.each do |item|
        raise ArgumentError, "assessment must be an object" unless item.is_a?(Hash)
        evaluator = text(item, "evaluator_id")
        route = text(item, "route_id")
        raise ArgumentError, "unknown route" unless routes.key?(route)
        verdict = text(item, "verdict")
        raise ArgumentError, "unsupported verdict" unless VERDICTS.include?(verdict)
        key = [evaluator, route]
        raise ArgumentError, "duplicate evaluator assessment" if seen[key]
        seen[key] = true
        refs = item["evidence_ids"]
        raise ArgumentError, "evidence_ids must be a non-empty array" unless refs.is_a?(Array) && !refs.empty?
        raise ArgumentError, "unknown evidence reference" unless (refs - evidence_map.keys).empty?
        raise ArgumentError, "unverified evidence reference" unless refs.all? { |ref| evidence_map[ref]["verified"] }
        confidence = item["confidence"]
        raise ArgumentError, "confidence must be between 0 and 1" unless confidence.is_a?(Numeric) && confidence >= 0 && confidence <= 1
        profile = history_map[evaluator]
        trusted = profile && profile["total"] >= min_history && (profile["correct"].to_f / profile["total"]) >= min_accuracy
        by_route[route] << {
          "evaluator_id" => evaluator, "verdict" => verdict,
          "evidence_ids" => refs.sort,
          "source_ids" => refs.map { |ref| evidence_map[ref]["source_id"] }.uniq.sort,
          "confidence" => confidence,
          "historical_accuracy" => profile && profile["total"].positive? ? profile["correct"].to_f / profile["total"] : nil,
          "history_samples" => profile ? profile["total"] : 0,
          "trust_status" => trusted ? "calibrated" : "insufficient_or_low_history"
        }
      end

      calibration_rows = calibration.map do |row|
        raise ArgumentError, "calibration observation must be an object" unless row.is_a?(Hash)
        evaluator = text(row, "evaluator_id")
        confidence = row["confidence"]
        outcome = row["outcome"]
        raise ArgumentError, "calibration confidence must be between 0 and 1" unless confidence.is_a?(Numeric) && confidence >= 0 && confidence <= 1
        raise ArgumentError, "calibration outcome must be boolean" unless [true, false].include?(outcome)
        { "evaluator_id" => evaluator, "confidence" => confidence.to_f, "outcome" => outcome }
      end
      brier = if calibration_rows.length >= min_calibration
        calibration_rows.sum { |row| (row["confidence"] - (row["outcome"] ? 1.0 : 0.0))**2 } / calibration_rows.length
      end

      route_reports = routes.keys.sort.map do |route_id|
        votes = by_route[route_id]
        accepted = votes.select { |v| v["verdict"] == "accept" }
        rejected = votes.any? { |v| v["verdict"] == "reject" }
        abstained = votes.any? { |v| v["verdict"] == "abstain" }
        # Conservative greedy independence: any shared source invalidates the later vote for quorum.
        used_sources = []
        independent = []
        correlated = []
        unknown_sources = []
        votes.sort_by { |v| v["evaluator_id"] }.each do |vote|
          sources = vote["source_ids"]
          if sources.empty?
            unknown_sources << vote["evaluator_id"]
          elsif !(sources & used_sources).empty?
            correlated << vote["evaluator_id"]
          else
            independent << vote
            used_sources.concat(sources)
          end
        end
        untrusted = accepted.reject { |v| v["trust_status"] == "calibrated" }.map { |v| v["evaluator_id"] }
        reasons = []
        reasons << "insufficient_independent_assessors" if independent.length < min_independent
        reasons << "correlated_evidence_sources" unless correlated.empty?
        reasons << "unknown_source_independence" unless unknown_sources.empty?
        reasons << "untrusted_assessor_history" unless untrusted.empty?
        reasons << "assessor_rejection" if rejected
        reasons << "assessor_abstention" if abstained
        reasons << "no_accept_quorum" if accepted.length < min_independent
        pass = reasons.empty? && independent.count { |v| v["verdict"] == "accept" && v["trust_status"] == "calibrated" } >= min_independent
        {
          "route_id" => route_id, "consensus_candidate" => pass,
          "decision" => pass ? "calibrated_consensus_candidate" : "review_required",
          "reasons" => reasons,
          "independent_assessor_ids" => independent.map { |v| v["evaluator_id"] },
          "correlated_assessor_ids" => correlated,
          "unknown_independence_assessor_ids" => unknown_sources,
          "untrusted_assessor_ids" => untrusted,
          "assessments" => votes.sort_by { |v| v["evaluator_id"] }
        }
      end

      passes = route_reports.select { |r| r["consensus_candidate"] }
      decision = passes.empty? ? "review" : (passes.length > 1 ? "ambiguous" : "calibrated_consensus_candidate")
      report = {
        "schema" => "acat.adaptive_trust_calibration", "version" => 1,
        "evaluation_time" => at, "decision" => decision,
        "preferred_candidate" => passes.length == 1 ? passes.first["route_id"] : nil,
        "thresholds" => { "minimum_independent_assessors" => min_independent, "minimum_history_samples" => min_history, "minimum_historical_accuracy" => min_accuracy, "minimum_calibration_observations" => min_calibration },
        "calibration" => { "observations" => calibration_rows.length, "brier_score" => brier, "status" => brier.nil? ? "uncalibrated_insufficient_sample" : "sampled_not_a_truth_guarantee" },
        "routes" => route_reports,
        "uncertainty" => [("calibration_sample_insufficient" if brier.nil?), ("no_route_passed_trust_gate" if passes.empty?), ("multiple_routes_passed_trust_gate" if passes.length > 1)].compact,
        "summary" => { "candidate_routes" => route_reports.length, "trusted_consensus_routes" => passes.length, "review_routes" => route_reports.count { |r| !r["consensus_candidate"] } },
        "authority" => { "proposal_only" => true, "human_review_required" => true, "automatic_trust_promotion" => false, "automatic_route_selection" => false, "route_execution" => false, "authority_transfer" => false },
        "execution_boundary" => { "network" => false, "provider_calls" => false, "credential_access" => false, "database_writes" => false, "production_mutations" => false }
      }
      report["report_digest"] = "sha256:" + Digest::SHA256.hexdigest(canonical(report))
      report
    end

    def text(obj, key)
      value = obj[key]
      raise ArgumentError, "#{key} must be non-empty text" unless value.is_a?(String) && !value.strip.empty?
      value
    end

    def integer(obj, key, default, minimum)
      value = obj.fetch(key, default)
      raise ArgumentError, "#{key} must be an integer >= #{minimum}" unless value.is_a?(Integer) && value >= minimum
      value
    end

    def number(obj, key, default, minimum, maximum)
      value = obj.fetch(key, default)
      raise ArgumentError, "#{key} must be between #{minimum} and #{maximum}" unless value.is_a?(Numeric) && value >= minimum && value <= maximum
      value.to_f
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
    puts JSON.pretty_generate(ACAT::AdaptiveTrustCalibration.evaluate(JSON.parse($stdin.read)))
  rescue StandardError => error
    warn({ "error" => error.class.name, "message" => error.message }.to_json)
    exit 1
  end
end

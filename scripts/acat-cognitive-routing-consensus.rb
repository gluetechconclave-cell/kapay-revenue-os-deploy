#!/usr/bin/env ruby
# frozen_string_literal: true
require "json"
require "digest"
require "time"

module ACAT
  module CognitiveRoutingConsensus
    VERDICTS = %w[accept reject abstain].freeze
    module_function

    def evaluate(input)
      raise ArgumentError, "input must be an object" unless input.is_a?(Hash)
      evaluation_time = required_text(input, "evaluation_time")
      Time.parse(evaluation_time)
      graph = input["capability_graph"]
      raise ArgumentError, "capability_graph must be an object" unless graph.is_a?(Hash)
      graph_caps = graph["capabilities"]
      raise ArgumentError, "capability_graph capabilities must be an array" unless graph_caps.is_a?(Array)
      capability_map = graph_caps.to_h do |cap|
        raise ArgumentError, "invalid capability graph record" unless cap.is_a?(Hash)
        [required_text(cap, "capability_id"), cap["eligible"] == true]
      end
      raise ArgumentError, "duplicate capability graph id" unless capability_map.length == graph_caps.length

      evidence = input["evidence"]
      routes = input["candidates"]
      assessments = input["assessments"]
      raise ArgumentError, "evidence must be an array" unless evidence.is_a?(Array)
      raise ArgumentError, "candidates must be a non-empty array" unless routes.is_a?(Array) && !routes.empty?
      raise ArgumentError, "assessments must be an array" unless assessments.is_a?(Array)

      evidence_map = {}
      evidence.each do |item|
        raise ArgumentError, "evidence record must be an object" unless item.is_a?(Hash)
        id = required_text(item, "id")
        raise ArgumentError, "duplicate evidence id" if evidence_map.key?(id)
        digest = required_text(item, "digest")
        raise ArgumentError, "invalid evidence digest" unless digest.match?(/\A[a-f0-9]{64}\z/)
        raise ArgumentError, "verified must be boolean" unless [true, false].include?(item["verified"])
        evidence_map[id] = item
      end

      min_consensus = input.fetch("minimum_independent_assessors", 2)
      raise ArgumentError, "minimum_independent_assessors must be >= 2" unless min_consensus.is_a?(Integer) && min_consensus >= 2

      route_map = {}
      routes.each do |route|
        raise ArgumentError, "candidate must be an object" unless route.is_a?(Hash)
        id = required_text(route, "route_id")
        raise ArgumentError, "duplicate route_id" if route_map.key?(id)
        caps = route["capability_ids"]
        refs = route["evidence_ids"]
        raise ArgumentError, "capability_ids must be a non-empty array" unless caps.is_a?(Array) && !caps.empty?
        raise ArgumentError, "evidence_ids must be a non-empty array" unless refs.is_a?(Array) && !refs.empty?
        raise ArgumentError, "duplicate capability reference" unless caps.uniq.length == caps.length
        raise ArgumentError, "duplicate evidence reference" unless refs.uniq.length == refs.length
        unknown = caps - capability_map.keys
        raise ArgumentError, "unknown capability reference" unless unknown.empty?
        unknown_evidence = refs - evidence_map.keys
        raise ArgumentError, "unknown evidence reference" unless unknown_evidence.empty?
        route_map[id] = route
      end

      assessment_map = Hash.new { |h, k| h[k] = [] }
      seen = {}
      assessments.each do |assessment|
        raise ArgumentError, "assessment must be an object" unless assessment.is_a?(Hash)
        evaluator = required_text(assessment, "evaluator_id")
        route_id = required_text(assessment, "route_id")
        raise ArgumentError, "unknown assessment route" unless route_map.key?(route_id)
        verdict = required_text(assessment, "verdict")
        raise ArgumentError, "unsupported verdict" unless VERDICTS.include?(verdict)
        key = [evaluator, route_id]
        raise ArgumentError, "duplicate evaluator assessment" if seen[key]
        seen[key] = true
        refs = assessment["evidence_ids"] || []
        raise ArgumentError, "assessment evidence_ids must be a non-empty array" unless refs.is_a?(Array) && !refs.empty?
        raise ArgumentError, "duplicate assessment evidence" unless refs.uniq.length == refs.length
        raise ArgumentError, "unknown assessment evidence" unless (refs - evidence_map.keys).empty?
        route_refs = route_map.fetch(route_id)["evidence_ids"]
        raise ArgumentError, "assessment evidence is not bound to candidate route" unless (refs - route_refs).empty?
        raise ArgumentError, "unverified assessment evidence" unless refs.all? { |ref| evidence_map[ref]["verified"] == true }
        assessment_map[route_id] << { "evaluator_id" => evaluator, "verdict" => verdict, "evidence_ids" => refs.sort }
      end

      results = route_map.keys.sort.map do |route_id|
        route = route_map.fetch(route_id)
        caps = route["capability_ids"]
        refs = route["evidence_ids"]
        ineligible_caps = caps.reject { |id| capability_map[id] }
        unverified_evidence = refs.reject { |id| evidence_map[id]["verified"] == true }
        votes = assessment_map[route_id]
        accepts = votes.count { |v| v["verdict"] == "accept" }
        rejects = votes.count { |v| v["verdict"] == "reject" }
        abstains = votes.count { |v| v["verdict"] == "abstain" }
        reasons = []
        reasons << "ineligible_capability" unless ineligible_caps.empty?
        reasons << "unverified_route_evidence" unless unverified_evidence.empty?
        reasons << "insufficient_independent_assessors" if votes.length < min_consensus
        reasons << "assessor_disagreement" if rejects.positive? || abstains.positive?
        reasons << "no_accept_consensus" if accepts < min_consensus
        consensus = reasons.empty?
        {
          "route_id" => route_id,
          "eligible" => ineligible_caps.empty? && unverified_evidence.empty?,
          "consensus" => consensus,
          "decision" => consensus ? "consensus_candidate" : "independent_verification_required",
          "reasons" => reasons,
          "capability_ids" => caps.sort,
          "vote_summary" => { "independent_assessors" => votes.length, "accept" => accepts, "reject" => rejects, "abstain" => abstains },
          "assessments" => votes.sort_by { |v| v["evaluator_id"] }
        }
      end

      consensus_routes = results.select { |r| r["consensus"] }
      preferred = consensus_routes.length == 1 ? consensus_routes.first["route_id"] : nil
      overall = if consensus_routes.empty?
        "verify"
      elsif consensus_routes.length > 1
        "ambiguous"
      else
        "consensus_candidate"
      end
      uncertainty = []
      uncertainty << "no_route_reached_independent_consensus" if consensus_routes.empty?
      uncertainty << "multiple_routes_reached_consensus" if consensus_routes.length > 1
      uncertainty << "one_or_more_routes_require_review" if results.any? { |r| !r["consensus"] }

      report = {
        "schema" => "acat.cognitive_routing_consensus",
        "version" => 1,
        "evaluation_time" => evaluation_time,
        "decision" => overall,
        "preferred_candidate" => preferred,
        "minimum_independent_assessors" => min_consensus,
        "routes" => results,
        "uncertainty" => uncertainty,
        "summary" => { "candidate_routes" => results.length, "consensus_routes" => consensus_routes.length, "review_routes" => results.count { |r| !r["consensus"] } },
        "authority" => { "proposal_only" => true, "human_review_required" => true, "automatic_route_selection" => false, "route_execution" => false, "authority_transfer" => false },
        "execution_boundary" => { "network" => false, "provider_calls" => false, "credential_access" => false, "database_writes" => false, "production_mutations" => false }
      }
      report["report_digest"] = "sha256:" + Digest::SHA256.hexdigest(canonical(report))
      report
    end

    def required_text(object, key)
      value = object[key]
      raise ArgumentError, "#{key} must be non-empty text" unless value.is_a?(String) && !value.strip.empty?
      value
    end

    def canonical(value)
      case value
      when Hash then "{" + value.keys.sort.map { |key| JSON.generate(key) + ":" + canonical(value[key]) }.join(",") + "}"
      when Array then "[" + value.map { |item| canonical(item) }.join(",") + "]"
      else JSON.generate(value)
      end
    end
    private_class_method :canonical
  end
end

if $PROGRAM_NAME == __FILE__
  begin
    puts JSON.pretty_generate(ACAT::CognitiveRoutingConsensus.evaluate(JSON.parse($stdin.read)))
  rescue StandardError => error
    warn({ "error" => error.class.name, "message" => error.message }.to_json)
    exit 1
  end
end

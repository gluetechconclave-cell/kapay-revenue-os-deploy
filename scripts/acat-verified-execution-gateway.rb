#!/usr/bin/env ruby
# frozen_string_literal: true
require "json"
require "digest"
require_relative "acat-federated-control-plane"
require_relative "acat-cognitive-routing-consensus"

module ACAT
  module VerifiedExecutionGateway
    module_function

    def evaluate(input)
      raise ArgumentError, "input must be an object" unless input.is_a?(Hash)
      request = input.fetch("request")
      providers = input.fetch("providers")
      now = input.fetch("now")
      graph = input.fetch("capability_graph")
      evidence = input.fetch("evidence")
      assessments = input.fetch("assessments")

      plan = ACAT::ControlPlane.plan(request: request, providers: providers, now: now)
      route_evidence_ids = input.fetch("route_evidence_ids")
      raise ArgumentError, "route_evidence_ids must be a non-empty array" unless route_evidence_ids.is_a?(Array) && !route_evidence_ids.empty?

      candidates = plan.fetch("candidates").map do |provider|
        {
          "route_id" => provider.fetch("provider_id"),
          "capability_ids" => [request.fetch("capability")],
          "evidence_ids" => route_evidence_ids
        }
      end

      consensus = if candidates.empty?
        nil
      else
        ACAT::CognitiveRoutingConsensus.evaluate(
          "evaluation_time" => now,
          "capability_graph" => graph,
          "evidence" => evidence,
          "candidates" => candidates,
          "assessments" => assessments,
          "minimum_independent_assessors" => input.fetch("minimum_independent_assessors", 2)
        )
      end

      decision = "hold"
      reason = "no_eligible_provider"
      candidate = nil
      if consensus
        reason = "consensus_not_reached"
        if consensus["decision"] == "ambiguous"
          reason = "multiple_routes_reached_consensus"
        elsif consensus["decision"] == "consensus_candidate"
          winner = consensus["preferred_candidate"]
          if winner == plan["selected_provider"]
            decision = "approval_required"
            reason = "ranked_candidate_and_independent_consensus_match"
            candidate = winner
          else
            reason = "consensus_conflicts_with_deterministic_provider_ranking"
          end
        end
      end

      payload = {
        "contract" => "acat.verified_execution_gateway",
        "version" => "1.0.0",
        "request_id" => required_text(input, "request_id"),
        "provider_plan_digest" => plan.fetch("plan_sha256"),
        "consensus_report_digest" => consensus && consensus.fetch("report_digest"),
        "decision" => decision,
        "reason" => reason,
        "candidate_provider" => candidate,
        "approval" => {
          "required" => true,
          "owner_approval_observed" => false,
          "production_authorized" => false
        },
        "execution" => {
          "status" => "not_executed",
          "provider_invocation" => false,
          "network" => false,
          "credential_access" => false,
          "external_write" => false,
          "database_write" => false,
          "production_mutation" => false,
          "paid_fallback" => false
        }
      }
      payload["decision_digest"] = Digest::SHA256.hexdigest(canonical(payload))
      payload
    end

    def validate(result)
      raise ArgumentError, "result must be an object" unless result.is_a?(Hash)
      body = result.reject { |key, _| key == "decision_digest" }
      expected = Digest::SHA256.hexdigest(canonical(body))
      raise ArgumentError, "decision digest mismatch" unless result["decision_digest"] == expected
      raise ArgumentError, "unsupported decision" unless %w[hold approval_required].include?(result["decision"])
      raise ArgumentError, "execution must remain disabled" unless result.dig("execution", "status") == "not_executed"
      %w[provider_invocation network credential_access external_write database_write production_mutation paid_fallback].each do |key|
        raise ArgumentError, "#{key} must remain false" unless result.dig("execution", key) == false
      end
      raise ArgumentError, "approval must remain required" unless result.dig("approval", "required") == true
      raise ArgumentError, "production authorization forbidden" unless result.dig("approval", "production_authorized") == false
      raise ArgumentError, "candidate only allowed with approval_required" if result["decision"] == "hold" && !result["candidate_provider"].nil?
      true
    end

    def required_text(object, key)
      value = object[key]
      raise ArgumentError, "#{key} must be non-empty text" unless value.is_a?(String) && !value.strip.empty?
      value
    end

    def canonical(value)
      case value
      when Hash
        "{" + value.keys.sort.map { |key| JSON.generate(key.to_s) + ":" + canonical(value[key]) }.join(",") + "}"
      when Array
        "[" + value.map { |item| canonical(item) }.join(",") + "]"
      else
        JSON.generate(value)
      end
    end
  end
end

if $PROGRAM_NAME == __FILE__
  begin
    puts JSON.pretty_generate(ACAT::VerifiedExecutionGateway.evaluate(JSON.parse($stdin.read)))
  rescue StandardError => error
    warn({ "error" => error.class.name, "message" => error.message }.to_json)
    exit 1
  end
end

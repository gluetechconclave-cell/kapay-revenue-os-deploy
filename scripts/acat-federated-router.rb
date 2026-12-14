#!/usr/bin/env ruby
# frozen_string_literal: true
require "json"
require "time"
require "digest"

module ACAT
  module FederatedRouter
    VERSION = "1.0.0"
    ALLOWED_STATUS = %w[connected tested].freeze
    ALLOWED_COST = %w[free existing_quota].freeze
    module_function

    def plan(input)
      raise ArgumentError, "input must be an object" unless input.is_a?(Hash)
      now = parse_time(input.fetch("evaluated_at"))
      request = input.fetch("request")
      raise ArgumentError, "request must be an object" unless request.is_a?(Hash)
      capability = required_text(request, "capability")
      required_scope = required_text(request, "scope")
      environment = required_text(request, "environment")
      raise ArgumentError, "unsupported environment" unless %w[development preview test].include?(environment)
      max_age = request.fetch("max_evidence_age_seconds", 1800)
      raise ArgumentError, "invalid max evidence age" unless max_age.is_a?(Integer) && max_age.positive?
      candidates = input.fetch("providers")
      raise ArgumentError, "providers must be an array" unless candidates.is_a?(Array)
      ids = {}
      eligible = []
      rejected = []
      candidates.each do |provider|
        raise ArgumentError, "provider must be an object" unless provider.is_a?(Hash)
        id = required_text(provider, "id")
        raise ArgumentError, "duplicate provider id: #{id}" if ids[id]
        ids[id] = true
        reasons = []
        reasons << "status_not_verified" unless ALLOWED_STATUS.include?(provider["status"])
        reasons << "capability_missing" unless Array(provider["capabilities"]).include?(capability)
        reasons << "scope_missing" unless Array(provider["scopes"]).include?(required_scope)
        reasons << "not_read_only" unless provider["read_only"] == true
        reasons << "unsupported_cost" unless ALLOWED_COST.include?(provider["cost_class"])
        begin
          age = now - parse_time(provider.fetch("evidence_at"))
          reasons << "future_evidence" if age.negative?
          reasons << "stale_evidence" if age > max_age
        rescue KeyError, ArgumentError
          age = nil
          reasons << "invalid_evidence_timestamp"
        end
        latency = provider["latency_ms"]
        reasons << "invalid_latency" unless latency.is_a?(Numeric) && latency >= 0
        if reasons.empty?
          eligible << { "provider_id" => id, "cost_class" => provider["cost_class"],
            "evidence_age_seconds" => age.to_i, "latency_ms" => latency }
        else
          rejected << { "provider_id" => id, "reasons" => reasons.sort }
        end
      end
      eligible.sort_by! { |p| [p["cost_class"] == "free" ? 0 : 1, p["evidence_age_seconds"], p["latency_ms"], p["provider_id"]] }
      state = input.fetch("event_state", "healthy")
      body = {
        "contract" => "acat.federated_route_plan", "version" => VERSION,
        "evaluated_at" => now.utc.iso8601, "environment" => environment,
        "requested_capability" => capability,
        "selection" => eligible.first ? { "status" => "candidate_selected", "provider_id" => eligible.first["provider_id"] } : { "status" => "no_eligible_provider" },
        "eligible_candidates" => eligible, "rejected_candidates" => rejected,
        "recovery" => recovery_plan(state),
        "execution" => { "provider_invoked" => false, "network_access" => false,
          "credential_access" => false, "production_mutations" => false,
          "automatic_failover" => false, "paid_fallback" => false,
          "human_approval_required_for_activation" => true }
      }
      body["digest"] = Digest::SHA256.hexdigest(JSON.generate(body))
      body
    end

    def recovery_plan(state)
      table = {
        "healthy" => ["none", false],
        "stale" => ["request_read_only_refresh", false],
        "transient_failure" => ["bounded_retry_candidate", true],
        "unauthorized" => ["halt_and_review_permissions", true],
        "contract_drift" => ["quarantine_candidate_and_review_contract", true],
        "unknown" => ["hold_and_collect_evidence", true]
      }
      action = table[state]
      raise ArgumentError, "unsupported event_state: #{state}" unless action
      { "state" => state, "action" => action[0], "approval_required" => action[1] }
    end

    def required_text(hash, key)
      value = hash[key]
      raise ArgumentError, "#{key} must be a non-empty string" unless value.is_a?(String) && !value.strip.empty?
      value
    end

    def parse_time(value)
      Time.iso8601(value)
    rescue ArgumentError, TypeError
      raise ArgumentError, "invalid ISO-8601 timestamp"
    end
  end
end

if $PROGRAM_NAME == __FILE__
  begin
    puts JSON.generate(ACAT::FederatedRouter.plan(JSON.parse(STDIN.read)))
  rescue StandardError => error
    warn({ "error" => error.class.name, "message" => error.message }.to_json)
    exit 1
  end
end

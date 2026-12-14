#!/usr/bin/env ruby
# frozen_string_literal: true
require "json"
require "digest"
require "time"

module ACAT
  module ControlPlane
    VERSION = "1.0.0"
    module_function

    def plan(request:, providers:, now:)
      raise ArgumentError, "request must be an object" unless request.is_a?(Hash)
      raise ArgumentError, "providers must be an array" unless providers.is_a?(Array)
      capability = request.fetch("capability")
      scope = request.fetch("scope")
      environment = request.fetch("environment")
      raise ArgumentError, "unsupported environment" unless %w[development preview test].include?(environment)
      raise ArgumentError, "write-class task requires separate approval workflow" unless request["access_mode"] == "read"
      raise ArgumentError, "capability and scope must be non-empty" if [capability, scope].any? { |v| !v.is_a?(String) || v.empty? }
      instant = Time.parse(now.to_s).utc
      candidates = providers.filter_map do |provider|
        next unless provider.is_a?(Hash)
        next unless %w[connected tested].include?(provider["status"])
        next unless provider["read_only"] == true
        next unless %w[free existing_quota].include?(provider["cost_class"])
        next unless provider["capabilities"].is_a?(Array) && provider["capabilities"].include?(capability)
        next unless provider["scopes"].is_a?(Array) && provider["scopes"].include?(scope)
        next unless provider["contract_version"].to_s.match?(/\A[0-9]+\.[0-9]+\.[0-9]+\z/)
        next unless provider["evidence_at"].is_a?(String)
        evidence_time = Time.parse(provider["evidence_at"]).utc
        age = instant - evidence_time
        next if age.negative? || age > 86_400
        latency = provider["latency_ms"]
        next unless latency.is_a?(Numeric) && latency >= 0
        {
          "provider_id" => provider.fetch("provider_id"),
          "contract_version" => provider["contract_version"],
          "cost_class" => provider["cost_class"],
          "evidence_at" => provider["evidence_at"],
          "latency_ms" => latency
        }
      rescue ArgumentError, KeyError
        nil
      end
      candidates.sort_by! do |p|
        [p["cost_class"] == "free" ? 0 : 1, -Time.parse(p["evidence_at"]).to_f, p["latency_ms"], p["provider_id"]]
      end
      payload = {
        "contract" => "acat.federated_control_plan",
        "version" => VERSION,
        "request" => {"capability" => capability, "scope" => scope, "environment" => environment, "access_mode" => "read"},
        "candidates" => candidates,
        "selected_provider" => candidates.first && candidates.first["provider_id"],
        "execution_status" => "not_executed",
        "approval_required" => true,
        "production_authorized" => false,
        "paid_fallback" => false,
        "safety" => {"network_invoked" => false, "credentials_read" => false, "provider_called" => false, "external_write" => false, "production_mutated" => false}
      }
      payload["plan_sha256"] = Digest::SHA256.hexdigest(canonical(payload))
      payload
    end

    def validate(plan)
      raise ArgumentError, "plan must be an object" unless plan.is_a?(Hash)
      digest = plan["plan_sha256"]
      body = plan.reject { |k, _| k == "plan_sha256" }
      raise ArgumentError, "unsupported plan contract" unless body["contract"] == "acat.federated_control_plan" && body["version"] == VERSION
      raise ArgumentError, "plan digest mismatch" unless digest == Digest::SHA256.hexdigest(canonical(body))
      candidate_ids = body.fetch("candidates").map { |candidate| candidate.fetch("provider_id") }
      raise ArgumentError, "duplicate provider IDs are not allowed" unless candidate_ids.uniq.length == candidate_ids.length
      expected_selection = candidate_ids.first
      raise ArgumentError, "selected provider must be the first ranked candidate" unless body["selected_provider"] == expected_selection
      raise ArgumentError, "execution must remain disabled" unless body["execution_status"] == "not_executed"
      raise ArgumentError, "production authorization forbidden" unless body["production_authorized"] == false
      raise ArgumentError, "paid fallback forbidden" unless body["paid_fallback"] == false
      raise ArgumentError, "provider invocation forbidden" unless body.dig("safety", "provider_called") == false
      true
    end

    def canonical(value)
      case value
      when Hash
        "{" + value.keys.sort.map { |k| JSON.generate(k.to_s) + ":" + canonical(value[k]) }.join(",") + "}"
      when Array
        "[" + value.map { |v| canonical(v) }.join(",") + "]"
      else
        JSON.generate(value)
      end
    end
  end
end

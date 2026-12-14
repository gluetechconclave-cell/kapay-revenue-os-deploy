#!/usr/bin/env ruby
# frozen_string_literal: true
require "json"
require "digest"
require "time"

module ACAT
  module EvidenceMesh
    VERSION = "1.0.0"
    PROVIDERS = %w[github cloudflare supabase exa tinyfish n8n apps_script ai_provider affiliate_network].freeze
    RESOURCES = %w[repository workflow_run pull_request pages_project pages_deployment worker worker_script project schema migration edge_function api_capability workflow model integration].freeze
    STATES = %w[observed active inactive failed unknown].freeze
    SAFE_METADATA = %w[name region runtime_version migration_count table_count rls_table_count function_slug function_version verify_jwt branch deployment_status workflow_name contract_version endpoint_class].freeze
    module_function

    def normalize(input, now:)
      raise ArgumentError, "evidence must be an object" unless input.is_a?(Hash)
      provider = input.fetch("provider")
      resource = input.fetch("resource")
      raise ArgumentError, "provider not allowlisted" unless PROVIDERS.include?(provider)
      raise ArgumentError, "resource not allowlisted" unless RESOURCES.include?(resource)
      state = input.fetch("observed_state", "unknown")
      raise ArgumentError, "invalid observed state" unless STATES.include?(state)
      evidence_at = Time.parse(input.fetch("evidence_at").to_s).utc
      instant = Time.parse(now.to_s).utc
      age = instant - evidence_at
      freshness = if age.negative?
                    "future_dated"
                  elsif age > 86_400
                    "stale"
                  else
                    "fresh"
                  end
      metadata = input.fetch("metadata", {})
      raise ArgumentError, "metadata must be an object" unless metadata.is_a?(Hash)
      safe_metadata = metadata.each_with_object({}) do |(key, value), acc|
        next unless SAFE_METADATA.include?(key.to_s)
        next unless [String, Integer, Float, TrueClass, FalseClass, NilClass].any? { |klass| value.is_a?(klass) }
        acc[key.to_s] = value
      end
      observation = {
        "contract" => "acat.capability_observation",
        "version" => VERSION,
        "provider" => provider,
        "resource" => resource,
        "observed_state" => state,
        "evidence_at" => evidence_at.iso8601,
        "freshness" => freshness,
        "capabilities" => normalize_strings(input["capabilities"]),
        "scopes" => normalize_strings(input["scopes"]),
        "read_only" => input["read_only"] == true,
        "cost_class" => %w[free existing_quota unknown].include?(input["cost_class"]) ? input["cost_class"] : "unknown",
        "metadata" => safe_metadata
      }
      observation["observation_sha256"] = Digest::SHA256.hexdigest(canonical(observation))
      observation
    rescue KeyError, TypeError => e
      raise ArgumentError, e.message
    end

    def health(observations)
      raise ArgumentError, "observations must be an array" unless observations.is_a?(Array)
      counts = Hash.new(0)
      observations.each do |item|
        raise ArgumentError, "invalid observation contract" unless item.is_a?(Hash) && item["contract"] == "acat.capability_observation" && item["version"] == VERSION
        counts[item.fetch("freshness")] += 1
      end
      total = observations.length
      fresh_ratio = total.zero? ? 0.0 : (counts["fresh"].to_f / total).round(4)
      {
        "contract" => "acat.integration_health",
        "version" => VERSION,
        "observation_count" => total,
        "fresh_count" => counts["fresh"],
        "stale_count" => counts["stale"],
        "future_dated_count" => counts["future_dated"],
        "freshness_ratio" => fresh_ratio,
        "health_state" => total.zero? ? "unknown" : (counts["future_dated"].positive? ? "degraded" : (counts["stale"].positive? ? "aging" : "fresh")),
        "provider_connection_status_inferred" => false,
        "production_authorized" => false
      }
    end

    def verify(observation)
      raise ArgumentError, "invalid observation" unless observation.is_a?(Hash)
      digest = observation["observation_sha256"]
      body = observation.reject { |key, _| key == "observation_sha256" }
      raise ArgumentError, "digest mismatch" unless digest == Digest::SHA256.hexdigest(canonical(body))
      true
    end

    def normalize_strings(values)
      return [] unless values.is_a?(Array)
      values.select { |v| v.is_a?(String) && !v.empty? }.uniq.sort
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

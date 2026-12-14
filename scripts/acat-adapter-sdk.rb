#!/usr/bin/env ruby
# frozen_string_literal: true
require "json"
require "digest"
require "time"
require_relative "acat-capability-adapter"

module ACAT
  module AdapterSDK
    class ContractError < StandardError; end
    ADAPTER_CONTRACT = "acat.provider_adapter"
    ADAPTER_VERSION = "1.0.0"
    EVIDENCE_CONTRACT = "acat.live_evidence_observation"
    EVIDENCE_VERSION = 1
    ERROR_CLASSES = {
      "Timeout::Error" => ["timeout", true],
      "Net::ReadTimeout" => ["timeout", true],
      "RateLimitError" => ["rate_limited", true],
      "UnauthorizedError" => ["unauthorized", false],
      "ForbiddenError" => ["forbidden", false],
      "NotFoundError" => ["not_found", false],
      "ContractError" => ["contract_error", false]
    }.freeze

    module_function

    def validate_adapter(adapter)
      raise ContractError, "adapter must be an object" unless adapter.is_a?(Hash)
      required = %w[contract adapter_id provider version capabilities scopes access_mode cost_class evidence_max_age_seconds health_state]
      missing = required.reject { |key| adapter.key?(key) }
      raise ContractError, "missing adapter fields: #{missing.join(', ')}" unless missing.empty?
      raise ContractError, "unsupported adapter contract" unless adapter["contract"] == ADAPTER_CONTRACT
      raise ContractError, "unsupported adapter version" unless adapter["version"] == ADAPTER_VERSION
      %w[adapter_id provider].each { |key| required_text(adapter, key) }
      raise ContractError, "provider must be allowlisted" unless %w[github cloudflare supabase exa tinyfish posthog n8n apps_script telegram ai_provider admitad rewardful].include?(adapter["provider"])
      %w[capabilities scopes].each do |key|
        values = adapter[key]
        raise ContractError, "#{key} must be a non-empty unique string array" unless values.is_a?(Array) && !values.empty? && values.all? { |v| v.is_a?(String) && !v.empty? } && values.uniq.length == values.length
      end
      raise ContractError, "read-only adapter required for v1" unless adapter["access_mode"] == "read"
      raise ContractError, "read_only must be true" unless adapter["read_only"] == true
      raise ContractError, "unsupported cost class" unless %w[free existing_quota].include?(adapter["cost_class"])
      age = adapter["evidence_max_age_seconds"]
      raise ContractError, "evidence_max_age_seconds must be 1..86400" unless age.is_a?(Integer) && age.between?(1, 86_400)
      raise ContractError, "invalid health_state" unless %w[healthy degraded unavailable unknown].include?(adapter["health_state"])
      true
    end

    def normalize_error(error, http_status: nil)
      klass = error.is_a?(Class) ? error.name : error.class.name
      mapped = ERROR_CLASSES[klass]
      category, retryable = mapped || case http_status
      when 408, 504 then ["timeout", true]
      when 429 then ["rate_limited", true]
      when 401 then ["unauthorized", false]
      when 403 then ["forbidden", false]
      when 404 then ["not_found", false]
      when 500..599 then ["provider_unavailable", true]
      when 400..499 then ["provider_rejected", false]
      else ["unknown", false]
      end
      {
        "contract" => "acat.adapter_error",
        "version" => "1.0.0",
        "category" => category,
        "retryable" => retryable,
        "retry_policy" => retryable ? "bounded_backoff_then_reconcile" : "halt_and_review",
        "http_status" => http_status.is_a?(Integer) && http_status.between?(100, 599) ? http_status : nil,
        "raw_message_included" => false
      }
    end

    def ingest_evidence(adapter:, observation:, now:)
      validate_adapter(adapter)
      raise ContractError, "observation must be an object" unless observation.is_a?(Hash)
      raise ContractError, "provider mismatch" unless observation["provider"] == adapter["provider"]
      raise ContractError, "resource must be non-empty" unless observation["resource"].is_a?(String) && !observation["resource"].empty?
      raise ContractError, "source_request_id must be non-empty" unless observation["source_request_id"].is_a?(String) && !observation["source_request_id"].empty?
      raise ContractError, "HTTP status must be successful" unless observation["http_status"].is_a?(Integer) && observation["http_status"].between?(200, 299)
      raise ContractError, "payload must be an object" unless observation["payload"].is_a?(Hash)

      observed_at = parse_time(observation["observed_at"], "observed_at")
      instant = parse_time(now, "now")
      age = instant - observed_at
      raise ContractError, "future evidence rejected" if age.negative?
      raise ContractError, "stale evidence rejected" if age > adapter["evidence_max_age_seconds"]

      normalized = CapabilityAdapter.normalize(
        "provider" => adapter["provider"],
        "resource" => observation["resource"],
        "observed_at" => observed_at.iso8601,
        "payload" => observation["payload"]
      )
      body = {
        "contract" => EVIDENCE_CONTRACT,
        "version" => EVIDENCE_VERSION,
        "adapter_id" => adapter["adapter_id"],
        "adapter_version" => adapter["version"],
        "provider" => adapter["provider"],
        "resource" => observation["resource"],
        "source_request_id" => observation["source_request_id"],
        "observed_at" => observed_at.utc.iso8601,
        "age_seconds" => age.to_i,
        "freshness" => "fresh",
        "status" => "observed",
        "normalized_evidence" => normalized
      }
      body["evidence_digest"] = "sha256:#{Digest::SHA256.hexdigest(canonical(body))}"
      body
    end

    def validate_evidence(evidence, now:)
      raise ContractError, "evidence must be an object" unless evidence.is_a?(Hash)
      body = evidence.reject { |key, _| key == "evidence_digest" }
      expected = "sha256:#{Digest::SHA256.hexdigest(canonical(body))}"
      raise ContractError, "evidence digest mismatch" unless evidence["evidence_digest"] == expected
      raise ContractError, "evidence status must remain observed" unless evidence["status"] == "observed"
      raise ContractError, "freshness must be fresh" unless evidence["freshness"] == "fresh"
      raise ContractError, "nested evidence digest missing" unless evidence.dig("normalized_evidence", "evidence_digest").to_s.match?(/\Asha256:[0-9a-f]{64}\z/)
      age = parse_time(now, "now") - parse_time(evidence["observed_at"], "observed_at")
      raise ContractError, "future evidence rejected" if age.negative?
      raise ContractError, "age_seconds mismatch" unless evidence["age_seconds"] == age.to_i
      true
    end

    def required_text(object, key)
      value = object[key]
      raise ContractError, "#{key} must be non-empty text" unless value.is_a?(String) && !value.strip.empty?
      value
    end
    private_class_method :required_text

    def parse_time(value, label)
      Time.iso8601(value.to_s).utc
    rescue ArgumentError
      raise ContractError, "#{label} must be ISO-8601"
    end
    private_class_method :parse_time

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
    private_class_method :canonical
  end
end

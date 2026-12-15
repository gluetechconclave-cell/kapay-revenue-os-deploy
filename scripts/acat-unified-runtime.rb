#!/usr/bin/env ruby
# frozen_string_literal: true
require "json"
require "time"
require "digest"

module ACAT
  module UnifiedRuntime
    VERSION = "1.0.0"
    REQUIRED = %w[event_id correlation_id idempotency_key source event_type contract_version occurred_at payload].freeze
    SECRET_KEYS = %w[token access_token refresh_token authorization password secret api_key].freeze
    module_function

    def plan(input)
      raise ArgumentError, "input must be an object" unless input.is_a?(Hash)
      event = input.fetch("event")
      raise ArgumentError, "event must be an object" unless event.is_a?(Hash)
      REQUIRED.each { |key| required_text(event, key) unless key == "payload" }
      raise ArgumentError, "payload must be an object" unless event["payload"].is_a?(Hash)
      parse_time(event["occurred_at"])
      version = parse_version(event["contract_version"])
      supported = input.fetch("supported_versions", ["1.0.0"])
      raise ArgumentError, "supported_versions must be a non-empty array" unless supported.is_a?(Array) && !supported.empty?
      supported_versions = supported.map { |v| parse_version(v) }
      compatible = supported_versions.select { |v| v[0] == version[0] && (v <=> version) <= 0 }
      negotiated = compatible.max
      policy = input.fetch("delivery", {})
      max_attempts = policy.fetch("max_attempts", 3)
      attempt = policy.fetch("attempt", 1)
      raise ArgumentError, "invalid retry budget" unless max_attempts.is_a?(Integer) && max_attempts.positive? && attempt.is_a?(Integer) && attempt.positive?

      payload_digest = digest(event["payload"])
      prior = input["prior_idempotency"]
      idempotency = if prior.nil?
        "new"
      elsif prior["payload_digest"] == payload_digest
        "duplicate"
      else
        "conflict"
      end

      status, reason = if negotiated.nil?
        ["quarantined", "no_compatible_contract_version"]
      elsif idempotency == "duplicate"
        ["duplicate_noop", "idempotent_replay"]
      elsif idempotency == "conflict"
        ["quarantined", "idempotency_key_payload_conflict"]
      elsif policy["outcome"] == "permanent_failure"
        ["dead_letter", "permanent_failure"]
      elsif policy["outcome"] == "transient_failure" && attempt >= max_attempts
        ["dead_letter", "retry_budget_exhausted"]
      elsif policy["outcome"] == "transient_failure"
        ["retry_candidate", "transient_failure_within_budget"]
      else
        ["accepted_for_handoff", "contract_and_policy_valid"]
      end

      audit = {
        "event_id" => event["event_id"], "correlation_id" => event["correlation_id"],
        "source" => event["source"], "event_type" => event["event_type"],
        "decision" => status, "reason" => reason, "payload_digest" => payload_digest,
        "secret_fields_excluded" => true
      }
      body = {
        "contract" => "acat.unified_runtime_plan", "version" => VERSION,
        "event_id" => event["event_id"], "correlation_id" => event["correlation_id"],
        "idempotency" => idempotency, "contract_negotiation" => {
          "requested" => event["contract_version"], "selected" => negotiated&.join("."),
          "compatible" => !negotiated.nil?
        },
        "handoff" => { "status" => status, "reason" => reason,
          "attempt" => attempt, "max_attempts" => max_attempts },
        "dead_letter" => { "required" => status == "dead_letter" || status == "quarantined",
          "replay_requires_approval" => true },
        "audit" => audit,
        "execution" => { "provider_invoked" => false, "network_access" => false,
          "credential_access" => false, "external_write" => false,
          "production_mutation" => false, "automatic_replay" => false }
      }
      body["digest"] = Digest::SHA256.hexdigest(canonical_json(body))
      body
    end

    def required_text(hash, key)
      value = hash[key]
      raise ArgumentError, "#{key} must be non-empty text" unless value.is_a?(String) && !value.strip.empty?
      value
    end

    def parse_version(value)
      raise ArgumentError, "invalid semantic version" unless value.is_a?(String) && value.match?(/\A\d+\.\d+\.\d+\z/)
      value.split(".").map(&:to_i)
    end

    def parse_time(value)
      Time.iso8601(value)
    rescue ArgumentError, TypeError
      raise ArgumentError, "invalid occurred_at timestamp"
    end

    def canonical_json(value)
      case value
      when Hash
        value.keys.sort.to_h { |key| [key, JSON.parse(canonical_json(value[key]))] }.to_json
      when Array
        value.map { |item| JSON.parse(canonical_json(item)) }.to_json
      else
        JSON.generate(value)
      end
    end

    def digest(value)
      Digest::SHA256.hexdigest(canonical_json(value))
    end
  end
end

if $PROGRAM_NAME == __FILE__
  begin
    puts JSON.generate(ACAT::UnifiedRuntime.plan(JSON.parse(STDIN.read)))
  rescue StandardError => error
    warn({ "error" => error.class.name, "message" => error.message }.to_json)
    exit 1
  end
end

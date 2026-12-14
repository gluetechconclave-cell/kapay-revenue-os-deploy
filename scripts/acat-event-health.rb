#!/usr/bin/env ruby
# frozen_string_literal: true
require "json"
require "time"
require "digest"

module ACAT
  class EventHealth
    VERSION = "1.0.0"
    DEFAULTS = {
      "github" => { "freshness_seconds" => 900, "max_latency_ms" => 5_000, "retry_budget" => 3 },
      "cloudflare" => { "freshness_seconds" => 900, "max_latency_ms" => 5_000, "retry_budget" => 3 },
      "supabase" => { "freshness_seconds" => 1_800, "max_latency_ms" => 8_000, "retry_budget" => 2 }
    }.freeze

    def self.evaluate(input)
      raise ArgumentError, "input must be an object" unless input.is_a?(Hash)
      raise ArgumentError, "events must be an array" unless input["events"].is_a?(Array)
      now = parse_time(input.fetch("evaluated_at"))
      budgets = input.fetch("budgets", DEFAULTS)
      seen = {}
      observations = input["events"].map do |event|
        validate_event!(event)
        provider = event.fetch("provider")
        policy = budgets.fetch(provider) { raise ArgumentError, "unsupported provider: #{provider}" }
        key = event.fetch("event_id")
        raise ArgumentError, "duplicate event_id: #{key}" if seen[key]
        seen[key] = true
        age = now - parse_time(event.fetch("observed_at"))
        raise ArgumentError, "future observation: #{key}" if age.negative?
        latency = event.fetch("latency_ms")
        raise ArgumentError, "latency_ms must be non-negative" unless latency.is_a?(Numeric) && latency >= 0
        attempts = event.fetch("attempts", 0)
        raise ArgumentError, "attempts must be a non-negative integer" unless attempts.is_a?(Integer) && attempts >= 0
        status = if event.fetch("source_status") != "ok"
          "degraded"
        elsif age > policy.fetch("freshness_seconds")
          "stale"
        elsif latency > policy.fetch("max_latency_ms")
          "degraded"
        else
          "healthy"
        end
        action = if status == "healthy"
          "none"
        elsif event.fetch("transient", false) && attempts < policy.fetch("retry_budget")
          "retry_bounded"
        elsif status == "stale"
          "refresh_evidence"
        else
          "dead_letter_review"
        end
        { "event_id" => key, "provider" => provider, "status" => status,
          "age_seconds" => age.to_i, "latency_ms" => latency, "retry_action" => action,
          "remaining_retry_budget" => [policy.fetch("retry_budget") - attempts, 0].max }
      end
      summary = observations.group_by { |o| o.fetch("status") }.transform_values(&:length)
      body = { "contract" => "acat.event_health", "version" => VERSION,
        "evaluated_at" => now.utc.iso8601, "observations" => observations,
        "summary" => { "total" => observations.length, "by_status" => summary },
        "execution" => { "network_access" => false, "credential_access" => false,
          "provider_invocations" => false, "production_mutations" => false,
          "automatic_failover" => false, "paid_fallback" => false } }
      body["digest"] = Digest::SHA256.hexdigest(JSON.generate(body))
      body
    end

    def self.validate_event!(event)
      raise ArgumentError, "event must be an object" unless event.is_a?(Hash)
      required = %w[event_id provider observed_at source_status latency_ms]
      missing = required.reject { |key| event.key?(key) }
      raise ArgumentError, "missing fields: #{missing.join(",")}" unless missing.empty?
      raise ArgumentError, "invalid event_id" unless event["event_id"].is_a?(String) && !event["event_id"].empty?
      raise ArgumentError, "invalid source_status" unless %w[ok unavailable unauthorized partial].include?(event["source_status"])
    end

    def self.parse_time(value)
      Time.iso8601(value)
    rescue ArgumentError, TypeError
      raise ArgumentError, "invalid ISO-8601 timestamp"
    end
  end
end

if $PROGRAM_NAME == __FILE__
  begin
    puts JSON.generate(ACAT::EventHealth.evaluate(JSON.parse(STDIN.read)))
  rescue StandardError => e
    warn({ error: e.class.name, message: e.message }.to_json)
    exit 1
  end
end

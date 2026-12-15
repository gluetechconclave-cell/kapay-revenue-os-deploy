# frozen_string_literal: true

require "json"
require "digest"
require "time"

module Acat
  module RuntimeEvidence
    PROVIDERS = {
      "github" => %w[repository pull_request workflow_run],
      "cloudflare" => %w[pages_project pages_deployment worker],
      "supabase" => %w[project migration_ledger edge_functions advisor_findings]
    }.freeze
    FORBIDDEN_KEY = /(token|secret|password|authorization|cookie|private.?key|email|phone|address|payload|body|raw.?log)/i

    module_function

    def sanitize_facts(facts)
      raise ArgumentError, "facts must be an object" unless facts.is_a?(Hash)
      facts.each_with_object({}) do |(key, value), result|
        next if key.to_s.match?(FORBIDDEN_KEY)
        next unless value.nil? || value.is_a?(String) || value.is_a?(Numeric) || value == true || value == false
        result[key.to_s] = value
      end.sort.to_h
    end

    def normalize(input, now: Time.now.utc)
      raise ArgumentError, "evidence must be an object" unless input.is_a?(Hash)
      provider = input.fetch("provider")
      resource_type = input.fetch("resource_type")
      raise ArgumentError, "unknown provider/resource" unless PROVIDERS.fetch(provider, []).include?(resource_type)

      observed_at = Time.iso8601(input.fetch("observed_at")).utc
      expires_at = Time.iso8601(input.fetch("expires_at")).utc
      raise ArgumentError, "future observation" if observed_at > now
      raise ArgumentError, "expiry must follow observation" unless expires_at > observed_at
      raise ArgumentError, "expired evidence" if expires_at <= now

      status = input.fetch("status")
      raise ArgumentError, "invalid status" unless %w[observed unavailable error].include?(status)
      facts = status == "observed" ? sanitize_facts(input.fetch("facts", {})) : {}

      envelope = {
        "schema_version" => "1.0",
        "provider" => provider,
        "resource_type" => resource_type,
        "resource_id" => input.fetch("resource_id").to_s,
        "request_id" => input.fetch("request_id").to_s,
        "observed_at" => observed_at.iso8601,
        "expires_at" => expires_at.iso8601,
        "status" => status,
        "facts" => facts
      }
      raise ArgumentError, "missing resource/request identity" if envelope["resource_id"].empty? || envelope["request_id"].length < 8
      canonical = JSON.generate(envelope)
      envelope["evidence_digest"] = Digest::SHA256.hexdigest(canonical)
      envelope
    end

    def reconcile(records)
      raise ArgumentError, "records must be an array" unless records.is_a?(Array)
      seen = {}
      normalized = records.map do |record|
        item = normalize(record)
        key = [item["provider"], item["resource_type"], item["resource_id"], item["request_id"]]
        raise ArgumentError, "duplicate evidence identity" if seen[key]
        seen[key] = true
        item
      end
      normalized.sort_by { |item| [item["provider"], item["resource_type"], item["resource_id"]] }
    end
  end
end

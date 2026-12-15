#!/usr/bin/env ruby
# frozen_string_literal: true
require "json"
require "digest"
require "time"

module ACAT
  module AdaptiveCapabilityPlanner
    module_function

    STATUSES = %w[observed stale unavailable not_observed not_connected].freeze

    def canonical(value)
      case value
      when Hash then value.keys.sort.to_h { |k| [k, canonical(value[k])] }
      when Array then value.map { |v| canonical(v) }
      else value
      end
    end

    def audit(request, candidates)
      errors = []
      errors << "request_invalid" unless request.is_a?(Hash)
      errors << "candidates_invalid" unless candidates.is_a?(Array)
      return result("quarantine", [], errors) unless request.is_a?(Hash) && candidates.is_a?(Array)

      begin
        now = Time.iso8601(request.fetch("now"))
      rescue StandardError
        return result("quarantine", [], ["request_time_invalid"])
      end

      errors << "request_schema_invalid" unless request["schema"] == "acat.adaptive_capability_request" && request["version"] == 1
      errors << "request_must_be_read_only" unless request["read_only"] == true
      errors << "request_capability_missing" if request["capability"].to_s.empty?
      required_scopes = request["required_scopes"]
      allowed_classes = request["allowed_data_classes"]
      errors << "request_scopes_invalid" unless required_scopes.is_a?(Array)
      errors << "request_data_classes_invalid" unless allowed_classes.is_a?(Array)
      return result("quarantine", [], errors) unless errors.empty?

      ids = []
      eligible = []
      rejected = []
      candidates.each do |candidate|
        unless candidate.is_a?(Hash)
          rejected << rejection(nil, "candidate_not_object")
          next
        end
        id = candidate["adapter_id"]
        ids << id
        reason = validate_candidate(candidate, request, now)
        if reason
          rejected << rejection(id, reason)
        else
          h = candidate["health"]
          eligible << {
            "adapter_id" => id, "provider" => candidate["provider"],
            "priority" => candidate["priority"], "p95_latency_ms" => h["p95_latency_ms"],
            "error_rate" => h["error_rate"], "availability" => h["availability"],
            "quota_headroom" => h["quota_headroom"], "provenance_ref" => candidate["provenance_ref"]
          }
        end
      end

      return result("quarantine", [], ["duplicate_adapter_ids"], rejected) unless ids.uniq.length == ids.length
      eligible.sort_by! { |c| [-c["priority"], c["p95_latency_ms"], c["error_rate"], c["provider"], c["adapter_id"]] }
      decision = eligible.empty? ? "hold" : "eligible_for_human_review"
      result(decision, eligible, errors, rejected)
    end

    def validate_candidate(c, request, now)
      return "candidate_schema_invalid" unless c["schema"] == "acat.adaptive_capability_candidate" && c["version"] == 1
      return "candidate_identity_missing" if %w[adapter_id provider capability contract_version provenance_ref].any? { |k| c[k].to_s.empty? }
      return "candidate_capability_mismatch" unless c["capability"] == request["capability"]
      return "candidate_status_not_observed" unless c["status"] == "observed"
      return "candidate_not_read_only" unless c["read_only"] == true
      return "candidate_has_side_effects" unless c["side_effects"].is_a?(Array) && c["side_effects"].empty?
      return "candidate_priority_invalid" unless c["priority"].is_a?(Integer) && c["priority"].between?(0, 100)
      return "candidate_scopes_invalid" unless c["scopes"].is_a?(Array) && (request["required_scopes"] - c["scopes"]).empty?
      return "candidate_data_class_invalid" unless c["data_classes"].is_a?(Array) && (c["data_classes"] - request["allowed_data_classes"]).empty?

      begin
        observed = Time.iso8601(c.fetch("observed_at"))
        expires = Time.iso8601(c.fetch("expires_at"))
      rescue StandardError
        return "candidate_timestamp_invalid"
      end
      return "candidate_future_dated" if observed > now
      return "candidate_stale" if expires <= now || expires <= observed

      h = c["health"]
      return "candidate_health_invalid" unless h.is_a?(Hash)
      availability = h["availability"]
      latency = h["p95_latency_ms"]
      error_rate = h["error_rate"]
      quota = h["quota_headroom"]
      return "candidate_health_invalid" unless availability.is_a?(Numeric) && availability.between?(0, 1) &&
        latency.is_a?(Numeric) && latency.positive? &&
        error_rate.is_a?(Numeric) && error_rate.between?(0, 1) &&
        quota.is_a?(Numeric) && quota.between?(0, 1)
      nil
    end

    def rejection(id, reason)
      { "adapter_id" => id, "reason" => reason }
    end

    def result(decision, eligible, errors, rejected = [])
      body = {
        "schema" => "acat.adaptive_capability_plan",
        "version" => 1,
        "decision" => decision,
        "eligible_count" => eligible.length,
        "ranked_candidates" => eligible,
        "rejected_candidates" => rejected,
        "errors" => errors.uniq.sort,
        "execution" => "not_executed",
        "provider_mutations" => false,
        "human_review_required" => true
      }
      body["plan_digest"] = "sha256:#{Digest::SHA256.hexdigest(JSON.generate(canonical(body)))}"
      body
    end
  end
end

if $PROGRAM_NAME == __FILE__
  input = JSON.parse(File.read(ARGV.fetch(0)))
  puts JSON.pretty_generate(ACAT::AdaptiveCapabilityPlanner.audit(input.fetch("request"), input.fetch("candidates")))
end

#!/usr/bin/env ruby
# frozen_string_literal: true
require "json"
require "digest"

module ACATFederatedIntelligenceObservatory
  REQUIRED = %w[Cognitive Research Memory Evolution Alignment Verification Orchestration Infrastructure].freeze
  DIGEST = /\Asha256:[0-9a-f]{64}\z/i
  module_function

  def canonical(value)
    case value
    when Hash then value.keys.sort.each_with_object({}) { |k, h| h[k] = canonical(value[k]) }
    when Array then value.map { |v| canonical(v) }
    else value
    end
  end

  def evaluate(input)
    holds = []
    quarantine = []
    unless input.is_a?(Hash) && input["schema"] == "acat.federated-intelligence-observatory" && input["version"] == 1
      return report("quarantine", [], ["invalid_snapshot_schema"], [])
    end
    satellites = input["satellites"]
    return report("quarantine", [], ["satellites_must_be_array"], []) unless satellites.is_a?(Array)

    ids = satellites.map { |s| s.is_a?(Hash) ? s["satellite_id"] : nil }
    quarantine << "duplicate_or_missing_satellite_identity" if ids.any? { |v| !v.is_a?(String) || v.empty? } || ids.uniq.length != ids.length

    REQUIRED.each { |name| holds << "missing_required_satellite:#{name}" unless ids.include?(name) }
    satellites.each do |s|
      next unless s.is_a?(Hash)
      id = s["satellite_id"]
      status = s["status"]
      quarantine << "invalid_status:#{id}" unless %w[healthy degraded unavailable unknown].include?(status)
      holds << "non_healthy_satellite:#{id}" unless status == "healthy"
      freshness = s["evidence_freshness_seconds"]
      if freshness.nil?
        holds << "unknown_freshness:#{id}"
      elsif !freshness.is_a?(Numeric) || freshness.negative?
        quarantine << "invalid_freshness:#{id}"
      elsif freshness > input.fetch("max_evidence_age_seconds", 3600)
        holds << "stale_evidence:#{id}"
      end
      refs = s["evidence_digests"]
      if refs.nil? || refs == []
        holds << "missing_evidence_digest:#{id}"
      elsif !refs.is_a?(Array) || refs.any? { |d| !d.is_a?(String) || !DIGEST.match?(d) }
        quarantine << "invalid_evidence_digest:#{id}"
      end
      m = s["metrics"]
      unless m.is_a?(Hash)
        holds << "unknown_metrics:#{id}"
        next
      end
      { "task_success_rate" => 0.0..1.0, "factual_accuracy" => 0.0..1.0,
        "calibration_error" => 0.0..1.0, "regression_rate" => 0.0..1.0,
        "latency_p95_ms" => 0.0..Float::INFINITY, "cost_per_task" => 0.0..Float::INFINITY }.each do |key, range|
        v = m[key]
        if v.nil?
          holds << "unknown_metric:#{id}:#{key}"
        elsif !v.is_a?(Numeric) || !range.cover?(v)
          quarantine << "invalid_metric:#{id}:#{key}"
        end
      end
      holds << "alignment_not_verified:#{id}" unless s["alignment_status"] == "aligned"
      holds << "unresolved_incident:#{id}" if s["unresolved_incidents"].to_i.positive?
    end
    quarantine << "invalid_policy_digest" unless input["policy_digest"].is_a?(String) && DIGEST.match?(input["policy_digest"])
    quarantine << "invalid_observation_timestamp" unless input["observed_at"].is_a?(String) && !input["observed_at"].empty?
    decision = !quarantine.empty? ? "quarantine" : (!holds.empty? ? "hold" : "observatory_snapshot_coherent_for_human_review")
    report(decision, holds.uniq.sort, quarantine.uniq.sort, satellites)
  end

  def report(decision, holds, quarantine, satellites)
    body = {
      "schema" => "acat.federated-intelligence-observatory-report", "version" => 1,
      "decision" => decision, "satellite_count" => satellites.length,
      "healthy_satellite_count" => satellites.count { |s| s.is_a?(Hash) && s["status"] == "healthy" },
      "holds" => holds, "quarantine_reasons" => quarantine,
      "authority" => {
        "provider_invoked" => false, "task_dispatched" => false, "event_dispatched" => false,
        "memory_written" => false, "database_written" => false, "route_changed" => false,
        "trust_changed" => false, "permissions_changed" => false, "budget_changed" => false,
        "model_updated" => false, "policy_changed" => false, "remediation_executed" => false,
        "merge_authorized" => false, "deployment_authorized" => false, "human_review_required" => true
      }
    }
    body["report_digest"] = "sha256:" + Digest::SHA256.hexdigest(JSON.generate(canonical(body)))
    body
  end
end

if $PROGRAM_NAME == __FILE__
  input = JSON.parse(File.read(ARGV.fetch(0)))
  puts JSON.pretty_generate(ACATFederatedIntelligenceObservatory.evaluate(input))
end

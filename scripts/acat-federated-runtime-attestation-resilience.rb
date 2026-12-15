#!/usr/bin/env ruby
# frozen_string_literal: true
require "json"
require "digest"
require "time"

module ACAT
  module FederatedRuntimeAttestationResilience
    module_function

    DIGEST = /\\Asha256:[0-9a-f]{64}\\z/
    ID = /\\A[a-zA-Z0-9][a-zA-Z0-9._:-]{0,127}\\z/
    STATES = %w[closed open half_open].freeze
    MAX_SATELLITES = 64
    MAX_ROUTES = 256
    MAX_RECOVERY = 256

    def canonical(value)
      case value
      when Hash then value.keys.sort.each_with_object({}) { |key, out| out[key] = canonical(value[key]) }
      when Array then value.map { |item| canonical(item) }
      else value
      end
    end

    def digest(value)
      "sha256:#{Digest::SHA256.hexdigest(JSON.generate(canonical(value)))}"
    end

    def valid_digest?(value)
      value.is_a?(String) && value.match?(DIGEST)
    end

    def valid_id?(value)
      value.is_a?(String) && value.match?(ID)
    end

    def parse_time(value)
      Time.iso8601(value.to_s)
    rescue ArgumentError, TypeError
      nil
    end

    def evaluate(input)
      return build_report("quarantine", nil, [], ["input_not_object"], ["input_not_object"], {}) unless input.is_a?(Hash)

      reasons = []
      quarantine = []
      now = parse_time(input["evaluation_time"])
      reasons << "evaluation_time_invalid" unless now
      policy = input["policy"].is_a?(Hash) ? input["policy"] : {}
      max_age = policy["max_heartbeat_age_seconds"]
      reasons << "heartbeat_age_policy_invalid" unless max_age.is_a?(Integer) && max_age.between?(1, 86_400)
      satellites = input["satellites"].is_a?(Array) ? input["satellites"] : []
      routes = input["route_observations"].is_a?(Array) ? input["route_observations"] : []
      recovery = input["recovery_observations"].is_a?(Array) ? input["recovery_observations"] : []
      reasons << "satellites_missing_or_excessive" unless satellites.any? && satellites.length <= MAX_SATELLITES
      reasons << "routes_excessive" if routes.length > MAX_ROUTES
      reasons << "recovery_observations_excessive" if recovery.length > MAX_RECOVERY

      seen = {}
      satellite_reports = []
      satellites.first(MAX_SATELLITES).each_with_index do |sat, index|
        unless sat.is_a?(Hash)
          quarantine << "satellite_not_object:#{index}"
          next
        end
        id = sat["satellite_id"]
        unless valid_id?(id) && !seen[id]
          quarantine << "satellite_identity_invalid_or_duplicate:#{index}"
          next
        end
        seen[id] = true
        reasons << "satellite_attestation_digest_invalid:#{id}" unless valid_digest?(sat["attestation_digest"])
        reasons << "satellite_verifier_report_digest_invalid:#{id}" unless valid_digest?(sat["verifier_report_digest"])
        reasons << "satellite_verifier_not_independent_or_passed:#{id}" unless sat["independent_verifier"] == true && sat["verification_decision"] == "pass"
        reasons << "satellite_issuer_missing:#{id}" if sat["issuer"].to_s.empty?

        heartbeat = parse_time(sat["heartbeat_at"])
        age = now && heartbeat ? (now - heartbeat).to_i : nil
        reasons << "satellite_heartbeat_invalid:#{id}" unless heartbeat && now
        reasons << "satellite_heartbeat_from_future:#{id}" if age && age.negative?
        reasons << "satellite_heartbeat_stale:#{id}" if age && max_age.is_a?(Integer) && age > max_age

        expected = sat["expected_capabilities"].is_a?(Array) ? sat["expected_capabilities"] : []
        observed = sat["observed_capabilities"].is_a?(Array) ? sat["observed_capabilities"] : []
        if expected.empty? || expected.any? { |cap| !valid_id?(cap) } || observed.any? { |cap| !valid_id?(cap) }
          reasons << "capability_manifest_invalid:#{id}"
        end
        unexpected = observed - expected
        missing = expected - observed
        quarantine << "undeclared_capability_observed:#{id}" unless unexpected.empty?
        reasons << "expected_capability_missing:#{id}" unless missing.empty?
        status = sat["health_status"]
        reasons << "satellite_health_status_invalid:#{id}" unless %w[healthy degraded unavailable].include?(status)
        quarantine << "satellite_reports_unavailable:#{id}" if status == "unavailable"
        reasons << "satellite_health_degraded:#{id}" if status == "degraded"
        satellite_reports << {
          "satellite_id" => id, "heartbeat_age_seconds" => age,
          "health_status" => status, "missing_capabilities" => missing.sort,
          "unexpected_capabilities" => unexpected.sort,
          "attestation_digest" => sat["attestation_digest"],
          "verifier_report_digest" => sat["verifier_report_digest"]
        }
      end

      route_reports = []
      routes.first(MAX_ROUTES).each_with_index do |route, index|
        unless route.is_a?(Hash)
          quarantine << "route_observation_not_object:#{index}"
          next
        end
        id = route["route_id"]
        target = route["selected_satellite_id"]
        reasons << "route_identity_invalid:#{index}" unless valid_id?(id) && valid_id?(target)
        reasons << "route_target_not_attested:#{id}" unless seen[target]
        reasons << "route_proposal_digest_invalid:#{id}" unless valid_digest?(route["proposal_digest"])
        expected = route["expected_outcome"]
        actual = route["actual_outcome"]
        unless %w[success degraded failure timeout cancelled].include?(expected) &&
               %w[success degraded failure timeout cancelled].include?(actual)
          reasons << "route_outcome_invalid:#{id}"
        end
        quarantine << "route_outcome_security_violation:#{id}" if route["security_violation"] == true
        reasons << "route_outcome_drift:#{id}" if expected && actual && expected != actual
        latency = route["latency_ms"]
        ceiling = route["latency_ceiling_ms"]
        reasons << "route_latency_invalid:#{id}" unless latency.is_a?(Integer) && latency >= 0 && ceiling.is_a?(Integer) && ceiling.positive?
        reasons << "route_latency_ceiling_exceeded:#{id}" if latency.is_a?(Integer) && ceiling.is_a?(Integer) && latency > ceiling
        route_reports << { "route_id" => id, "selected_satellite_id" => target,
          "expected_outcome" => expected, "actual_outcome" => actual,
          "latency_ms" => latency, "latency_ceiling_ms" => ceiling }
      end

      recovery_reports = []
      recovery.first(MAX_RECOVERY).each_with_index do |item, index|
        unless item.is_a?(Hash)
          quarantine << "recovery_observation_not_object:#{index}"
          next
        end
        id = item["satellite_id"]
        state = item["circuit_breaker_state"]
        reasons << "recovery_satellite_not_attested:#{id}" unless seen[id]
        reasons << "circuit_breaker_state_invalid:#{id}" unless STATES.include?(state)
        probes = item["successful_probes"]
        required = item["required_successful_probes"]
        reasons << "recovery_probe_count_invalid:#{id}" unless probes.is_a?(Integer) && probes >= 0 && required.is_a?(Integer) && required.between?(1, 20)
        reasons << "half_open_recovery_threshold_not_met:#{id}" if state == "half_open" && probes.is_a?(Integer) && required.is_a?(Integer) && probes < required
        reasons << "open_breaker_has_successful_probe_claim:#{id}" if state == "open" && probes.is_a?(Integer) && probes.positive?
        quarantine << "recovery_security_violation:#{id}" if item["security_violation"] == true
        recovery_reports << { "satellite_id" => id, "circuit_breaker_state" => state,
          "successful_probes" => probes, "required_successful_probes" => required }
      end

      metrics = {
        "satellites_seen" => satellite_reports.length,
        "healthy_satellites" => satellite_reports.count { |item| item["health_status"] == "healthy" },
        "routes_seen" => route_reports.length,
        "route_outcome_mismatches" => route_reports.count { |item| item["expected_outcome"] != item["actual_outcome"] },
        "recovery_observations_seen" => recovery_reports.length
      }
      decision = if quarantine.any?
        "quarantine"
      elsif reasons.any?
        "hold"
      else
        "runtime_attestation_resilience_coherent_for_human_review"
      end
      build_report(decision, now&.utc&.iso8601, satellite_reports, reasons, quarantine,
        metrics.merge("routes" => route_reports, "recovery" => recovery_reports))
    rescue StandardError => error
      build_report("quarantine", nil, [], ["evaluation_error:#{error.class.name}"], ["malformed_input"], {})
    end

    def build_report(decision, evaluated_at, satellites, reasons, quarantine, metrics)
      report = {
        "schema" => "acat.federated-runtime-attestation-resilience-report",
        "version" => 1, "decision" => decision, "evaluated_at" => evaluated_at,
        "satellites" => satellites, "reasons" => reasons.uniq.sort,
        "quarantine_reasons" => quarantine.uniq.sort, "metrics" => metrics,
        "authority" => { "task_dispatched" => false, "provider_invoked" => false,
          "event_dispatched" => false, "credentials_accessed" => false,
          "memory_written" => false, "database_written" => false,
          "route_changed" => false, "circuit_breaker_changed" => false,
          "trust_changed" => false, "permissions_changed" => false,
          "budget_changed" => false, "production_mutation" => false,
          "execution_authorized" => false, "human_review_required" => true },
        "limitations" => ["offline evidence reconciliation only",
          "attestation and verifier digests are references and are not cryptographically reverified here",
          "heartbeat, isolation and health claims are not independently probed",
          "route observations are supplied evidence and do not prove causality",
          "circuit-breaker state is observed only and is never mutated"]
      }
      report["report_digest"] = digest(report)
      report
    end
  end
end

if $PROGRAM_NAME == __FILE__
  input = JSON.parse(File.read(ARGV.fetch(0)))
  puts JSON.pretty_generate(ACAT::FederatedRuntimeAttestationResilience.evaluate(input))
end

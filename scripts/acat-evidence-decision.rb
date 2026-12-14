#!/usr/bin/env ruby
# frozen_string_literal: true

# Offline, read-only evaluator for ACAT 3A.15 snapshots and 3A.16 event envelopes.
# It produces recommendations only; it has no network, credential or action path.

require "json"
require "digest"
require "time"

module ACAT
  module EvidenceDecision
    SCHEMA = "acat.evidence_decision_report"
    VERSION = 1
    MAX_EVIDENCE = 100
    MAX_EVENTS = 200
    DEFAULT_MAX_AGE_HOURS = 72
    EXPECTED_RESOURCES = {
      "github" => %w[pull_request workflow_runs],
      "cloudflare" => %w[pages_projects pages_deployments worker_scripts],
      "supabase" => %w[project schema edge_functions migrations]
    }.freeze
    FAILURE_STATES = %w[failure timed_out cancelled action_required startup_failure error inactive].freeze
    EVENT_KINDS = %w[workflow_run check_run deployment_status workflow_dispatch].freeze
    REPOSITORY_PATTERN = /\A[A-Za-z0-9_.-]+\/[A-Za-z0-9_.-]+\z/

    class ContractError < StandardError; end
    module_function

    def parse_time(value, field, evaluated_at)
      parsed = Time.iso8601(value.to_s).utc
      raise ContractError, "#{field} is in the future" if parsed > evaluated_at
      parsed
    rescue ArgumentError
      raise ContractError, "#{field} must be ISO-8601"
    end

    def digest(value)
      Digest::SHA256.hexdigest(canonical(value))
    end

    def canonical(value)
      case value
      when Hash
        "{" + value.keys.sort.map { |key| JSON.generate(key) + ":" + canonical(value[key]) }.join(",") + "}"
      when Array
        "[" + value.map { |item| canonical(item) }.join(",") + "]"
      else
        JSON.generate(value)
      end
    end
    private_class_method :canonical

    def evaluate(input)
      raise ContractError, "input must be an object" unless input.is_a?(Hash)
      evaluated_at = begin
        Time.iso8601(input.fetch("evaluated_at").to_s).utc
      rescue KeyError, ArgumentError
        raise ContractError, "evaluated_at must be ISO-8601"
      end

      expected_repository = input["expected_repository"]
      unless expected_repository.is_a?(String) && expected_repository.match?(REPOSITORY_PATTERN)
        raise ContractError, "expected_repository is required and must be owner/repository"
      end
      max_age_hours = Integer(input.fetch("max_age_hours", DEFAULT_MAX_AGE_HOURS))
      raise ContractError, "max_age_hours must be between 1 and 720" unless (1..720).cover?(max_age_hours)
      max_age_seconds = max_age_hours * 3600

      snapshot = input["snapshot"]
      raise ContractError, "snapshot must be an object" unless snapshot.is_a?(Hash)
      raise ContractError, "unsupported snapshot schema" unless snapshot["schema"] == "acat.evidence_federation_snapshot" && snapshot["version"] == 1
      snapshot_id = snapshot["snapshot_id"]
      unless snapshot_id.is_a?(String) && snapshot_id.match?(/\Asha256:[a-f0-9]{64}\z/)
        raise ContractError, "snapshot_id must be a SHA-256 identifier"
      end
      snapshot_generated_at = parse_time(snapshot["generated_at"], "snapshot.generated_at", evaluated_at)

      evidence = snapshot["evidence"]
      raise ContractError, "snapshot evidence must be an array" unless evidence.is_a?(Array)
      raise ContractError, "too many evidence records" if evidence.length > MAX_EVIDENCE

      providers = snapshot["providers"]
      raise ContractError, "snapshot providers must be an array" unless providers.is_a?(Array)
      raise ContractError, "snapshot providers must be unique" unless providers.uniq == providers
      observed = {}
      stale = []
      evidence.each do |item|
        raise ContractError, "evidence item must be an object" unless item.is_a?(Hash)
        provider = item["provider"]
        resource = item["resource"]
        unless EXPECTED_RESOURCES.key?(provider) && EXPECTED_RESOURCES.fetch(provider).include?(resource)
          raise ContractError, "unsupported evidence source #{provider}/#{resource}"
        end
        key = [provider, resource]
        raise ContractError, "duplicate evidence source #{provider}/#{resource}" if observed[key]
        observed[key] = true
        timestamp = parse_time(item["observed_at"], "#{provider}/#{resource}.observed_at", snapshot_generated_at)
        age = (evaluated_at - timestamp).to_i
        stale << { "provider" => provider, "resource" => resource, "age_seconds" => age } if age > max_age_seconds
      end

      observed_providers = observed.keys.map(&:first).uniq.sort
      raise ContractError, "snapshot provider list does not match evidence" unless providers == observed_providers
      snapshot_identity = {
        "schema" => snapshot["schema"],
        "version" => snapshot["version"],
        "generated_at" => snapshot_generated_at.iso8601,
        "providers" => providers,
        "evidence" => evidence
      }
      expected_snapshot_id = "sha256:#{digest(snapshot_identity)}"
      raise ContractError, "snapshot digest mismatch" unless snapshot_id == expected_snapshot_id

      expected = EXPECTED_RESOURCES
      coverage = {}
      missing_total = 0
      expected.each do |provider, resources|
        present = resources.select { |resource| observed[[provider, resource]] }
        missing = resources - present
        missing_total += missing.length
        coverage[provider] = {
          "expected_resources" => resources,
          "observed_resources" => present,
          "missing_resources" => missing,
          "status" => missing.empty? ? "complete" : "partial"
        }
      end

      events = input.fetch("events", [])
      raise ContractError, "events must be an array" unless events.is_a?(Array)
      raise ContractError, "too many events" if events.length > MAX_EVENTS
      seen_events = {}
      signals = []
      delivery_lags = []
      events.each do |event|
        raise ContractError, "event must be an object" unless event.is_a?(Hash)
        raise ContractError, "unsupported event schema" unless event["schema"] == "acat.event_observation"
        kind = event["kind"]
        raise ContractError, "unsupported event kind" unless EVENT_KINDS.include?(kind)
        raise ContractError, "event version must be 1" unless event["version"] == 1
        raise ContractError, "event_name and kind must match" unless event["event_name"] == kind
        event_id = event["event_id"]
        unless event_id.is_a?(String) && event_id.match?(/\Asha256:[a-f0-9]{64}\z/)
          raise ContractError, "event_id must be a SHA-256 identifier"
        end
        raise ContractError, "duplicate event_id" if seen_events[event_id]
        seen_events[event_id] = true
        event_identity = %w[schema version event_name repository kind source_id state facts].to_h { |key| [key, event[key]] }
        raise ContractError, "event digest mismatch" unless event_id == "sha256:#{digest(event_identity)}"
        event_repository = event["repository"]
        raise ContractError, "event repository is required" unless event_repository.is_a?(String)
        raise ContractError, "event repository mismatch" unless event_repository.casecmp?(expected_repository)
        raise ContractError, "event source_id is required" unless event["source_id"].is_a?(String) && !event["source_id"].empty?
        event_time = parse_time(event["observed_at"], "event.observed_at", evaluated_at)
        state = event["state"]
        raise ContractError, "event state must be a string" unless state.is_a?(String) && !state.empty?
        facts = event["facts"] || {}
        raise ContractError, "event facts must be an object" unless facts.is_a?(Hash)

        if facts["source_timestamp"]
          source_time = parse_time(facts["source_timestamp"], "event.source_timestamp", event_time)
          delivery_lags << (event_time - source_time).to_i
        end

        if FAILURE_STATES.include?(state)
          signals << {
            "event_id" => event_id,
            "kind" => kind,
            "state" => state,
            "recommendation" => "investigate_source_failure",
            "automatic_action" => false
          }
        end
      end

      recommendations = []
      unless missing_total.zero?
        recommendations << {
          "code" => "incomplete_source_coverage",
          "priority" => "high",
          "reason" => "One or more expected provider resources have no current evidence; absence is UNKNOWN.",
          "automatic_action" => false
        }
      end
      unless stale.empty?
        recommendations << {
          "code" => "refresh_stale_evidence",
          "priority" => "medium",
          "reason" => "One or more evidence records exceed the configured freshness window.",
          "automatic_action" => false
        }
      end
      unless signals.empty?
        recommendations << {
          "code" => "review_failed_event_signals",
          "priority" => "high",
          "reason" => "One or more allowlisted lifecycle events report a failure-like state.",
          "automatic_action" => false
        }
      end

      decision_status = if !signals.empty? || !stale.empty?
                          "action_required"
                        elsif !missing_total.zero? || evidence.empty?
                          "unknown"
                        else
                          "monitor"
                        end
      evidence_status = if !stale.empty?
                          "stale"
                        elsif !missing_total.zero? || evidence.empty?
                          "partial"
                        else
                          "fresh"
                        end

      identity = {
        "schema" => SCHEMA,
        "version" => VERSION,
        "evaluated_at" => evaluated_at.iso8601,
        "expected_repository" => expected_repository,
        "snapshot_id" => snapshot_id,
        "decision_status" => decision_status,
        "evidence_status" => evidence_status,
        "coverage" => coverage,
        "freshness" => {
          "max_age_hours" => max_age_hours,
          "stale_evidence" => stale,
          "delivery_lag_seconds" => delivery_lags
        },
        "event_summary" => {
          "event_count" => events.length,
          "failure_signal_count" => signals.length,
          "signals" => signals
        },
        "recommendations" => recommendations
      }
      identity.merge(
        "report_id" => "sha256:#{digest(identity)}",
        "execution" => {
          "network_access" => false,
          "credential_access" => false,
          "provider_actions" => false,
          "database_writes" => false,
          "production_mutations" => false,
          "human_review_required" => true
        }
      )
    rescue ArgumentError, TypeError => error
      raise ContractError, "invalid evaluator input: #{error.message}"
    end
  end
end

if $PROGRAM_NAME == __FILE__
  begin
    raw = $stdin.read
    raise ACAT::EvidenceDecision::ContractError, "input exceeds 2 MB" if raw.bytesize > 2_000_000
    puts JSON.pretty_generate(ACAT::EvidenceDecision.evaluate(JSON.parse(raw)))
  rescue JSON::ParserError => error
    warn "invalid evaluator JSON: #{error.message}"
    exit 2
  rescue ACAT::EvidenceDecision::ContractError => error
    warn "ACAT evidence decision: #{error.message}"
    exit 2
  end
end

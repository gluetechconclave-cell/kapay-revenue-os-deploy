#!/usr/bin/env ruby
# frozen_string_literal: true
require "json"
require "digest"
require "time"
require_relative "acat-evidence-decision"

module ACAT
  module ShadowEvaluation
    SCHEMA = "acat.shadow_evaluation_report"
    VERSION = 1
    MAX_INPUT_BYTES = 2_000_000
    MAX_ADJUDICATIONS = 500
    module_function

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

    def evaluate(input)
      raise EvidenceDecision::ContractError, "input must be an object" unless input.is_a?(Hash)
      evaluated_at = Time.iso8601(input.fetch("evaluated_at").to_s).utc
      common = {
        "evaluated_at" => evaluated_at.iso8601,
        "expected_repository" => input.fetch("expected_repository"),
        "snapshot" => input.fetch("snapshot"),
        "max_age_hours" => input.fetch("max_age_hours", EvidenceDecision::DEFAULT_MAX_AGE_HOURS)
      }
      events = input.fetch("events", [])
      raise EvidenceDecision::ContractError, "events must be an array" unless events.is_a?(Array)
      started = Process.clock_gettime(Process::CLOCK_MONOTONIC)
      baseline = EvidenceDecision.evaluate(common.merge("events" => []))
      enriched = EvidenceDecision.evaluate(common.merge("events" => events))
      elapsed_ms = ((Process.clock_gettime(Process::CLOCK_MONOTONIC) - started) * 1000).round(3)

      base_signals = baseline.dig("event_summary", "failure_signal_count")
      event_signals = enriched.dig("event_summary", "failure_signal_count")
      labels = input.fetch("adjudications", [])
      raise EvidenceDecision::ContractError, "adjudications must be an array" unless labels.is_a?(Array)
      raise EvidenceDecision::ContractError, "too many adjudications" if labels.length > MAX_ADJUDICATIONS
      metrics = nil
      unless labels.empty?
        event_ids = events.map { |event| event["event_id"] }
        seen = {}
        counts = { "true_positive" => 0, "false_positive" => 0, "false_negative" => 0, "true_negative" => 0 }
        labels.each do |label|
          raise EvidenceDecision::ContractError, "adjudication must be an object" unless label.is_a?(Hash)
          id = label["event_id"]
          actual = label["actual_failure"]
          unless event_ids.include?(id) && [true, false].include?(actual)
            raise EvidenceDecision::ContractError, "adjudication must reference an event and actual_failure boolean"
          end
          raise EvidenceDecision::ContractError, "duplicate adjudication" if seen[id]
          seen[id] = true
          predicted = enriched.dig("event_summary", "signals").any? { |signal| signal["event_id"] == id }
          key = if predicted && actual then "true_positive"
                elsif predicted then "false_positive"
                elsif actual then "false_negative"
                else "true_negative"
                end
          counts[key] += 1
        end
        tp, fp, fn = counts.values_at("true_positive", "false_positive", "false_negative")
        metrics = counts.merge(
          "sample_count" => labels.length,
          "precision" => (tp + fp).zero? ? nil : (tp.to_f / (tp + fp)).round(4),
          "recall" => (tp + fn).zero? ? nil : (tp.to_f / (tp + fn)).round(4)
        )
      end

      identity = {
        "schema" => SCHEMA, "version" => VERSION, "evaluated_at" => evaluated_at.iso8601,
        "expected_repository" => common["expected_repository"], "snapshot_id" => common["snapshot"]["snapshot_id"],
        "comparison" => {
          "baseline_decision_status" => baseline["decision_status"],
          "event_enriched_decision_status" => enriched["decision_status"],
          "decision_changed" => baseline["decision_status"] != enriched["decision_status"],
          "baseline_failure_signals" => base_signals,
          "event_enriched_failure_signals" => event_signals,
          "additional_failure_signals" => event_signals - base_signals
        },
        "calibration" => { "status" => metrics ? "adjudicated_sample" : "uncalibrated", "metrics" => metrics },
        "recommendations" => enriched["recommendations"],
        "governance" => {
          "mode" => "shadow_only", "automatic_action" => false, "provider_calls" => false,
          "database_writes" => false, "production_mutations" => false, "human_review_required" => true
        }
      }
      identity.merge(
        "report_id" => "sha256:#{Digest::SHA256.hexdigest(canonical(identity))}",
        "measurement" => { "evaluation_duration_ms" => elapsed_ms, "duration_is_deterministic" => false }
      )
    rescue KeyError, ArgumentError, TypeError => error
      raise EvidenceDecision::ContractError, "invalid shadow evaluation input: #{error.message}"
    end
  end
end

if $PROGRAM_NAME == __FILE__
  begin
    raw = $stdin.read
    raise ACAT::EvidenceDecision::ContractError, "input exceeds 2 MB" if raw.bytesize > ACAT::ShadowEvaluation::MAX_INPUT_BYTES
    puts JSON.pretty_generate(ACAT::ShadowEvaluation.evaluate(JSON.parse(raw)))
  rescue JSON::ParserError => error
    warn "invalid shadow evaluation JSON: #{error.message}"
    exit 2
  rescue ACAT::EvidenceDecision::ContractError => error
    warn "ACAT shadow evaluation: #{error.message}"
    exit 2
  end
end

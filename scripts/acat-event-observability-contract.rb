#!/usr/bin/env ruby
# frozen_string_literal: true
require "json"
require "digest"
require "time"

module ACAT
  module EventObservabilityContract
    module_function

    CLASSIFICATIONS = %w[public internal confidential].freeze
    METRICS = %w[availability latency_p50 latency_p95 error_rate retry_rate queue_age quota_headroom evidence_freshness].freeze

    def canonical(value)
      case value
      when Hash then value.keys.sort.to_h { |k| [k, canonical(value[k])] }
      when Array then value.map { |v| canonical(v) }
      else value
      end
    end

    def event(envelope, now:)
      errors = []
      return outcome("quarantine", ["event_not_object"], {}) unless envelope.is_a?(Hash)
      errors << "event_schema_invalid" unless envelope["schema"] == "acat.event_envelope" && envelope["version"] == 1
      %w[event_id correlation_id provider resource capability schema_version idempotency_key provenance_ref payload_ref].each do |key|
        errors << "#{key}_missing" if envelope[key].to_s.empty?
      end
      errors << "classification_invalid" unless CLASSIFICATIONS.include?(envelope["classification"])
      errors << "payload_digest_invalid" unless envelope["payload_digest"].to_s.match?(/\Asha256:[a-f0-9]{64}\z/)
      begin
        current = Time.iso8601(now)
        occurred = Time.iso8601(envelope.fetch("occurred_at"))
        expires = Time.iso8601(envelope.fetch("expires_at"))
        errors << "event_future_dated" if occurred > current
        errors << "event_expired" if expires <= current
        errors << "event_expiry_order_invalid" if expires <= occurred
      rescue StandardError
        errors << "event_timestamp_invalid"
      end
      errors.empty? ? outcome("valid_for_routing_review", [], envelope) : outcome("quarantine", errors, {})
    end

    def measurement(record, now:)
      errors = []
      return outcome("unknown", ["measurement_not_object"], {}) unless record.is_a?(Hash)
      errors << "measurement_schema_invalid" unless record["schema"] == "acat.observability_measurement" && record["version"] == 1
      %w[provider resource provenance_ref].each { |k| errors << "#{k}_missing" if record[k].to_s.empty? }
      metric = record["metric"]
      unit = record["unit"]
      value = record["value"]
      errors << "metric_invalid" unless METRICS.include?(metric)
      errors << "unit_invalid" unless %w[ratio milliseconds seconds].include?(unit)
      errors << "value_invalid" unless value.is_a?(Numeric) && value.finite? && value >= 0
      errors << "sample_count_invalid" unless record["sample_count"].is_a?(Integer) && record["sample_count"].positive?
      begin
        current = Time.iso8601(now)
        start_at = Time.iso8601(record.fetch("window_start"))
        end_at = Time.iso8601(record.fetch("window_end"))
        measured = Time.iso8601(record.fetch("measured_at"))
        expires = Time.iso8601(record.fetch("expires_at"))
        errors << "measurement_future_dated" if measured > current || end_at > current
        errors << "measurement_window_invalid" if end_at <= start_at
        errors << "measurement_stale" if expires <= current || expires <= measured
      rescue StandardError
        errors << "measurement_timestamp_invalid"
      end
      if value.is_a?(Numeric) && value.finite?
        ratio_metric = %w[availability error_rate retry_rate quota_headroom].include?(metric)
        errors << "measurement_range_invalid" if value < 0 || (ratio_metric && value > 1)
        errors << "measurement_unit_mismatch" if ratio_metric && unit != "ratio"
        errors << "measurement_unit_mismatch" if %w[latency_p50 latency_p95].include?(metric) && !%w[milliseconds seconds].include?(unit)
        errors << "measurement_unit_mismatch" if %w[queue_age evidence_freshness].include?(metric) && !%w[milliseconds seconds].include?(unit)
      end
      errors.empty? ? outcome("observed", [], record) : outcome("unknown", errors, {})
    end

    def outcome(status, errors, payload)
      body = {"status"=>status,"errors"=>errors.uniq.sort,"execution"=>"not_executed","provider_mutations"=>false,"normalized"=>payload}
      body["digest"] = "sha256:#{Digest::SHA256.hexdigest(JSON.generate(canonical(body)))}"
      body
    end
  end
end

if $PROGRAM_NAME == __FILE__
  input = JSON.parse(File.read(ARGV.fetch(0)))
  now = input.fetch("now")
  result = {
    "event" => ACAT::EventObservabilityContract.event(input["event"], now: now),
    "measurement" => ACAT::EventObservabilityContract.measurement(input["measurement"], now: now)
  }
  puts JSON.pretty_generate(result)
end

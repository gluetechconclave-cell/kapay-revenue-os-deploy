#!/usr/bin/env ruby
# frozen_string_literal: true
require "json"
require "digest"

module ACATPersistentMarketDataRuntime
  module_function

  def canonical(v)
    case v
    when Hash then v.keys.sort.each_with_object({}) { |k,h| h[k] = canonical(v[k]) }
    when Array then v.map { |x| canonical(x) }
    else v
    end
  end

  def digest(v)
    "sha256:" + Digest::SHA256.hexdigest(JSON.generate(canonical(v)))
  end

  def report(decision, reasons, body = {})
    out = {
      "schema" => "acat.persistent-market-data-runtime-report",
      "version" => 1,
      "decision" => decision,
      "reasons" => reasons.uniq.sort,
      "authority" => {
        "public_market_data_only" => true,
        "account_stream" => false,
        "credentials_required" => false,
        "order_api" => false,
        "orders_created" => false,
        "live_enabled" => false,
        "paper_shadow_review_only" => true
      }
    }.merge(body)
    out["report_digest"] = digest(out)
    out
  end

  def evaluate(input)
    unless input.is_a?(Hash) && input["schema"] == "acat.persistent-market-data-runtime" && input["version"] == 1
      return report("quarantine", ["invalid_schema_or_version"])
    end
    required = %w[venue symbol source_id initial_sequence final_sequence events reconnects max_buffer heartbeat_timeout_ms]
    return report("quarantine", ["missing_fields"]) unless (required - input.keys).empty?
    return report("quarantine", ["unsupported_venue"]) unless input["venue"] == "binance"
    %w[symbol source_id].each do |key|
      return report("quarantine", ["invalid_#{key}"]) unless input[key].is_a?(String) && !input[key].strip.empty?
    end
    %w[initial_sequence final_sequence max_buffer heartbeat_timeout_ms evaluation_time_ms].each do |key|
      return report("quarantine", ["invalid_#{key}"]) unless input[key].is_a?(Integer) && input[key] > 0
    end
    return report("quarantine", ["invalid_sequence_range"]) if input["final_sequence"] < input["initial_sequence"]
    return report("quarantine", ["invalid_events"]) unless input["events"].is_a?(Array) && !input["events"].empty?
    return report("quarantine", ["buffer_limit_exceeded"]) if input["events"].length > input["max_buffer"]
    return report("quarantine", ["invalid_reconnects"]) unless input["reconnects"].is_a?(Array)

    errors = []
    holds = []
    seen_ids = {}
    seen_seq = {}
    last_seq = nil
    last_heartbeat = nil
    accepted = []

    input["events"].each do |event|
      unless event.is_a?(Hash) && %w[event_id sequence event_time_ms captured_at_ms event_type payload_digest].all? { |k| event.key?(k) }
        errors << "malformed_event"
        next
      end
      errors << "invalid_event_id" unless event["event_id"].is_a?(String) && !event["event_id"].empty?
      errors << "invalid_sequence" unless event["sequence"].is_a?(Integer) && event["sequence"] > 0
      errors << "invalid_event_time" unless event["event_time_ms"].is_a?(Integer) && event["event_time_ms"] > 0
      errors << "invalid_capture_time" unless event["captured_at_ms"].is_a?(Integer) && event["captured_at_ms"] > 0
      errors << "invalid_event_type" unless %w[book_ticker depth_update trade heartbeat].include?(event["event_type"])
      errors << "invalid_payload_digest" unless event["payload_digest"].is_a?(String) && event["payload_digest"].match?(/\Asha256:[0-9a-f]{64}\z/)
      errors << "duplicate_event_id" if seen_ids[event["event_id"]]
      seen_ids[event["event_id"]] = true
      errors << "duplicate_sequence" if seen_seq[event["sequence"]]
      seen_seq[event["sequence"]] = true
      errors << "capture_before_event" if event["captured_at_ms"].is_a?(Integer) && event["event_time_ms"].is_a?(Integer) && event["captured_at_ms"] < event["event_time_ms"]
      if last_seq && event["sequence"].is_a?(Integer)
        errors << "out_of_order_sequence" if event["sequence"] <= last_seq
        holds << "sequence_gap" if event["sequence"] > last_seq + 1
      end
      last_seq = event["sequence"] if event["sequence"].is_a?(Integer)
      last_heartbeat = event["captured_at_ms"] if event["event_type"] == "heartbeat" && event["captured_at_ms"].is_a?(Integer)
      accepted << event
    end

    latest_capture = accepted.filter_map { |event| event["captured_at_ms"] if event["captured_at_ms"].is_a?(Integer) }.max
    errors << "evaluation_before_latest_capture" if latest_capture && input["evaluation_time_ms"] < latest_capture

    unless accepted.empty?
      errors << "sequence_outside_declared_range" if accepted.first["sequence"] < input["initial_sequence"] || accepted.last["sequence"] > input["final_sequence"]
      holds << "sequence_range_incomplete" if accepted.first["sequence"] > input["initial_sequence"] || accepted.last["sequence"] < input["final_sequence"]
    end
    holds << "heartbeat_missing" unless last_heartbeat
    holds << "heartbeat_timeout" if last_heartbeat && input["evaluation_time_ms"] - last_heartbeat > input["heartbeat_timeout_ms"]

    input["reconnects"].each do |r|
      unless r.is_a?(Hash) && %w[attempted_from_sequence recovered_through_sequence backfill_complete].all? { |k| r.key?(k) }
        errors << "malformed_reconnect_record"
        next
      end
      unless r["attempted_from_sequence"].is_a?(Integer) && r["recovered_through_sequence"].is_a?(Integer) && r["backfill_complete"] == true
        holds << "reconnect_backfill_incomplete"
        next
      end
      holds << "reconnect_range_uncovered" if r["recovered_through_sequence"] < r["attempted_from_sequence"]
    end

    return report("quarantine", errors) unless errors.empty?
    return report("hold", holds, { "accepted_event_count" => accepted.length }) unless holds.empty?

    ordered = accepted.sort_by { |e| [e["event_time_ms"], e["sequence"], e["event_id"]] }
    report("stream_ready_for_paper_shadow_review", [], {
      "accepted_event_count" => ordered.length,
      "first_sequence" => ordered.first["sequence"],
      "last_sequence" => ordered.last["sequence"],
      "event_digest" => digest(ordered),
      "reconnect_count" => input["reconnects"].length,
      "buffer_capacity" => input["max_buffer"]
    })
  end
end

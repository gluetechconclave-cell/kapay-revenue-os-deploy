#!/usr/bin/env ruby
# frozen_string_literal: true
require "json"
require "digest"

module ACATPaperJournalCheckpointRecovery
  module_function

  def canonical(value)
    case value
    when Hash
      value.keys.sort.each_with_object({}) { |key, out| out[key] = canonical(value[key]) }
    when Array
      value.map { |item| canonical(item) }
    else
      value
    end
  end

  def digest(value)
    "sha256:" + Digest::SHA256.hexdigest(JSON.generate(canonical(value)))
  end

  def checkpoint_body(stream_id, last_sequence, event_count, chain_digest)
    {
      "schema" => "acat.paper-journal-checkpoint",
      "version" => 1,
      "stream_id" => stream_id,
      "last_sequence" => last_sequence,
      "event_count" => event_count,
      "chain_digest" => chain_digest
    }
  end

  def seal_checkpoint(body)
    body.merge("checkpoint_digest" => digest(body))
  end

  def report(decision, reasons, body = {})
    out = {
      "schema" => "acat.paper-journal-recovery-report",
      "version" => 1,
      "decision" => decision,
      "reasons" => reasons.uniq.sort,
      "authority" => {
        "public_market_data_only" => true,
        "exchange_connected" => false,
        "account_stream_connected" => false,
        "credentials_accessed" => false,
        "order_api_connected" => false,
        "real_order_created" => false,
        "real_order_cancelled" => false,
        "funds_transferred" => false,
        "portfolio_written" => false,
        "database_written" => false,
        "live_mode_enabled" => false,
        "human_review_required" => true
      }
    }.merge(body)
    out["report_digest"] = digest(out)
    out
  end

  def evaluate(input)
    unless input.is_a?(Hash) &&
           input["schema"] == "acat.paper-journal-recovery-request" &&
           input["version"] == 1
      return report("quarantine", ["invalid_schema_or_version"])
    end

    stream_id = input["stream_id"]
    events = input["events"]
    unless stream_id.is_a?(String) && !stream_id.strip.empty? &&
           events.is_a?(Array) && !events.empty? && events.length <= 5_000
      return report("quarantine", ["invalid_stream_or_event_collection"])
    end

    chain = digest("domain:acat-paper-journal-v1:stream:#{stream_id}")
    accepted = []
    event_ids = {}
    sequences = {}
    reasons = []
    previous_sequence = 0
    previous_event_time = 0
    replay_duplicates = 0

    events.each_with_index do |event, index|
      required = %w[event_id sequence event_time_ms payload payload_digest]
      unless event.is_a?(Hash) && required.all? { |key| event.key?(key) }
        reasons << "malformed_event_#{index}"
        next
      end

      unless event["event_id"].is_a?(String) && !event["event_id"].strip.empty? &&
             event["sequence"].is_a?(Integer) && event["sequence"].positive? &&
             event["event_time_ms"].is_a?(Integer) && event["event_time_ms"].positive? &&
             event["payload"].is_a?(Hash) &&
             event["payload_digest"].is_a?(String) &&
             event["payload_digest"].match?(/\Asha256:[0-9a-f]{64}\z/)
        reasons << "invalid_event_fields_#{index}"
        next
      end

      unless event["payload_digest"] == digest(event["payload"])
        reasons << "payload_digest_mismatch_#{index}"
        next
      end

      event_digest = digest(event)
      if event_ids.key?(event["event_id"])
        if event_ids[event["event_id"]] == event_digest
          replay_duplicates += 1
          next
        end
        reasons << "event_id_collision"
        next
      end

      if sequences.key?(event["sequence"])
        reasons << "sequence_collision"
        next
      end

      if event["sequence"] != previous_sequence + 1
        reasons << (event["sequence"] > previous_sequence + 1 ? "sequence_gap" : "non_monotonic_sequence")
      end
      if event["event_time_ms"] <= previous_event_time
        reasons << "non_monotonic_event_time"
      end

      event_ids[event["event_id"]] = event_digest
      sequences[event["sequence"]] = event_digest
      previous_sequence = event["sequence"]
      previous_event_time = event["event_time_ms"]
      chain = digest({
        "previous_chain_digest" => chain,
        "event_digest" => event_digest,
        "sequence" => event["sequence"]
      })
      accepted << {
        "event_id" => event["event_id"],
        "sequence" => event["sequence"],
        "event_time_ms" => event["event_time_ms"],
        "event_digest" => event_digest,
        "chain_digest" => chain
      }
    end

    quarantine_reasons = reasons.select do |reason|
      reason.start_with?("malformed_", "invalid_", "payload_digest_", "event_id_collision",
                         "sequence_collision", "non_monotonic_")
    end
    return report("quarantine", reasons) unless quarantine_reasons.empty?
    return report("hold", reasons, {
      "accepted_event_count" => accepted.length,
      "replay_duplicate_count" => replay_duplicates,
      "checkpoint" => nil
    }) unless reasons.empty?

    checkpoint = seal_checkpoint(checkpoint_body(stream_id, previous_sequence, accepted.length, chain))
    supplied = input["checkpoint"]
    if !supplied.nil?
      unless supplied.is_a?(Hash) && supplied["checkpoint_digest"] == digest(supplied.reject { |key, _| key == "checkpoint_digest" }) &&
             supplied == checkpoint
        return report("quarantine", ["checkpoint_mismatch_or_digest_invalid"])
      end
    end

    report("paper_journal_replay_ready_for_human_review", [], {
      "stream_id" => stream_id,
      "accepted_event_count" => accepted.length,
      "replay_duplicate_count" => replay_duplicates,
      "first_sequence" => accepted.first && accepted.first["sequence"],
      "last_sequence" => accepted.last && accepted.last["sequence"],
      "event_chain_digest" => chain,
      "checkpoint" => checkpoint,
      "journal_entries" => accepted,
      "checkpoint_verified" => !supplied.nil?
    })
  end
end

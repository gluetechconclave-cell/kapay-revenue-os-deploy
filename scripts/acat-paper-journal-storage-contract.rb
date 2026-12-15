# frozen_string_literal: true
require "json"
require "thread"
require_relative "acat-paper-journal-checkpoint-recovery"

module ACATPaperJournalStorageContract
  module_function

  def response(decision, reasons = [], body = {})
    { "decision" => decision, "reasons" => reasons.uniq.sort }.merge(body)
  end

  class MemoryAdapter
    def initialize
      @streams = {}
      @mutex = Mutex.new
    end

    def append_batch(stream_id:, expected_checkpoint_digest:, events:, checkpoint:)
      return ACATPaperJournalStorageContract.response("quarantine", ["invalid_stream_or_batch"]) unless
        stream_id.is_a?(String) && !stream_id.strip.empty? && events.is_a?(Array) && !events.empty? && checkpoint.is_a?(Hash)

      @mutex.synchronize do
        state = @streams[stream_id] || { "events" => [], "checkpoint" => nil }
        known = state["events"].each_with_object({}) do |event, out|
          out[event["event_id"]] = ACATPaperJournalCheckpointRecovery.digest(event)
        end
        batch_ids = {}
        new_events = []
        duplicate_count = 0

        events.each do |event|
          unless event.is_a?(Hash) && event["event_id"].is_a?(String)
            return ACATPaperJournalStorageContract.response("quarantine", ["malformed_event"])
          end
          event_digest = ACATPaperJournalCheckpointRecovery.digest(event)
          event_id = event["event_id"]
          prior_digest = known[event_id] || batch_ids[event_id]
          if prior_digest
            return ACATPaperJournalStorageContract.response("quarantine", ["event_id_collision"]) unless prior_digest == event_digest
            duplicate_count += 1
          else
            batch_ids[event_id] = event_digest
            new_events << event
          end
        end

        if new_events.empty?
          return ACATPaperJournalStorageContract.response("idempotent_replay", [], {
            "checkpoint" => state["checkpoint"],
            "duplicate_count" => duplicate_count,
            "committed_event_count" => state["events"].length
          })
        end

        current_digest = state["checkpoint"] && state["checkpoint"]["checkpoint_digest"]
        unless expected_checkpoint_digest == current_digest
          return ACATPaperJournalStorageContract.response("conflict", ["checkpoint_compare_and_swap_failed"])
        end

        full_events = state["events"] + new_events
        replay = ACATPaperJournalCheckpointRecovery.evaluate({
          "schema" => "acat.paper-journal-recovery-request",
          "version" => 1,
          "stream_id" => stream_id,
          "events" => full_events,
          "checkpoint" => nil
        })
        unless replay["decision"] == "paper_journal_replay_ready_for_human_review"
          return ACATPaperJournalStorageContract.response(replay["decision"], replay["reasons"], {
            "committed_event_count" => state["events"].length
          })
        end

        unless checkpoint == replay["checkpoint"]
          return ACATPaperJournalStorageContract.response("quarantine", ["candidate_checkpoint_mismatch"])
        end

        # Single critical section: append and checkpoint become visible together.
        @streams[stream_id] = {
          "events" => full_events,
          "checkpoint" => replay["checkpoint"]
        }
        ACATPaperJournalStorageContract.response("committed", [], {
          "checkpoint" => replay["checkpoint"],
          "appended_event_count" => new_events.length,
          "duplicate_count" => duplicate_count,
          "committed_event_count" => full_events.length
        })
      end
    end

    def snapshot(stream_id)
      @mutex.synchronize do
        state = @streams[stream_id] || { "events" => [], "checkpoint" => nil }
        JSON.parse(JSON.generate(state))
      end
    end
  end
end

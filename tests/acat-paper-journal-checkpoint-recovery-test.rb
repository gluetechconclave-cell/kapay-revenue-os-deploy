# frozen_string_literal: true
require "minitest/autorun"
require "json"
require_relative "../scripts/acat-paper-journal-checkpoint-recovery"

class ACATPaperJournalCheckpointRecoveryTest < Minitest::Test
  E = ACATPaperJournalCheckpointRecovery

  def fixture
    JSON.parse(File.read(File.expand_path("fixtures/acat-paper-journal-valid.json", __dir__)))
  end

  def test_empty_journal_is_rejected
    request = fixture
    request["events"] = []
    assert_equal "quarantine", E.evaluate(request)["decision"]
  end

  def test_valid_journal_replays_and_emits_checkpoint
    result = E.evaluate(fixture)
    assert_equal "paper_journal_replay_ready_for_human_review", result["decision"]
    assert_equal 3, result["accepted_event_count"]
    assert_equal 3, result["checkpoint"]["last_sequence"]
    refute result["checkpoint_verified"]
  end

  def test_checkpoint_round_trip_is_verified
    request = fixture
    checkpoint = E.evaluate(request)["checkpoint"]
    request["checkpoint"] = checkpoint
    result = E.evaluate(request)
    assert_equal "paper_journal_replay_ready_for_human_review", result["decision"]
    assert result["checkpoint_verified"]
  end

  def test_exact_duplicate_is_idempotent
    request = fixture
    request["events"] << request["events"][1].dup
    result = E.evaluate(request)
    assert_equal "paper_journal_replay_ready_for_human_review", result["decision"]
    assert_equal 1, result["replay_duplicate_count"]
    assert_equal 3, result["accepted_event_count"]
  end

  def test_event_id_collision_quarantines
    request = fixture
    request["events"][1]["payload"]["price"] = "999.0"
    request["events"][1]["payload_digest"] = E.digest(request["events"][1]["payload"])
    request["events"] << request["events"][1].merge("sequence" => 4)
    result = E.evaluate(request)
    assert_equal "quarantine", result["decision"]
    assert_includes result["reasons"], "event_id_collision"
  end

  def test_sequence_gap_holds_without_checkpoint
    request = fixture
    request["events"].delete_at(1)
    result = E.evaluate(request)
    assert_equal "hold", result["decision"]
    assert_includes result["reasons"], "sequence_gap"
    assert_nil result["checkpoint"]
  end

  def test_payload_digest_mismatch_quarantines
    request = fixture
    request["events"][0]["payload"]["price"] = "101.0"
    result = E.evaluate(request)
    assert_equal "quarantine", result["decision"]
    assert result["reasons"].any? { |reason| reason.start_with?("payload_digest_mismatch") }
  end

  def test_tampered_checkpoint_quarantines
    request = fixture
    request["checkpoint"] = E.evaluate(request)["checkpoint"]
    request["checkpoint"]["chain_digest"] = "sha256:" + ("0" * 64)
    result = E.evaluate(request)
    assert_equal "quarantine", result["decision"]
    assert_includes result["reasons"], "checkpoint_mismatch_or_digest_invalid"
  end

  def test_non_monotonic_event_time_quarantines
    request = fixture
    request["events"][2]["event_time_ms"] = 1500
    result = E.evaluate(request)
    assert_equal "quarantine", result["decision"]
    assert_includes result["reasons"], "non_monotonic_event_time"
  end

  def test_live_and_database_authority_are_never_granted
    authority = E.evaluate(fixture)["authority"]
    assert_equal false, authority["order_api_connected"]
    assert_equal false, authority["real_order_created"]
    assert_equal false, authority["database_written"]
    assert_equal false, authority["live_mode_enabled"]
  end

  def test_report_digest_is_deterministic
    first = E.evaluate(fixture)
    second = E.evaluate(fixture)
    assert_equal first["report_digest"], second["report_digest"]
  end
end

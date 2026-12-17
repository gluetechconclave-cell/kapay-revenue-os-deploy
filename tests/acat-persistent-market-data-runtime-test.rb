# frozen_string_literal: true
require "minitest/autorun"
require "json"
require_relative "../scripts/acat-persistent-market-data-runtime"

class ACATPersistentMarketDataRuntimeTest < Minitest::Test
  E = ACATPersistentMarketDataRuntime
  def fixture
    JSON.parse(File.read(File.expand_path("fixtures/acat-persistent-market-data-runtime-valid.json", __dir__)))
  end

  def test_valid_replay_is_deterministic
    a = E.evaluate(fixture)
    b = E.evaluate(fixture)
    assert_equal "stream_ready_for_paper_shadow_review", a["decision"]
    assert_equal a["report_digest"], b["report_digest"]
    assert_equal 3, a["accepted_event_count"]
  end

  def test_unrecovered_gap_holds
    x = fixture
    x["events"][1]["sequence"] = 12
    x["events"][2]["sequence"] = 13
    x["final_sequence"] = 13
    assert_equal "hold", E.evaluate(x)["decision"]
  end

  def test_duplicate_event_quarantines
    x = fixture
    x["events"][1]["event_id"] = x["events"][0]["event_id"]
    assert_equal "quarantine", E.evaluate(x)["decision"]
  end

  def test_duplicate_sequence_quarantines
    x = fixture
    x["events"][1]["sequence"] = x["events"][0]["sequence"]
    assert_equal "quarantine", E.evaluate(x)["decision"]
  end

  def test_out_of_order_quarantines
    x = fixture
    x["events"][1]["sequence"] = 9
    assert_equal "quarantine", E.evaluate(x)["decision"]
  end

  def test_incomplete_backfill_holds
    x = fixture
    x["reconnects"][0]["backfill_complete"] = false
    assert_equal "hold", E.evaluate(x)["decision"]
  end

  def test_missing_heartbeat_holds
    x = fixture
    x["events"].reject! { |e| e["event_type"] == "heartbeat" }
    assert_equal "hold", E.evaluate(x)["decision"]
  end

  def test_bad_digest_quarantines
    x = fixture
    x["events"][0]["payload_digest"] = "sha256:bad"
    assert_equal "quarantine", E.evaluate(x)["decision"]
  end

  def test_capture_before_event_quarantines
    x = fixture
    x["events"][0]["captured_at_ms"] = 1
    assert_equal "quarantine", E.evaluate(x)["decision"]
  end

  def test_buffer_is_bounded
    x = fixture
    x["max_buffer"] = 2
    assert_equal "quarantine", E.evaluate(x)["decision"]
  end

  def test_reconnect_range_must_be_covered
    x = fixture
    x["reconnects"][0]["recovered_through_sequence"] = 7
    assert_equal "hold", E.evaluate(x)["decision"]
  end

  def test_execution_authority_is_never_granted
    a = E.evaluate(fixture)["authority"]
    assert_equal false, a["order_api"]
    assert_equal false, a["account_stream"]
    assert_equal false, a["live_enabled"]
    assert_equal false, a["orders_created"]
  end

  def test_malformed_trailing_event_quarantines_without_crashing
    x = fixture
    x["events"] << "not-an-event-object"
    x["final_sequence"] = 13
    assert_equal "quarantine", E.evaluate(x)["decision"]
  end

  def test_stale_heartbeat_holds_at_evaluation_time
    x = fixture
    x["evaluation_time_ms"] = 9000
    assert_equal "hold", E.evaluate(x)["decision"]
  end

  def test_evaluation_time_before_latest_capture_quarantines
    x = fixture
    x["evaluation_time_ms"] = 3000
    assert_equal "quarantine", E.evaluate(x)["decision"]
  end
end

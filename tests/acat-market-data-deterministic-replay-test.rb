# frozen_string_literal: true
require "minitest/autorun"
require "json"
require_relative "../scripts/acat-market-data-deterministic-replay"
class ACATMarketDataReplayTest < Minitest::Test
  E=ACATMarketDataReplay
  def fixture; JSON.parse(File.read(File.expand_path("fixtures/acat-market-data-replay-valid.json",__dir__))); end
  def test_valid_replay_is_deterministic
    a=E.evaluate(fixture); b=E.evaluate(fixture)
    assert_equal "deterministic_replay_ready_for_human_review",a["decision"]
    assert_equal a["report_digest"],b["report_digest"]; assert_equal a["event_digest"],b["event_digest"]
  end
  def test_ohlcv_bars_reconstructed_from_trades
    bar=E.evaluate(fixture)["bars"].first
    assert_equal 100.0,bar["open"]; assert_equal 102.0,bar["high"]; assert_equal 99.0,bar["low"]
    assert_equal 99.0,bar["close"]; assert_equal 3.5,bar["volume"]
  end
  def test_quotes_are_not_converted_to_trades
    r=E.evaluate(fixture); assert_equal 2,r["metrics"]["quote_events"]
    assert_equal 3,r["metrics"]["trade_events"]; assert_equal 3,r["bars"].first["trade_count"]
  end
  def test_duplicate_event_id_quarantines;x=fixture;x["events"][1]["event_id"]=x["events"][0]["event_id"];assert_equal "quarantine",E.evaluate(x)["decision"];end
  def test_duplicate_source_sequence_quarantines;x=fixture;x["events"][1]["sequence"]=x["events"][0]["sequence"];assert_equal "quarantine",E.evaluate(x)["decision"];end
  def test_sequence_gap_holds;x=fixture;x["events"][2]["sequence"]=4;x["events"][3]["sequence"]=5;x["events"][4]["sequence"]=6;assert_equal "hold",E.evaluate(x)["decision"];end
  def test_late_event_beyond_bound_holds;x=fixture;x["events"][2]["event_time_ms"]=800;x["events"][2]["captured_at_ms"]=800;assert_equal "hold",E.evaluate(x)["decision"];end
  def test_late_event_within_bound_is_flagged;x=fixture;x["events"][2]["event_time_ms"]=1000;x["events"][2]["captured_at_ms"]=1050;r=E.evaluate(x);assert_equal "hold",r["decision"];assert_includes r["reasons"].join(" "),"late_events_within_replay_window";end
  def test_stale_capture_lag_holds;x=fixture;x["events"][0]["captured_at_ms"]=5000;assert_equal "hold",E.evaluate(x)["decision"];end
  def test_capture_before_event_quarantines;x=fixture;x["events"][0]["captured_at_ms"]=900;assert_equal "quarantine",E.evaluate(x)["decision"];end
  def test_invalid_quote_spread_quarantines;x=fixture;x["events"][0]["ask"]=99;assert_equal "quarantine",E.evaluate(x)["decision"];end
  def test_non_positive_trade_quarantines;x=fixture;x["events"][1]["price"]=0;assert_equal "quarantine",E.evaluate(x)["decision"];end
  def test_expected_count_mismatch_quarantines;x=fixture;x["expected_event_count"]=99;assert_equal "quarantine",E.evaluate(x)["decision"];end
  def test_missing_sequence_quarantines;x=fixture;x["events"][1].delete("sequence");assert_equal "quarantine",E.evaluate(x)["decision"];end
  def test_authority_is_never_granted
    a=E.evaluate(fixture)["authority"];assert_equal false,a["exchange_contacted"]
    assert_equal false,a["order_submission_enabled"];assert_equal false,a["live_mode_enabled"]
    assert_equal true,a["human_review_required"]
  end
end

# frozen_string_literal: true
require "minitest/autorun"
require "json"
require_relative "../scripts/acat-readonly-market-snapshot-validator"
class ACATReadOnlySnapshotTest < Minitest::Test
  E=ACATReadOnlySnapshot
  def fixture;JSON.parse(File.read(File.expand_path("fixtures/acat-readonly-market-snapshot-valid.json",__dir__)));end
  def test_valid_snapshot_is_deterministic
    a=E.evaluate(fixture);b=E.evaluate(fixture)
    assert_equal "snapshot_ready_for_paper_shadow_review",a["decision"]
    assert_equal a["report_digest"],b["report_digest"]
  end
  def test_stale_snapshot_holds
    x=fixture;x["event_time_ms"]=1000;x["captured_at_ms"]=5000
    assert_equal "hold",E.evaluate(x)["decision"]
  end
  def test_non_trading_symbol_quarantines
    x=fixture;x["status"]="HALT"
    assert_equal "quarantine",E.evaluate(x)["decision"]
  end
  def test_crossed_market_quarantines
    x=fixture;x["bid_price"]=45022.0
    assert_equal "quarantine",E.evaluate(x)["decision"]
  end
  def test_locked_market_quarantines
    x=fixture;x["ask_price"]=x["bid_price"]
    assert_equal "quarantine",E.evaluate(x)["decision"]
  end
  def test_capture_before_event_quarantines
    x=fixture;x["captured_at_ms"]=900
    assert_equal "quarantine",E.evaluate(x)["decision"]
  end
  def test_bad_raw_digest_quarantines
    x=fixture;x["raw_payload_digest"]="sha256:bad"
    assert_equal "quarantine",E.evaluate(x)["decision"]
  end
  def test_wrong_tick_quarantines
    x=fixture;x["bid_price"]=100.001
    assert_equal "quarantine",E.evaluate(x)["decision"]
  end
  def test_wrong_quantity_step_quarantines
    x=fixture;x["ask_quantity"]=1.234567
    assert_equal "quarantine",E.evaluate(x)["decision"]
  end
  def test_update_id_must_be_positive
    x=fixture;x["update_id"]=0
    assert_equal "quarantine",E.evaluate(x)["decision"]
  end
  def test_unknown_venue_quarantines
    x=fixture;x["venue"]="unknown"
    assert_equal "quarantine",E.evaluate(x)["decision"]
  end
  def test_authority_is_read_only
    a=E.evaluate(fixture)["authority"]
    assert_equal false,a["real_order_created"];assert_equal false,a["live_mode_enabled"]
    assert_equal false,a["exchange_order_api_connected"];assert_equal true,a["human_review_required"]
  end
end

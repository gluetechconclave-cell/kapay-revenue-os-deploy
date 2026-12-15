# frozen_string_literal: true
require "minitest/autorun"
require "json"
require_relative "../scripts/acat-paper-execution-simulator"
class ACATPaperExecutionTest < Minitest::Test
  E=ACATPaperExecution
  def fixture;JSON.parse(File.read(File.expand_path("fixtures/acat-paper-execution-valid.json",__dir__)));end
  def test_valid_simulation_is_deterministic
    a=E.evaluate(fixture);b=E.evaluate(fixture)
    assert_equal "paper_simulation_ready_for_human_review",a["decision"]
    assert_equal a["report_digest"],b["report_digest"]
  end
  def test_market_buy_fills_across_quotes
    r=E.evaluate(fixture)["orders"].first
    assert_equal "filled",r["status"];assert_equal 2.0,r["filled_quantity"]
    assert_equal 2,r["fills"].length
  end
  def test_fee_is_accounted
    r=E.evaluate(fixture)["orders"].first
    assert_operator r["fees"],:>,0
  end
  def test_partial_fill_retains_remainder
    x=fixture;x["orders"][0]["quantity"]=5.0
    r=E.evaluate(x)["orders"].first
    assert_equal "partially_filled",r["status"];assert_equal 3.0,r["remaining_quantity"]
  end
  def test_limit_buy_does_not_cross_above_limit
    x=fixture;x["orders"][0]["type"]="limit";x["orders"][0]["limit_price"]=100.0
    r=E.evaluate(x)["orders"].first
    assert_equal "unfilled",r["status"];assert_equal 0.0,r["filled_quantity"]
  end
  def test_slippage_ceiling_blocks_wide_spread
    x=fixture;x["orders"][0]["max_slippage_bps"]=10.0
    assert_equal "unfilled",E.evaluate(x)["orders"].first["status"]
  end
  def test_strategy_latency_delays_activation
    x=fixture;x["strategy_latency_ms"]=5000
    assert_equal "unfilled",E.evaluate(x)["orders"].first["status"]
  end
  def test_expired_order_does_not_fill
    x=fixture;x["orders"][0]["expires_at_ms"]=1050
    assert_equal "unfilled",E.evaluate(x)["orders"].first["status"]
  end
  def test_stale_quotes_hold
    x=fixture;x["quotes"][0]["captured_at_ms"]=5000
    assert_equal "hold",E.evaluate(x)["decision"]
  end
  def test_duplicate_quote_identity_quarantines
    x=fixture;x["quotes"][1]["event_id"]=x["quotes"][0]["event_id"]
    assert_equal "quarantine",E.evaluate(x)["decision"]
  end
  def test_duplicate_order_identity_quarantines
    x=fixture;x["orders"]<<x["orders"][0].dup
    assert_equal "quarantine",E.evaluate(x)["decision"]
  end
  def test_crossed_market_quarantines
    x=fixture;x["quotes"][0]["bid"]=102.0
    assert_equal "quarantine",E.evaluate(x)["decision"]
  end
  def test_zero_displayed_depth_quarantines
    x=fixture;x["quotes"][0]["ask_qty"]=0
    assert_equal "quarantine",E.evaluate(x)["decision"]
  end
  def test_order_symbol_mismatch_quarantines
    x=fixture;x["orders"][0]["symbol"]="ETHUSDT"
    assert_equal "quarantine",E.evaluate(x)["decision"]
  end
  def test_no_real_execution_authority
    a=E.evaluate(fixture)["authority"]
    assert_equal false,a["real_order_created"];assert_equal false,a["live_mode_enabled"]
    assert_equal false,a["order_submission_enabled"];assert_equal true,a["human_review_required"]
  end
end

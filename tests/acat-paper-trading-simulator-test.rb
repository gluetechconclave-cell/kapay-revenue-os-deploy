# frozen_string_literal: true
require "minitest/autorun"
require "json"
require_relative "../scripts/acat-paper-trading-simulator"
class ACATPaperTradingSimulatorTest < Minitest::Test
  E=ACATPaperTrading
  def fixture
    JSON.parse(File.read(File.expand_path("fixtures/acat-paper-trading-request-valid.json",__dir__)))
  end
  def test_valid_replay_completes
    r=E.evaluate(fixture);assert_equal "paper_replay_completed",r["decision"];assert_equal false,r.dig("authority","live_order_created")
  end
  def test_signal_executes_next_bar_not_same_bar
    x=fixture;x["candles"][0]["target_exposure"]=1.0
    r=E.evaluate(x);assert_equal 0.0,r["metrics"]["equity_curve"][0]["exposure"];assert_equal 1.0,r["metrics"]["equity_curve"][1]["exposure"]
  end
  def test_fees_reduce_equity
    x=fixture;x["config"]["fee_bps"]=100
    assert_operator E.evaluate(x)["metrics"]["fees_paid"],:>,0
  end
  def test_slippage_reduces_equity
    x=fixture;x["config"]["slippage_bps"]=100
    assert_operator E.evaluate(x)["metrics"]["slippage_cost"],:>,0
  end
  def test_funding_is_accounted
    x=fixture;x["candles"][0]["target_exposure"]=1.0;x["candles"][1]["funding_rate"]=0.01
    assert_operator E.evaluate(x)["metrics"]["funding_paid"],:>,0
  end
  def test_out_of_order_time_quarantines
    x=fixture;x["candles"][1]["timestamp"]=x["candles"][0]["timestamp"]
    assert_equal "quarantine",E.evaluate(x)["decision"]
  end
  def test_bad_ohlc_quarantines
    x=fixture;x["candles"][1]["high"]=0
    assert_equal "quarantine",E.evaluate(x)["decision"]
  end
  def test_exposure_over_limit_quarantines
    x=fixture;x["candles"][1]["target_exposure"]=2
    assert_equal "quarantine",E.evaluate(x)["decision"]
  end
  def test_bad_schema_quarantines
    x=fixture;x["schema"]="wrong";assert_equal "quarantine",E.evaluate(x)["decision"]
  end
  def test_missing_config_quarantines
    x=fixture;x["config"].delete("fee_bps");assert_equal "quarantine",E.evaluate(x)["decision"]
  end
  def test_insufficient_candles_quarantines
    x=fixture;x["candles"]=x["candles"].first(1);assert_equal "quarantine",E.evaluate(x)["decision"]
  end
  def test_deterministic_digest
    assert_equal E.evaluate(fixture)["report_digest"],E.evaluate(fixture)["report_digest"]
  end
  def test_no_authority_even_when_valid
    a=E.evaluate(fixture)["authority"]
    %w[network_accessed exchange_contacted account_accessed credentials_accessed live_order_created memory_written database_written strategy_promoted].each{|k|assert_equal false,a[k]}
  end
  def test_zero_exposure_has_no_trades
    x=fixture;x["candles"].each{|c|c["target_exposure"]=0}
    assert_equal 0,E.evaluate(x)["metrics"]["trade_count"]
  end
  def test_negative_funding_credit_is_preserved
    x=fixture;x["candles"][0]["target_exposure"]=1.0;x["candles"][1]["funding_rate"]=-0.01
    assert_operator E.evaluate(x)["metrics"]["funding_paid"],: <,0
  end
  def test_positive_funding_is_paid_by_long_and_received_by_short
    long=fixture;long["candles"][0]["target_exposure"]=1.0;long["candles"][1]["funding_rate"]=0.01
    short=fixture;short["candles"][0]["target_exposure"]=-1.0;short["candles"][1]["funding_rate"]=0.01
    assert_operator E.evaluate(long)["metrics"]["funding_paid"],:>,0
    assert_operator E.evaluate(short)["metrics"]["funding_paid"],: <,0
  end
end

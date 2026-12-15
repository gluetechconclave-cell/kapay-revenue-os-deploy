# frozen_string_literal: true
require "minitest/autorun"
require "json"
require_relative "../scripts/acat-paper-trading-benchmark"
class ACATPaperTradingBenchmarkTest < Minitest::Test
  E=ACATPaperTradingBenchmark
  def fixture;JSON.parse(File.read(File.expand_path("fixtures/acat-paper-trading-benchmark-valid.json",__dir__)));end
  def test_valid_fixture
    r=E.evaluate(fixture);assert_equal "paper_benchmark_ready_for_human_review",r["decision"]
    assert_equal 3,r.dig("metrics","trade_count");assert_equal false,r.dig("authority","order_created")
  end
  def test_costs_deducted
    m=E.evaluate(fixture)["metrics"];assert_operator m["net_pnl"],:<,m["gross_pnl"]
    %w[fees slippage_cost funding_cost].each{|k|assert_operator m[k],:>,0}
  end
  def test_missing_numeric_quarantines;x=fixture;x["trades"][0].delete("fee_bps");assert_equal "quarantine",E.evaluate(x)["decision"];end
  def test_negative_quantity_quarantines;x=fixture;x["trades"][0]["quantity"]=-1;assert_equal "quarantine",E.evaluate(x)["decision"];end
  def test_unknown_side_quarantines;x=fixture;x["trades"][0]["side"]="buy";assert_equal "quarantine",E.evaluate(x)["decision"];end
  def test_empty_trades_quarantines;x=fixture;x["trades"]=[];assert_equal "quarantine",E.evaluate(x)["decision"];end
  def test_deterministic_digest;assert_equal E.evaluate(fixture)["report_digest"],E.evaluate(fixture)["report_digest"];end
  def test_no_execution_authority
    a=E.evaluate(fixture)["authority"]
    %w[market_data_accessed account_accessed credentials_accessed exchange_contacted order_created order_cancelled funds_transferred portfolio_written memory_written database_written live_mode_enabled risk_policy_changed].each{|k|assert_equal false,a[k]}
  end
end

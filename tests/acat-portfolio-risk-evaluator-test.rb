# frozen_string_literal: true
require "minitest/autorun"
require "json"
require_relative "../scripts/acat-portfolio-risk-evaluator"
class ACATPortfolioRiskEvaluatorTest < Minitest::Test
  E=ACATPortfolioRisk
  def fixture;JSON.parse(File.read(File.expand_path("fixtures/acat-portfolio-risk-valid.json",__dir__)));end
  def test_valid_portfolio_is_reviewable
    r=E.evaluate(fixture);assert_equal "portfolio_within_declared_limits_for_human_review",r["decision"]
    assert_equal 3,r.dig("metrics","symbol_weights").size
  end
  def test_gross_leverage_breach_holds
    x=fixture;x["policy"]["max_gross_leverage"]=0.5
    assert_equal "hold",E.evaluate(x)["decision"]
  end
  def test_symbol_concentration_breach_holds
    x=fixture;x["policy"]["max_symbol_weight"]=0.2
    assert_equal "hold",E.evaluate(x)["decision"]
  end
  def test_daily_loss_breach_holds
    x=fixture;x["daily_realized_loss"]=4000
    assert_equal "hold",E.evaluate(x)["decision"]
  end
  def test_drawdown_breach_holds
    x=fixture;x["peak_to_current_drawdown"]=15000
    assert_equal "hold",E.evaluate(x)["decision"]
  end
  def test_stress_loss_breach_holds
    x=fixture;x["policy"]["max_stress_loss_pct"]=0.01
    assert_equal "hold",E.evaluate(x)["decision"]
  end
  def test_missing_stress_limit_quarantines
    x=fixture;x["policy"].delete("max_stress_loss_pct")
    assert_equal "quarantine",E.evaluate(x)["decision"]
  end
  def test_duplicate_ids_quarantine
    x=fixture;x["positions"][1]["id"]=x["positions"][0]["id"]
    assert_equal "quarantine",E.evaluate(x)["decision"]
  end
  def test_missing_equity_quarantines
    x=fixture;x.delete("account_equity")
    assert_equal "quarantine",E.evaluate(x)["decision"]
  end
  def test_invalid_shock_quarantines
    x=fixture;x["stress_scenarios"][0]["shocks"]["BTCUSDT"]=2
    assert_equal "quarantine",E.evaluate(x)["decision"]
  end
  def test_report_digest_is_deterministic
    assert_equal E.evaluate(fixture)["report_digest"],E.evaluate(fixture)["report_digest"]
  end
  def test_no_execution_authority
    a=E.evaluate(fixture)["authority"]
    %w[exchange_contacted account_accessed credentials_accessed order_created order_cancelled funds_transferred portfolio_written memory_written database_written risk_policy_changed live_mode_enabled].each{|k|assert_equal false,a[k]}
  end
end

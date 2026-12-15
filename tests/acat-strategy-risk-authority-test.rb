# frozen_string_literal: true
require "json"
require "minitest/autorun"
require_relative "../scripts/acat-strategy-risk-authority"

class StrategyRiskAuthorityTest < Minitest::Test
  def input
    {
      "mode" => "paper", "as_of_ms" => 10_000,
      "risk_policy" => {
        "policy_id" => "paper-conservative", "policy_version" => "1.0.0", "status" => "active", "kill_switch" => false,
        "max_order_notional" => "500", "max_position_notional" => "2000", "max_gross_exposure" => "5000",
        "max_daily_loss" => "100", "max_drawdown_pct" => "10", "max_spread_bps" => "50",
        "max_observation_age_ms" => 2000, "max_open_positions" => 5, "max_portfolio_exposure_pct" => "80",
        "allowed_instruments" => ["binance:spot:BTC/USDT"], "allowed_sides" => ["buy", "sell"]
      },
      "strategy_intent" => { "strategy_id" => "fixture", "strategy_version" => "1.0.0",
        "approval_state" => "approved", "order_idempotency_key" => "o-1",
        "instrument_id" => "binance:spot:BTC/USDT", "side" => "buy", "quantity" => "1" },
      "paper_order" => { "idempotency_key" => "o-1", "instrument_id" => "binance:spot:BTC/USDT",
        "side" => "buy", "quantity" => "1" },
      "market_observation" => { "instrument_id" => "binance:spot:BTC/USDT", "received_at" => 9500,
        "valid_until" => 12000, "bid" => "99.9", "ask" => "100",
        "quality" => { "status" => "accepted", "conflict" => false } },
      "portfolio" => { "base_currency" => "USDT" },
      "portfolio_ledger" => { "decision" => "reconciled",
        "reconciliation" => { "balanced" => true },
        "valuation" => { "equity" => "10000", "cash" => "9000", "marked_positions" => "1000", "unmarked_position_count" => 0 },
        "positions" => [{ "asset" => "BTC", "quantity" => "10", "mark_price" => "100" }] },
      "risk_context" => { "daily_realized_pnl" => "0", "peak_equity" => "10000", "open_positions_count" => 1 }
    }
  end

  def test_allows_only_paper_intent_within_policy
    report = ACAT::StrategyRiskAuthority.evaluate(input)
    assert_equal "allow_paper_only", report["decision"]
    assert_equal false, report.dig("authority", "live_order_authorized")
    assert_match(/\Asha256:/, report["policy_digest"])
  end

  def test_kill_switch_denies
    data = input
    data["risk_policy"]["kill_switch"] = true
    assert_match(/kill switch/, ACAT::StrategyRiskAuthority.evaluate(data)["reason"])
  end

  def test_denies_stale_market_data
    data = input
    data["market_observation"]["received_at"] = 1
    assert_match(/freshness/, ACAT::StrategyRiskAuthority.evaluate(data)["reason"])
  end

  def test_denies_order_above_limit
    data = input
    data["strategy_intent"]["quantity"] = "6"
    data["paper_order"]["quantity"] = "6"
    assert_match(/max_order_notional/, ACAT::StrategyRiskAuthority.evaluate(data)["reason"])
  end

  def test_denies_unapproved_intent
    data = input
    data["strategy_intent"]["approval_state"] = "proposed"
    assert_match(/not approved/, ACAT::StrategyRiskAuthority.evaluate(data)["reason"])
  end

  def test_denies_unreconciled_ledger
    data = input
    data["portfolio_ledger"]["decision"] = "quarantine"
    assert_match(/not reconciled/, ACAT::StrategyRiskAuthority.evaluate(data)["reason"])
  end

  def test_denies_daily_loss_breach
    data = input
    data["risk_context"]["daily_realized_pnl"] = "-101"
    assert_match(/daily loss/, ACAT::StrategyRiskAuthority.evaluate(data)["reason"])
  end

  def test_denies_live_mode
    data = input
    data["mode"] = "live"
    assert_equal "deny", ACAT::StrategyRiskAuthority.evaluate(data)["decision"]
  end
end

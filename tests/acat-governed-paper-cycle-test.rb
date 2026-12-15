# frozen_string_literal: true
require "json"
require "minitest/autorun"
require_relative "../scripts/acat-governed-paper-cycle"
require_relative "../scripts/acat-paper-trading-cycle"

class GovernedPaperCycleTest < Minitest::Test
  def test_risk_denial_prevents_paper_engine_invocation
    input = { "mode" => "paper", "risk_policy" => { "status" => "disabled" },
      "portfolio" => { "portfolio_id" => "test", "base_currency" => "USDT", "initial_cash" => "1000" },
      "prior_events" => [] }
    report = ACAT::GovernedPaperCycle.run(input)
    assert_equal "risk_denied", report["decision"]
    assert_nil report["paper_cycle"]
  end

  def test_live_mode_is_denied
    report = ACAT::GovernedPaperCycle.run({ "mode" => "live" })
    assert_equal "deny", report["decision"]
  end

  def test_integrates_risk_authority_paper_engine_and_ledger
    input = JSON.parse(File.read("tests/fixtures/acat-forward-paper-valid.json"))
    input["portfolio"] = { "portfolio_id" => "governed-cycle", "base_currency" => "USDT", "initial_cash" => "1000" }
    input["prior_events"] = []
    input["strategy_intent"] = {
      "strategy_id" => "fixture-strategy", "strategy_version" => "1.0.0",
      "approval_ref" => "fixture-approval-only", "approval_state" => "approved",
      "order_idempotency_key" => input.dig("paper_order", "idempotency_key"),
      "instrument_id" => input.dig("paper_order", "instrument_id"),
      "side" => input.dig("paper_order", "side"), "quantity" => "0.1"
    }
    input["risk_policy"] = {
      "policy_id" => "paper-conservative", "policy_version" => "1.0.0", "status" => "active", "kill_switch" => false,
      "max_order_notional" => "500", "max_position_notional" => "2000", "max_gross_exposure" => "5000",
      "max_daily_loss" => "100", "max_drawdown_pct" => "10", "max_spread_bps" => "50",
      "max_observation_age_ms" => 2000, "max_open_positions" => 5, "max_portfolio_exposure_pct" => "80",
      "allowed_instruments" => ["binance:spot:BTC/USDT"], "allowed_sides" => ["buy", "sell"]
    }
    input["risk_context"] = { "daily_realized_pnl" => "0", "peak_equity" => "1000", "open_positions_count" => 0 }
    report = ACAT::GovernedPaperCycle.run(input)
    assert_equal "paper_cycle_reconciled", report["decision"], report.dig("risk_decision", "reason")
    assert_equal "allow_paper_only", report.dig("risk_decision", "decision")
    assert_equal "paper_cycle_reconciled", report.dig("paper_cycle", "decision")
    assert_equal false, report.dig("authority", "live_order_authorized")
  end
end

# frozen_string_literal: true
require "json"
require "minitest/autorun"
require_relative "../scripts/acat-paper-trading-cycle"

class PaperTradingCycleTest < Minitest::Test
  def fixture
    input = JSON.parse(File.read("tests/fixtures/acat-forward-paper-valid.json"))
    input["portfolio"] = { "portfolio_id" => "cycle-test", "base_currency" => "USDT", "initial_cash" => "1000" }
    input["prior_events"] = []
    input["strategy_intent"] = {
      "strategy_id" => "fixture-strategy", "strategy_version" => "1.0.0",
      "approval_ref" => "fixture-approval-only", "approval_state" => "approved",
      "order_idempotency_key" => input.dig("paper_order", "idempotency_key"),
      "instrument_id" => input.dig("paper_order", "instrument_id"),
      "side" => input.dig("paper_order", "side"), "quantity" => "0.1"
    }
    input
  end

  def test_connects_paper_engine_fill_to_portfolio_ledger
    report = ACAT::PaperTradingCycle.run(fixture)
    assert_equal "paper_cycle_reconciled", report["decision"]
    assert_equal "paper_fill_simulated", report.dig("paper_engine", "decision")
    assert_equal 1, report["new_ledger_event_count"]
    assert_equal 1, report.dig("portfolio_ledger", "reconciliation", "applied_event_count")
    assert_equal "0.1", report.dig("portfolio_ledger", "positions", 0, "quantity")
    report["authority"].each_value { |value| assert_equal false, value }
  end

  def test_requires_explicit_approved_intent
    input = fixture
    input["strategy_intent"]["approval_state"] = "proposed"
    report = ACAT::PaperTradingCycle.run(input)
    assert_equal "quarantine", report["decision"]
    assert_match(/not approved/, report["reason"])
  end

  def test_rejects_order_intent_mismatch
    input = fixture
    input["strategy_intent"]["side"] = "sell"
    report = ACAT::PaperTradingCycle.run(input)
    assert_equal "quarantine", report["decision"]
    assert_match(/mismatch/, report["reason"])
  end

  def test_rejects_live_mode
    input = fixture
    input["mode"] = "live"
    report = ACAT::PaperTradingCycle.run(input)
    assert_equal "quarantine", report["decision"]
    report["authority"].each_value { |value| assert_equal false, value }
  end
end

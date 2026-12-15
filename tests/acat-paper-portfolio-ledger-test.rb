# frozen_string_literal: true
require "json"
require "minitest/autorun"
require_relative "../scripts/acat-paper-portfolio-ledger"

class PaperPortfolioLedgerTest < Minitest::Test
  def fixture
    JSON.parse(File.read("tests/fixtures/acat-paper-portfolio-ledger-valid.json"))
  end

  def test_reconciles_partial_fills_fees_funding_and_mark_to_market
    report = ACAT::PaperPortfolioLedger.run(fixture)
    assert_equal "reconciled", report["decision"]
    assert_equal 5, report.dig("reconciliation", "applied_event_count")
    assert_equal "0.8", report.dig("positions", 0, "quantity")
    assert_equal "103", report.dig("positions", 0, "average_cost")
    assert_equal "1.4", report.dig("pnl", "realized")
    assert_equal "5.6", report.dig("pnl", "unrealized")
    assert_equal "10007.5", report.dig("valuation", "equity")
    assert_equal true, report.dig("reconciliation", "balanced")
  end

  def test_identical_replay_is_idempotent
    input = fixture
    input["events"] << input["events"][0].dup
    report = ACAT::PaperPortfolioLedger.run(input)
    assert_equal "reconciled", report["decision"]
    assert_equal 5, report.dig("reconciliation", "applied_event_count")
    assert_equal 1, report.dig("reconciliation", "duplicate_event_count")
  end

  def test_conflicting_idempotency_replay_is_quarantined
    input = fixture
    duplicate = input["events"][0].dup
    duplicate["price"] = "999"
    input["events"] << duplicate
    report = ACAT::PaperPortfolioLedger.run(input)
    assert_equal "quarantine", report["decision"]
    assert_match(/idempotency collision/, report["reason"])
    assert_empty report["journal"]
  end

  def test_rejects_oversell
    input = fixture
    input["events"] << { "type" => "fill", "event_id" => "oversell", "idempotency_key" => "oversell",
      "occurred_at_ms" => 6000, "base_asset" => "BTC", "quote_asset" => "USDT",
      "side" => "sell", "quantity" => "9", "price" => "110", "fee" => "0" }
    report = ACAT::PaperPortfolioLedger.run(input)
    assert_equal "quarantine", report["decision"]
    assert_match(/insufficient BTC position/, report["reason"])
  end

  def test_rejects_insufficient_cash
    input = fixture
    input["portfolio"]["initial_cash"] = "1"
    report = ACAT::PaperPortfolioLedger.run(input)
    assert_equal "quarantine", report["decision"]
    assert_match(/insufficient USDT cash/, report["reason"])
  end

  def test_rejects_out_of_order_events
    input = fixture
    input["events"][1]["occurred_at_ms"] = 0
    report = ACAT::PaperPortfolioLedger.run(input)
    assert_equal "quarantine", report["decision"]
    assert_match(/event time moved backwards/, report["reason"])
  end

  def test_rejects_unknown_currency
    input = fixture
    input["events"][0]["quote_asset"] = "USD"
    report = ACAT::PaperPortfolioLedger.run(input)
    assert_equal "quarantine", report["decision"]
    assert_match(/quote_asset must equal/, report["reason"])
  end

  def test_journal_hash_chain_is_deterministic
    first = ACAT::PaperPortfolioLedger.run(fixture)
    second = ACAT::PaperPortfolioLedger.run(fixture)
    assert_equal first["report_digest"], second["report_digest"]
    assert_equal first.dig("reconciliation", "journal_head"), second.dig("reconciliation", "journal_head")
    assert_equal first["journal"], second["journal"]
  end

  def test_authority_is_always_false
    report = ACAT::PaperPortfolioLedger.run(fixture)
    report["authority"].each_value { |value| assert_equal false, value }
  end
end

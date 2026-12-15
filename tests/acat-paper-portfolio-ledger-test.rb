# frozen_string_literal: true
require "minitest/autorun"
require_relative "../scripts/acat-paper-portfolio-ledger"

class ACATPaperPortfolioLedgerTest < Minitest::Test
  def fill(id:, side:, quantity:, price:, fee: "0", fee_asset: "USDT")
    { "fill_id" => id, "order_id" => "order-#{id}", "instrument_id" => "BTC/USDT",
      "base_asset" => "BTC", "quote_asset" => "USDT", "side" => side,
      "quantity" => quantity, "price" => price, "fee" => fee, "fee_asset" => fee_asset }
  end

  def request(fills, opening: { "USDT" => "10000", "BTC" => "0" })
    events = fills.each_with_index.map do |item, i|
      payload = { "kind" => "paper_fill", "fill" => item }
      { "event_id" => "event-#{i + 1}", "sequence" => i + 1,
        "event_time_ms" => 1_700_000_000_000 + i + 1, "payload" => payload,
        "payload_digest" => ACATPaperJournalCheckpointRecovery.digest(payload) }
    end
    journal = ACATPaperJournalCheckpointRecovery.evaluate({
      "schema" => "acat.paper-journal-recovery-request", "version" => 1,
      "stream_id" => "paper-main", "events" => events
    })
    { "schema" => "acat.paper-portfolio-ledger-request", "version" => 1,
      "stream_id" => "paper-main", "journal_events" => events,
      "storage_snapshot" => { "events" => events, "checkpoint" => journal["checkpoint"] },
      "opening_balances" => opening }
  end

  def test_buy_updates_balance_and_average_cost
    r = ACATPaperPortfolioLedger.evaluate(request([fill(id: "b1", side: "buy", quantity: "0.5", price: "20000")]))
    assert_equal "paper_portfolio_ledger_ready_for_human_review", r["decision"]
    assert_equal "0.5", r["positions"]["BTC/USDT"]["quantity"]
    assert_equal "20000", r["positions"]["BTC/USDT"]["average_cost"]
    assert_equal "0.5", r["balances"]["BTC"]
    assert_equal "0", r["balances"]["USDT"]
  end

  def test_weighted_average_cost_and_realized_pnl
    r = ACATPaperPortfolioLedger.evaluate(request([
      fill(id: "b1", side: "buy", quantity: "1", price: "100"),
      fill(id: "b2", side: "buy", quantity: "1", price: "200"),
      fill(id: "s1", side: "sell", quantity: "1", price: "250")
    ], opening: { "USDT" => "1000", "BTC" => "0" }))
    assert_equal "150", r["positions"]["BTC/USDT"]["average_cost"]
    assert_equal "1", r["positions"]["BTC/USDT"]["quantity"]
    assert_equal "100", r["realized_pnl_by_quote_asset"]["USDT"]
  end

  def test_quote_fees_are_deducted_and_attributed
    r = ACATPaperPortfolioLedger.evaluate(request([
      fill(id: "b1", side: "buy", quantity: "1", price: "100", fee: "1"),
      fill(id: "s1", side: "sell", quantity: "1", price: "120", fee: "2")
    ], opening: { "USDT" => "1000", "BTC" => "0" }))
    assert_equal "17", r["realized_pnl_by_quote_asset"]["USDT"]
    assert_equal "3", r["fees_by_asset"]["USDT"]
    assert_equal "1017", r["balances"]["USDT"]
  end

  def test_base_fee_reduces_net_buy_quantity
    r = ACATPaperPortfolioLedger.evaluate(request([
      fill(id: "b1", side: "buy", quantity: "1", price: "100", fee: "0.01", fee_asset: "BTC")
    ], opening: { "USDT" => "1000", "BTC" => "0" }))
    assert_equal "0.99", r["positions"]["BTC/USDT"]["quantity"]
    assert_equal "101.01010101010101010101010101", r["positions"]["BTC/USDT"]["average_cost"]
  end

  def test_exact_duplicate_fill_is_idempotent
    item = fill(id: "b1", side: "buy", quantity: "1", price: "100")
    r = ACATPaperPortfolioLedger.evaluate(request([item, item], opening: { "USDT" => "1000", "BTC" => "0" }))
    assert_equal 1, r["fill_count"]
    assert_equal 1, r["duplicate_fill_count"]
  end

  def test_conflicting_duplicate_fill_id_is_quarantined
    r = ACATPaperPortfolioLedger.evaluate(request([
      fill(id: "same", side: "buy", quantity: "1", price: "100"),
      fill(id: "same", side: "buy", quantity: "1", price: "101")
    ], opening: { "USDT" => "1000", "BTC" => "0" }))
    assert_equal "quarantine", r["decision"]
    assert_includes r["reasons"], "fill_id_collision"
  end

  def test_storage_snapshot_mismatch_is_quarantined
    input = request([fill(id: "b1", side: "buy", quantity: "1", price: "100")])
    input["storage_snapshot"]["events"] = []
    r = ACATPaperPortfolioLedger.evaluate(input)
    assert_equal "quarantine", r["decision"]
    assert_includes r["reasons"], "storage_snapshot_journal_mismatch"
  end

  def test_insufficient_balance_fails_closed
    r = ACATPaperPortfolioLedger.evaluate(request([
      fill(id: "b1", side: "buy", quantity: "1", price: "100")
    ], opening: { "USDT" => "10", "BTC" => "0" }))
    assert_equal "quarantine", r["decision"]
    assert_includes r["reasons"], "insufficient_quote_balance"
  end

  def test_unrealized_pnl_is_not_fabricated
    r = ACATPaperPortfolioLedger.evaluate(request([fill(id: "b1", side: "buy", quantity: "1", price: "100")], opening: { "USDT" => "1000", "BTC" => "0" }))
    assert_nil r["unrealized_pnl"]
    assert_equal "not_computed_no_verified_mark_snapshot", r["unrealized_pnl_status"]
  end

  def test_report_digest_is_reproducible
    r = ACATPaperPortfolioLedger.evaluate(request([fill(id: "b1", side: "buy", quantity: "1", price: "100")], opening: { "USDT" => "1000", "BTC" => "0" }))
    assert_equal r["report_digest"], ACATPaperJournalCheckpointRecovery.digest(r.reject { |k, _| k == "report_digest" })
  end
end

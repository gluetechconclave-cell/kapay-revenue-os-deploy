# frozen_string_literal: true
require "json"
require "minitest/autorun"
require_relative "../scripts/acat-forward-paper-engine"

class ForwardPaperEngineTest < Minitest::Test
  def fixture
    JSON.parse(File.read("tests/fixtures/acat-forward-paper-valid.json"))
  end

  def test_simulates_paper_fill_and_immutable_ledger
    report = ACAT::ForwardPaperEngine.run(fixture)
    assert_equal "paper_fill_simulated", report["decision"]
    assert_equal 1, report["fills"].length
    assert_equal 1, report["ledger_entries"].length
    assert_equal true, report.dig("ledger_entries", 0, "immutable")
    assert_in_delta 100.20, report.dig("fills", 0, "fill_price"), 0.0001
    assert_equal false, report.dig("authority", "real_order_created")
  end

  def test_rejects_live_mode
    input = fixture
    input["mode"] = "live"
    assert_equal "quarantine", ACAT::ForwardPaperEngine.run(input)["decision"]
  end

  def test_rejects_stale_market_data
    input = fixture
    input["market_observation"]["valid_until"] = input["as_of_ms"] - 1
    assert_equal "quarantine", ACAT::ForwardPaperEngine.run(input)["decision"]
  end

  def test_rejects_conflicting_market_data
    input = fixture
    input["market_observation"]["quality"]["conflict"] = true
    assert_equal "quarantine", ACAT::ForwardPaperEngine.run(input)["decision"]
  end

  def test_rejects_instrument_mismatch
    input = fixture
    input["paper_order"]["instrument_id"] = "OTHER"
    assert_equal "quarantine", ACAT::ForwardPaperEngine.run(input)["decision"]
  end

  def test_rejects_order_above_notional_limit
    input = fixture
    input["paper_order"]["quantity"] = 100.0
    assert_equal "quarantine", ACAT::ForwardPaperEngine.run(input)["decision"]
  end

  def test_limit_order_can_remain_unfilled
    input = fixture
    input["paper_order"]["type"] = "limit"
    input["paper_order"]["limit_price"] = 99.0
    report = ACAT::ForwardPaperEngine.run(input)
    assert_equal "paper_order_unfilled", report["decision"]
    assert_empty report["fills"]
  end

  def test_unknown_or_missing_market_data_never_becomes_zero
    input = fixture
    input["market_observation"].delete("ask")
    assert_equal "quarantine", ACAT::ForwardPaperEngine.run(input)["decision"]
  end

  def test_slippage_and_fee_are_explicit
    report = ACAT::ForwardPaperEngine.run(fixture)
    fill = report["fills"].first
    assert_operator fill["fill_price"], :>, fill["reference_price"]
    assert_operator fill["fee"], :>, 0
  end


  def test_rejects_out_of_range_fee_assumptions
    input = fixture
    input["limits"]["fee_bps"] = 10_000.0
    report = ACAT::ForwardPaperEngine.run(input)
    assert_equal "quarantine", report["decision"]
    assert_match(/invalid fee_bps/, report["reason"])
  end

  def test_no_live_authority_is_ever_reported
    report = ACAT::ForwardPaperEngine.run(fixture)
    report["authority"].each_value { |value| assert_equal false, value }
  end
end

# frozen_string_literal: true
require "minitest/autorun"
require_relative "../scripts/acat-testnet-execution-adapter"

class TestnetExecutionAdapterTest < Minitest::Test
  def input
    {
      "mode" => "testnet_simulation",
      "policy" => {
        "allowed_venues" => ["binance_spot_testnet"],
        "allowed_instruments" => ["BTCUSDT"],
        "allowed_sides" => ["buy", "sell"],
        "max_order_notional" => "1000",
        "max_fee" => "5"
      },
      "order" => {
        "client_order_id" => "acat-order-001",
        "venue" => "binance_spot_testnet",
        "instrument_id" => "BTCUSDT",
        "side" => "buy",
        "quantity" => "0.01",
        "limit_price" => "50000",
        "time_in_force" => "GTC"
      },
      "events" => [
        { "event_id" => "evt-1", "idempotency_key" => "idem-1", "sequence" => 1,
          "occurred_at_ms" => 1000, "type" => "status", "status" => "accepted",
          "exchange_order_id" => "sim-001" },
        { "event_id" => "evt-2", "idempotency_key" => "idem-2", "sequence" => 2,
          "occurred_at_ms" => 1100, "type" => "fill", "fill_id" => "fill-001",
          "quantity" => "0.01", "price" => "49990", "fee" => "0.5" },
        { "event_id" => "evt-3", "idempotency_key" => "idem-3", "sequence" => 3,
          "occurred_at_ms" => 1200, "type" => "status", "status" => "filled",
          "exchange_order_id" => "sim-001" }
      ]
    }
  end

  def test_reconciles_a_fully_filled_testnet_simulation
    report = ACAT::TestnetExecutionAdapter.run(input)
    assert_equal "reconciled", report["decision"]
    assert_equal "filled", report.dig("order", "status")
    assert_equal "0.01", report.dig("order", "filled_quantity")
    assert_equal "499.9", report.dig("order", "filled_notional")
    assert_equal false, report.dig("authority", "live_order_authorized")
    assert_equal false, report.dig("authority", "exchange_contacted")
  end

  def test_rejects_live_mode
    data = input
    data["mode"] = "live"
    report = ACAT::TestnetExecutionAdapter.run(data)
    assert_equal "quarantine", report["decision"]
    assert_match(/testnet_simulation/, report["reason"])
  end

  def test_rejects_venue_or_instrument_outside_allowlist
    data = input
    data["order"]["venue"] = "unapproved_venue"
    assert_match(/venue/, ACAT::TestnetExecutionAdapter.run(data)["reason"])
  end

  def test_quarantines_fill_quantity_above_requested_quantity
    data = input
    data["events"][1]["quantity"] = "0.02"
    report = ACAT::TestnetExecutionAdapter.run(data)
    assert_equal "quarantine", report["decision"]
    assert_match(/exceeds requested quantity/, report["reason"])
  end

  def test_quarantines_out_of_order_sequence
    data = input
    data["events"][2]["sequence"] = 1
    report = ACAT::TestnetExecutionAdapter.run(data)
    assert_equal "quarantine", report["decision"]
    assert_match(/sequence/, report["reason"])
  end

  def test_ignores_identical_duplicate_event_but_rejects_identity_collision
    data = input
    data["events"] << data["events"][0].dup
    assert_equal 1, ACAT::TestnetExecutionAdapter.run(data).dig("reconciliation", "duplicates_ignored")

    collision = input
    changed = collision["events"][0].merge("status" => "rejected")
    collision["events"] << changed
    assert_equal "quarantine", ACAT::TestnetExecutionAdapter.run(collision)["decision"]
  end

  def test_rejects_order_exceeding_notional_policy
    data = input
    data["order"]["quantity"] = "0.03"
    report = ACAT::TestnetExecutionAdapter.run(data)
    assert_equal "quarantine", report["decision"]
    assert_match(/max_order_notional/, report["reason"])
  end

  def test_rejects_filled_status_when_cumulative_fill_is_incomplete
    data = input
    data["events"][1]["quantity"] = "0.005"
    report = ACAT::TestnetExecutionAdapter.run(data)
    assert_equal "quarantine", report["decision"]
    assert_match(/filled status requires full quantity/, report["reason"])
  end
  def test_rejects_buy_fill_above_limit_price
    data = input
    data["events"][1]["price"] = "50001"
    report = ACAT::TestnetExecutionAdapter.run(data)
    assert_equal "quarantine", report["decision"]
    assert_match(/buy fill price exceeds limit_price/, report["reason"])
  end

  def test_rejects_sell_fill_below_limit_price
    data = input
    data["order"]["side"] = "sell"
    data["events"][1]["price"] = "49999"
    report = ACAT::TestnetExecutionAdapter.run(data)
    assert_equal "quarantine", report["decision"]
    assert_match(/sell fill price is below limit_price/, report["reason"])
  end

  def test_rejects_malformed_policy_allowlist
    data = input
    data["policy"]["allowed_venues"] = "binance_spot_testnet"
    report = ACAT::TestnetExecutionAdapter.run(data)
    assert_equal "quarantine", report["decision"]
    assert_match(/allowed_venues must be a non-empty array/, report["reason"])
  end

  def test_rejects_float_decimal_input
    data = input
    data["order"]["quantity"] = 0.01
    report = ACAT::TestnetExecutionAdapter.run(data)
    assert_equal "quarantine", report["decision"]
    assert_match(/decimal string or integer/, report["reason"])
  end

  def test_reconciles_partial_fill_without_claiming_full_completion
    data = input
    data["events"] = data["events"][0..1]
    data["events"][1]["quantity"] = "0.005"
    report = ACAT::TestnetExecutionAdapter.run(data)
    assert_equal "reconciled", report["decision"]
    assert_equal "partially_filled", report.dig("order", "status")
    assert_equal "0.005", report.dig("order", "remaining_quantity")
  end

  def test_rejects_cumulative_fee_above_policy
    data = input
    data["events"][1]["fee"] = "5.01"
    report = ACAT::TestnetExecutionAdapter.run(data)
    assert_equal "quarantine", report["decision"]
    assert_match(/max_fee exceeded/, report["reason"])
  end

end

#!/usr/bin/env ruby
# frozen_string_literal: true
require "json"
require "bigdecimal"
require_relative "acat-paper-journal-checkpoint-recovery"

module ACATPaperPortfolioLedger
  module_function
  DECIMAL = /\A(?:0|[1-9]\d*)(?:\.\d+)?\z/

  def canonical(value) = ACATPaperJournalCheckpointRecovery.canonical(value)
  def digest(value) = ACATPaperJournalCheckpointRecovery.digest(value)

  def decimal(value, positive: false)
    return nil unless value.is_a?(String) && value.match?(DECIMAL)
    number = BigDecimal(value)
    return nil if positive ? number <= 0 : number.negative?
    number
  rescue ArgumentError
    nil
  end

  def decimal_string(value)
    value.to_s("F").sub(/(\.\d*?)0+\z/, '\1').sub(/\.\z/, "").then { |s| s.empty? ? "0" : s }
  end

  def report(decision, reasons, body = {})
    out = {
      "schema" => "acat.paper-portfolio-ledger-report", "version" => 1,
      "decision" => decision, "reasons" => reasons.uniq.sort,
      "authority" => {
        "public_market_data_only" => true, "exchange_connected" => false,
        "account_stream_connected" => false, "credentials_accessed" => false,
        "order_api_connected" => false, "real_order_created" => false,
        "real_order_cancelled" => false, "funds_transferred" => false,
        "portfolio_written" => false, "database_written" => false,
        "live_mode_enabled" => false, "human_review_required" => true
      }
    }.merge(body)
    out["report_digest"] = digest(out)
    out
  end

  def evaluate(input)
    unless input.is_a?(Hash) && input["schema"] == "acat.paper-portfolio-ledger-request" && input["version"] == 1
      return report("quarantine", ["invalid_schema_or_version"])
    end

    stream_id = input["stream_id"]
    events = input["journal_events"]
    snapshot = input["storage_snapshot"]
    unless stream_id.is_a?(String) && !stream_id.strip.empty? &&
           events.is_a?(Array) && !events.empty? && events.length <= 5_000 &&
           snapshot.is_a?(Hash) && snapshot["events"].is_a?(Array) && snapshot["checkpoint"].is_a?(Hash)
      return report("quarantine", ["invalid_stream_journal_or_storage_snapshot"])
    end
    return report("quarantine", ["storage_snapshot_journal_mismatch"]) unless canonical(snapshot["events"]) == canonical(events)

    replay = ACATPaperJournalCheckpointRecovery.evaluate({
      "schema" => "acat.paper-journal-recovery-request", "version" => 1,
      "stream_id" => stream_id, "events" => events, "checkpoint" => snapshot["checkpoint"]
    })
    unless replay["decision"] == "paper_journal_replay_ready_for_human_review" && replay["checkpoint_verified"] == true
      return report("hold", ["journal_checkpoint_not_verified"], {
        "journal_decision" => replay["decision"], "journal_reasons" => replay["reasons"]
      })
    end

    opening = input["opening_balances"] || {}
    unless opening.is_a?(Hash) && opening.all? { |asset, amount| asset.is_a?(String) && !asset.strip.empty? && !decimal(amount).nil? }
      return report("quarantine", ["invalid_opening_balances"])
    end
    balances = opening.transform_values { |amount| decimal(amount) }
    positions = {}
    realized = Hash.new { |h, k| h[k] = BigDecimal("0") }
    fees = Hash.new { |h, k| h[k] = BigDecimal("0") }
    seen = {}
    fill_count = 0
    duplicate_count = 0

    events.each_with_index do |event, index|
      payload = event["payload"]
      next unless payload.is_a?(Hash) && payload["kind"] == "paper_fill"
      fill = payload["fill"]
      required = %w[fill_id order_id instrument_id base_asset quote_asset side quantity price fee fee_asset]
      string_fields = required - %w[quantity price fee]
      unless fill.is_a?(Hash) && required.all? { |key| fill.key?(key) } &&
             string_fields.all? { |key| fill[key].is_a?(String) && !fill[key].strip.empty? }
        return report("quarantine", ["malformed_fill_event_#{index}"])
      end

      qty = decimal(fill["quantity"], positive: true)
      price = decimal(fill["price"], positive: true)
      fee = decimal(fill["fee"])
      unless qty && price && fee && %w[buy sell].include?(fill["side"]) &&
             fill["base_asset"] != fill["quote_asset"] &&
             [fill["base_asset"], fill["quote_asset"]].include?(fill["fee_asset"])
        return report("quarantine", ["invalid_fill_values_#{index}"])
      end

      fill_hash = digest(fill)
      if seen.key?(fill["fill_id"])
        return report("quarantine", ["fill_id_collision"]) unless seen[fill["fill_id"]] == fill_hash
        duplicate_count += 1
        next
      end
      seen[fill["fill_id"]] = fill_hash

      base = fill["base_asset"]
      quote = fill["quote_asset"]
      instrument = fill["instrument_id"]
      pos = positions[instrument] ||= {
        "base_asset" => base, "quote_asset" => quote,
        "quantity" => BigDecimal("0"), "average_cost" => BigDecimal("0")
      }
      return report("quarantine", ["instrument_asset_identity_changed"]) unless pos["base_asset"] == base && pos["quote_asset"] == quote

      gross = qty * price
      fees[fill["fee_asset"]] += fee
      balances[base] ||= BigDecimal("0")
      balances[quote] ||= BigDecimal("0")

      if fill["side"] == "buy"
        net_qty = qty - (fill["fee_asset"] == base ? fee : BigDecimal("0"))
        return report("quarantine", ["base_fee_exceeds_buy_quantity"]) unless net_qty.positive?
        debit = gross + (fill["fee_asset"] == quote ? fee : BigDecimal("0"))
        return report("quarantine", ["insufficient_quote_balance"]) if balances[quote] < debit
        new_qty = pos["quantity"] + net_qty
        pos["average_cost"] = ((pos["quantity"] * pos["average_cost"]) + debit) / new_qty
        pos["quantity"] = new_qty
        balances[quote] -= debit
        balances[base] += net_qty
      else
        base_debit = qty + (fill["fee_asset"] == base ? fee : BigDecimal("0"))
        return report("quarantine", ["insufficient_position_quantity"]) if pos["quantity"] < base_debit
        return report("quarantine", ["insufficient_base_balance"]) if balances[base] < base_debit
        credit = gross - (fill["fee_asset"] == quote ? fee : BigDecimal("0"))
        return report("quarantine", ["fee_exceeds_sale_proceeds"]) if credit.negative?
        realized[quote] += credit - (pos["average_cost"] * base_debit)
        pos["quantity"] -= base_debit
        pos["average_cost"] = BigDecimal("0") if pos["quantity"].zero?
        balances[base] -= base_debit
        balances[quote] += credit
      end
      fill_count += 1
    end

    report("paper_portfolio_ledger_ready_for_human_review", [], {
      "stream_id" => stream_id, "journal_checkpoint_digest" => replay["checkpoint"]["checkpoint_digest"],
      "journal_event_count" => replay["accepted_event_count"], "fill_count" => fill_count,
      "duplicate_fill_count" => duplicate_count,
      "balances" => balances.keys.sort.to_h { |asset| [asset, decimal_string(balances[asset])] },
      "positions" => positions.keys.sort.to_h do |instrument|
        p = positions[instrument]
        [instrument, { "base_asset" => p["base_asset"], "quote_asset" => p["quote_asset"],
          "quantity" => decimal_string(p["quantity"]), "average_cost" => decimal_string(p["average_cost"]) }]
      end,
      "realized_pnl_by_quote_asset" => realized.keys.sort.to_h { |asset| [asset, decimal_string(realized[asset])] },
      "fees_by_asset" => fees.keys.sort.to_h { |asset| [asset, decimal_string(fees[asset])] },
      "unrealized_pnl" => nil, "unrealized_pnl_status" => "not_computed_no_verified_mark_snapshot",
      "storage_durability" => "not_attested_by_in_memory_reference_adapter",
      "human_review_required" => true
    })
  end
end

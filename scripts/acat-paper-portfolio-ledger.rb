#!/usr/bin/env ruby
# frozen_string_literal: true
require "json"
require "digest"
require "bigdecimal"

module ACAT
  module PaperPortfolioLedger
    module_function

    def canonical(value)
      case value
      when Hash then value.keys.sort.each_with_object({}) { |key, out| out[key] = canonical(value[key]) }
      when Array then value.map { |item| canonical(item) }
      else value
      end
    end

    def digest(value)
      "sha256:#{Digest::SHA256.hexdigest(JSON.generate(canonical(value)))}"
    end

    def decimal(value, field, positive: false, non_negative: false)
      raise ArgumentError, "#{field} must be a decimal string or integer" unless value.is_a?(String) || value.is_a?(Integer)
      number = BigDecimal(value.to_s)
      raise ArgumentError, "#{field} must be finite" unless number.finite?
      raise ArgumentError, "#{field} must be positive" if positive && !number.positive?
      raise ArgumentError, "#{field} must be non-negative" if non_negative && number.negative?
      number
    rescue ArgumentError
      raise
    rescue StandardError
      raise ArgumentError, "#{field} is invalid"
    end

    def amount(value)
      text = value.to_s("F")
      text.sub!(/(\.\d*?)0+\z/, '\1')
      text.sub!(/\.\z/, "")
      text.empty? || text == "-0" ? "0" : text
    end

    def authority
      {
        "exchange_contacted" => false, "credentials_accessed" => false,
        "real_order_created" => false, "real_order_cancelled" => false,
        "funds_transferred" => false, "database_written" => false,
        "live_mode_enabled" => false
      }
    end

    def reject(reason, portfolio_id = nil)
      report = {
        "schema" => "acat.paper-portfolio-ledger-report", "version" => 1,
        "decision" => "quarantine", "reason" => reason, "portfolio_id" => portfolio_id,
        "journal" => [], "duplicates_ignored" => [], "balances" => {}, "positions" => [],
        "pnl" => { "realized" => "0", "unrealized" => "0", "total" => "0" },
        "valuation" => { "cash" => "0", "marked_positions" => "0", "equity" => "0", "unmarked_position_count" => 0 },
        "reconciliation" => { "input_event_count" => 0, "applied_event_count" => 0, "duplicate_event_count" => 0, "journal_head" => "GENESIS", "balanced" => false },
        "authority" => authority
      }
      report["report_digest"] = digest(report)
      report
    end

    def run(input)
      return reject("input must be an object") unless input.is_a?(Hash)
      return reject("schema/version mismatch") unless input["schema"] == "acat.paper-portfolio-input" && input["version"] == 1
      return reject("mode must be exactly paper") unless input["mode"] == "paper"
      portfolio = input["portfolio"]
      return reject("portfolio must be an object") unless portfolio.is_a?(Hash)
      portfolio_id = portfolio["portfolio_id"]
      return reject("portfolio_id is required") unless portfolio_id.is_a?(String) && !portfolio_id.strip.empty?
      quote = portfolio["base_currency"]
      return reject("base_currency is required", portfolio_id) unless quote.is_a?(String) && quote.match?(/\A[A-Z0-9]{2,12}\z/)
      events = input["events"]
      return reject("events must be an array", portfolio_id) unless events.is_a?(Array)
      return reject("event count exceeds 10000", portfolio_id) if events.length > 10_000

      cash = { quote => decimal(portfolio.fetch("initial_cash", "0"), "initial_cash") }
      positions = {}
      seen_ids, seen_keys = {}, {}
      journal, duplicates = [], []
      previous_hash = "GENESIS"
      last_time = -1
      realized = BigDecimal("0")

      events.each_with_index do |event, index|
        raise ArgumentError, "event #{index} must be an object" unless event.is_a?(Hash)
        event_id, key = event.values_at("event_id", "idempotency_key")
        raise ArgumentError, "event #{index} requires event_id and idempotency_key" unless [event_id, key].all? { |v| v.is_a?(String) && !v.strip.empty? }
        event_digest = digest(event)
        if seen_ids.key?(event_id) || seen_keys.key?(key)
          prior = seen_ids[event_id] || seen_keys[key]
          if prior == event_digest
            duplicates << { "event_id" => event_id, "idempotency_key" => key, "event_digest" => event_digest }
            next
          end
          raise ArgumentError, "idempotency collision at event #{index}"
        end
        occurred_at = event["occurred_at_ms"]
        raise ArgumentError, "event #{index} occurred_at_ms must be a non-negative integer" unless occurred_at.is_a?(Integer) && occurred_at >= 0
        raise ArgumentError, "event time moved backwards at event #{index}" if occurred_at < last_time
        last_time = occurred_at

        effect = apply_event(event, cash, positions, quote)
        realized += effect.fetch("realized_pnl", BigDecimal("0"))
        body = {
          "sequence" => journal.length + 1, "event_id" => event_id,
          "idempotency_key" => key, "event_type" => event["type"],
          "occurred_at_ms" => occurred_at, "event_digest" => event_digest,
          "previous_hash" => previous_hash,
          "effect" => effect.transform_values { |v| v.is_a?(BigDecimal) ? amount(v) : v }
        }
        entry_hash = digest(body)
        journal << body.merge("entry_hash" => entry_hash)
        previous_hash = entry_hash
        seen_ids[event_id] = event_digest
        seen_keys[key] = event_digest
      end

      market_value = BigDecimal("0")
      unrealized = BigDecimal("0")
      position_rows = positions.keys.sort.map do |asset|
        p = positions.fetch(asset)
        value = p["mark_price"] ? p["quantity"] * p["mark_price"] : nil
        pnl = value ? value - p["cost_basis"] : nil
        market_value += value if value
        unrealized += pnl if pnl
        {
          "asset" => asset, "quantity" => amount(p["quantity"]),
          "average_cost" => amount(p["average_cost"]), "cost_basis" => amount(p["cost_basis"]),
          "mark_price" => p["mark_price"] ? amount(p["mark_price"]) : nil,
          "market_value" => value ? amount(value) : nil,
          "unrealized_pnl" => pnl ? amount(pnl) : nil,
          "mark_status" => p["mark_price"] ? "marked" : "unmarked"
        }
      end
      cash_balance = cash.fetch(quote, BigDecimal("0"))
      report = {
        "schema" => "acat.paper-portfolio-ledger-report", "version" => 1,
        "decision" => "reconciled", "portfolio_id" => portfolio_id, "base_currency" => quote,
        "journal" => journal, "duplicates_ignored" => duplicates,
        "balances" => cash.transform_values { |v| amount(v) }, "positions" => position_rows,
        "pnl" => { "realized" => amount(realized), "unrealized" => amount(unrealized), "total" => amount(realized + unrealized) },
        "valuation" => {
          "cash" => amount(cash_balance), "marked_positions" => amount(market_value),
          "equity" => amount(cash_balance + market_value),
          "unmarked_position_count" => position_rows.count { |row| row["mark_status"] == "unmarked" }
        },
        "reconciliation" => {
          "input_event_count" => events.length, "applied_event_count" => journal.length,
          "duplicate_event_count" => duplicates.length, "journal_head" => previous_hash, "balanced" => true
        },
        "authority" => authority
      }
      report["report_digest"] = digest(report)
      report
    rescue KeyError => error
      reject("missing field: #{error.key}", portfolio_id)
    rescue ArgumentError => error
      reject(error.message, portfolio_id)
    end

    def apply_event(event, cash, positions, quote)
      case event["type"]
      when "fill" then apply_fill(event, cash, positions, quote)
      when "funding" then apply_funding(event, cash, quote)
      when "mark" then apply_mark(event, positions, quote)
      else raise ArgumentError, "unsupported event type: #{event['type']}"
      end
    end

    def apply_fill(event, cash, positions, quote)
      asset = event["base_asset"]
      raise ArgumentError, "fill base_asset is invalid" unless asset.is_a?(String) && asset.match?(/\A[A-Z0-9]{2,20}\z/)
      raise ArgumentError, "fill quote_asset must equal portfolio base_currency" unless event["quote_asset"] == quote
      side = event["side"]
      raise ArgumentError, "fill side must be buy or sell" unless %w[buy sell].include?(side)
      quantity = decimal(event["quantity"], "fill quantity", positive: true)
      price = decimal(event["price"], "fill price", positive: true)
      fee = decimal(event.fetch("fee", "0"), "fill fee", non_negative: true)
      raise ArgumentError, "fill fee_currency must equal portfolio base_currency" unless event.fetch("fee_currency", quote) == quote
      notional = quantity * price
      position = (positions[asset] ||= { "quantity" => BigDecimal("0"), "cost_basis" => BigDecimal("0"), "average_cost" => BigDecimal("0"), "mark_price" => nil })
      if side == "buy"
        total = notional + fee
        raise ArgumentError, "insufficient #{quote} cash for buy fill" if cash.fetch(quote, BigDecimal("0")) < total
        cash[quote] -= total
        position["quantity"] += quantity
        position["cost_basis"] += total
        position["average_cost"] = position["cost_basis"] / position["quantity"]
        realized = BigDecimal("0")
      else
        raise ArgumentError, "insufficient #{asset} position for sell fill" if position["quantity"] < quantity
        proceeds = notional - fee
        cash[quote] = cash.fetch(quote, BigDecimal("0")) + proceeds
        cost = position["average_cost"] * quantity
        realized = proceeds - cost
        position["quantity"] -= quantity
        position["cost_basis"] -= cost
        if position["quantity"].zero?
          position["cost_basis"] = BigDecimal("0")
          position["average_cost"] = BigDecimal("0")
        else
          position["average_cost"] = position["cost_basis"] / position["quantity"]
        end
      end
      {
        "asset" => asset, "side" => side, "quantity" => quantity, "price" => price,
        "notional" => notional, "fee" => fee,
        "cash_delta" => side == "buy" ? -(notional + fee) : notional - fee,
        "position_quantity_after" => position["quantity"], "realized_pnl" => realized
      }
    end

    def apply_funding(event, cash, quote)
      raise ArgumentError, "funding asset must equal portfolio base_currency" unless event["asset"] == quote
      value = decimal(event["amount"], "funding amount")
      cash[quote] = cash.fetch(quote, BigDecimal("0")) + value
      { "asset" => quote, "amount" => value, "cash_delta" => value, "realized_pnl" => BigDecimal("0") }
    end

    def apply_mark(event, positions, quote)
      asset = event["base_asset"]
      raise ArgumentError, "mark base_asset is invalid" unless asset.is_a?(String) && asset.match?(/\A[A-Z0-9]{2,20}\z/)
      raise ArgumentError, "mark quote_asset must equal portfolio base_currency" unless event["quote_asset"] == quote
      price = decimal(event["price"], "mark price", positive: true)
      position = positions[asset]
      raise ArgumentError, "cannot mark an unknown position" unless position && position["quantity"].positive?
      previous = position["mark_price"]
      position["mark_price"] = price
      { "asset" => asset, "mark_price" => price, "previous_mark_price" => previous, "realized_pnl" => BigDecimal("0") }
    end
  end
end

if $PROGRAM_NAME == __FILE__
  begin
    puts JSON.pretty_generate(ACAT::PaperPortfolioLedger.run(JSON.parse(STDIN.read)))
  rescue StandardError => error
    warn({ "error" => error.class.name, "message" => error.message }.to_json)
    exit 1
  end
end

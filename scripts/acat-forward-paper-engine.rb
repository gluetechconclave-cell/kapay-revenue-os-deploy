#!/usr/bin/env ruby
# frozen_string_literal: true

require "json"
require "digest"

module ACAT
  module ForwardPaperEngine
    module_function

    def reject!(reason, quarantine: false)
      {
        "schema" => "acat.forward-paper-report",
        "version" => 1,
        "mode" => "paper",
        "decision" => quarantine ? "quarantine" : "hold",
        "reason" => reason,
        "fills" => [],
        "ledger_entries" => [],
        "authority" => authority
      }
    end

    def authority
      {
        "exchange_contacted" => false,
        "credentials_accessed" => false,
        "real_order_created" => false,
        "real_order_cancelled" => false,
        "funds_transferred" => false,
        "live_mode_enabled" => false
      }
    end

    def run(input)
      return reject!("input must be an object", quarantine: true) unless input.is_a?(Hash)
      return reject!("mode must be exactly paper", quarantine: true) unless input["mode"] == "paper"

      event = input["market_observation"]
      order = input["paper_order"]
      limits = input["limits"] || {}
      return reject!("market_observation and paper_order are required", quarantine: true) unless event.is_a?(Hash) && order.is_a?(Hash)

      required = %w[event_id provider_id venue market_type instrument_id event_time received_at valid_until quality bid ask quote_currency]
      missing = required.reject { |key| event.key?(key) && !event[key].nil? }
      return reject!("missing market fields: #{missing.join(', ')}", quarantine: true) unless missing.empty?
      return reject!("market observation is not accepted", quarantine: true) unless event.dig("quality", "status") == "accepted"
      return reject!("market observation has unresolved conflict", quarantine: true) if event.dig("quality", "conflict") == true

      now_ms = input["as_of_ms"]
      return reject!("as_of_ms must be a non-negative integer", quarantine: true) unless now_ms.is_a?(Integer) && now_ms >= 0
      event_time = event["event_time"]
      received_at = event["received_at"]
      valid_until = event["valid_until"]
      return reject!("invalid market timestamps", quarantine: true) unless [event_time, received_at, valid_until].all? { |v| v.is_a?(Integer) && v >= 0 }
      return reject!("future-dated market observation", quarantine: true) if event_time > now_ms || received_at > now_ms
      return reject!("market observation expired", quarantine: true) if valid_until < now_ms

      bid = positive_number(event["bid"])
      ask = positive_number(event["ask"])
      return reject!("invalid bid/ask", quarantine: true) unless bid && ask && ask >= bid
      return reject!("invalid order", quarantine: true) unless valid_order?(order)
      return reject!("instrument mismatch", quarantine: true) unless order["instrument_id"] == event["instrument_id"]
      return reject!("missing idempotency key", quarantine: true) if order["idempotency_key"].to_s.empty?

      quantity = order["quantity"].to_f
      reference = order["side"] == "buy" ? ask : bid
      limit_price = order["limit_price"]
      if order["type"] == "limit"
        return reject!("invalid limit_price", quarantine: true) unless positive_number(limit_price)
        marketable = order["side"] == "buy" ? limit_price >= ask : limit_price <= bid
        return report_no_fill("limit order not marketable", event, order) unless marketable
      end

      slippage_bps = bounded_number(limits["slippage_bps"], 0.0, 500.0, 0.0)
      fee_bps = bounded_number(limits["fee_bps"], 0.0, 500.0, 0.0)
      return reject!("invalid fee_bps or slippage_bps", quarantine: true) unless slippage_bps && fee_bps
      max_order_notional = positive_number(limits["max_order_notional"])
      return reject!("max_order_notional must be configured", quarantine: true) unless max_order_notional

      base_notional = reference * quantity
      return reject!("order exceeds max_order_notional", quarantine: true) if base_notional > max_order_notional

      adverse = slippage_bps / 10_000.0
      fill_price = order["side"] == "buy" ? reference * (1.0 + adverse) : reference * (1.0 - adverse)
      notional = fill_price * quantity
      fee = notional * fee_bps / 10_000.0
      return reject!("simulated fill exceeds max_order_notional after slippage", quarantine: true) if notional > max_order_notional
      fill = {
        "fill_id" => Digest::SHA256.hexdigest([order["idempotency_key"], event["event_id"], fill_price, quantity].join("|")),
        "instrument_id" => event["instrument_id"],
        "side" => order["side"],
        "quantity" => quantity,
        "reference_price" => reference,
        "fill_price" => fill_price,
        "notional" => notional,
        "fee" => fee,
        "quote_currency" => event["quote_currency"],
        "assumptions" => { "slippage_bps" => slippage_bps, "fee_bps" => fee_bps, "fill_model" => "top_of_book_conservative_v1" }
      }
      ledger = {
        "entry_id" => Digest::SHA256.hexdigest("paper-ledger|#{fill['fill_id']}"),
        "entry_type" => "simulated_fill",
        "idempotency_key" => order["idempotency_key"],
        "source_event_id" => event["event_id"],
        "fill_id" => fill["fill_id"],
        "immutable" => true
      }
      report = {
        "schema" => "acat.forward-paper-report",
        "version" => 1,
        "mode" => "paper",
        "decision" => "paper_fill_simulated",
        "market_event_id" => event["event_id"],
        "instrument_id" => event["instrument_id"],
        "fills" => [fill],
        "ledger_entries" => [ledger],
        "authority" => authority
      }
      report["report_digest"] = Digest::SHA256.hexdigest(JSON.generate(report))
      report
    end

    def report_no_fill(reason, event, order)
      report = {
        "schema" => "acat.forward-paper-report",
        "version" => 1,
        "mode" => "paper",
        "decision" => "paper_order_unfilled",
        "reason" => reason,
        "market_event_id" => event["event_id"],
        "instrument_id" => event["instrument_id"],
        "fills" => [],
        "ledger_entries" => [],
        "authority" => authority
      }
      report["report_digest"] = Digest::SHA256.hexdigest(JSON.generate(report))
      report
    end

    def valid_order?(order)
      order["mode"] == "paper" &&
        %w[buy sell].include?(order["side"]) &&
        %w[market limit].include?(order["type"]) &&
        positive_number(order["quantity"]) &&
        !order["idempotency_key"].to_s.empty? &&
        !order["instrument_id"].to_s.empty?
    end

    def positive_number(value)
      number = Float(value)
      number.finite? && number.positive? ? number : nil
    rescue ArgumentError, TypeError
      nil
    end

    def bounded_number(value, min, max, fallback)
      number = value.nil? ? fallback : Float(value)
      return nil unless number.finite? && number >= min && number <= max
      number
    rescue ArgumentError, TypeError
      nil
    end
  end
end

if $PROGRAM_NAME == __FILE__
  begin
    input = JSON.parse(File.read(ARGV.fetch(0)))
    puts JSON.pretty_generate(ACAT::ForwardPaperEngine.run(input))
  rescue StandardError => e
    warn "paper engine input error: #{e.class}: #{e.message}"
    exit 2
  end
end

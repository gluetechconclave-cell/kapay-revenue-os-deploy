#!/usr/bin/env ruby
# frozen_string_literal: true
require "json"
require_relative "acat-forward-paper-engine"
require_relative "acat-paper-portfolio-ledger"

module ACAT
  module PaperTradingCycle
    module_function

    def authority
      {
        "exchange_contacted" => false, "credentials_accessed" => false,
        "real_order_created" => false, "real_order_cancelled" => false,
        "funds_transferred" => false, "database_written" => false,
        "live_mode_enabled" => false
      }
    end

    def reject(reason)
      { "schema" => "acat.paper-trading-cycle-report", "version" => 1,
        "decision" => "quarantine", "reason" => reason, "paper_engine" => nil,
        "portfolio_ledger" => nil, "authority" => authority }
    end

    def run(input)
      return reject("input must be an object") unless input.is_a?(Hash)
      return reject("mode must be exactly paper") unless input["mode"] == "paper"
      intent = input["strategy_intent"]
      return reject("approved strategy_intent is required") unless intent.is_a?(Hash)
      required = %w[strategy_id strategy_version approval_ref order_idempotency_key instrument_id side approval_state]
      missing = required.reject { |key| intent[key].is_a?(String) && !intent[key].strip.empty? }
      return reject("strategy intent fields missing: #{missing.join(', ')}") unless missing.empty?
      return reject("strategy intent is not approved") unless intent["approval_state"] == "approved"

      order = input["paper_order"]
      return reject("paper_order is required") unless order.is_a?(Hash) && order["mode"] == "paper"
      %w[idempotency_key instrument_id side].each do |field|
        return reject("strategy intent/order mismatch: #{field}") unless order[field] == intent[field == "idempotency_key" ? "order_idempotency_key" : field]
      end
      return reject("strategy intent quantity mismatch") unless BigDecimal(order.fetch("quantity").to_s) == BigDecimal(intent.fetch("quantity").to_s)
      return reject("strategy intent quantity missing") unless intent.key?("quantity")

      engine_input = {
        "mode" => "paper", "as_of_ms" => input["as_of_ms"],
        "market_observation" => input["market_observation"],
        "paper_order" => order, "limits" => input["limits"]
      }
      engine_report = ForwardPaperEngine.run(engine_input)
      prior_events = input.fetch("prior_events", [])
      return reject("prior_events must be an array") unless prior_events.is_a?(Array)
      portfolio = input["portfolio"]
      return reject("portfolio must be an object") unless portfolio.is_a?(Hash)

      appended = []
      if engine_report["decision"] == "paper_fill_simulated"
        instrument = order["instrument_id"].to_s.split(":").last
        base_asset, quote_asset = instrument.split("/", 2)
        return reject("instrument_id must end in BASE/QUOTE") unless base_asset && quote_asset
        return reject("instrument quote does not match portfolio base_currency") unless quote_asset == portfolio["base_currency"]
        fills = engine_report["fills"]
        entries = engine_report["ledger_entries"]
        return reject("paper engine fill/ledger count mismatch") unless fills.length == entries.length
        fills.each_with_index do |fill, index|
          ledger_entry = entries[index]
          appended << {
            "type" => "fill", "event_id" => fill.fetch("fill_id"),
            "idempotency_key" => ledger_entry.fetch("entry_id"),
            "occurred_at_ms" => input.fetch("as_of_ms"),
            "base_asset" => base_asset, "quote_asset" => quote_asset,
            "side" => fill.fetch("side"), "quantity" => fill.fetch("quantity").to_s,
            "price" => fill.fetch("fill_price").to_s, "fee" => fill.fetch("fee").to_s,
            "fee_currency" => quote_asset, "order_id" => intent["order_idempotency_key"]
          }
        end
      elsif engine_report["decision"] == "paper_order_unfilled"
        # A valid, non-marketable limit order is a no-fill result, not a failure.
      else
        return reject("paper engine rejected intent: #{engine_report['reason']}")
      end

      ledger_input = {
        "schema" => "acat.paper-portfolio-input", "version" => 1, "mode" => "paper",
        "portfolio" => portfolio, "events" => prior_events + appended
      }
      ledger_report = PaperPortfolioLedger.run(ledger_input)
      return {
        "schema" => "acat.paper-trading-cycle-report", "version" => 1,
        "decision" => "quarantine", "reason" => ledger_report["reason"],
        "paper_engine" => engine_report, "portfolio_ledger" => ledger_report,
        "authority" => authority
      } unless ledger_report["decision"] == "reconciled"

      {
        "schema" => "acat.paper-trading-cycle-report", "version" => 1,
        "decision" => engine_report["decision"] == "paper_fill_simulated" ? "paper_cycle_reconciled" : "paper_no_fill",
        "strategy" => { "strategy_id" => intent["strategy_id"], "strategy_version" => intent["strategy_version"], "approval_ref" => intent["approval_ref"] },
        "paper_engine" => engine_report, "portfolio_ledger" => ledger_report,
        "new_ledger_event_count" => appended.length, "authority" => authority
      }
    rescue KeyError => error
      reject("missing field: #{error.key}")
    rescue ArgumentError, TypeError => error
      reject("invalid input: #{error.message}")
    end
  end
end

if $PROGRAM_NAME == __FILE__
  begin
    puts JSON.pretty_generate(ACAT::PaperTradingCycle.run(JSON.parse(STDIN.read)))
  rescue StandardError => error
    warn({ "error" => error.class.name, "message" => error.message }.to_json)
    exit 1
  end
end

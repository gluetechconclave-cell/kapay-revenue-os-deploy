#!/usr/bin/env ruby
# frozen_string_literal: true
require "json"
require_relative "acat-strategy-risk-authority"
require_relative "acat-paper-trading-cycle"
require_relative "acat-paper-portfolio-ledger"

module ACAT
  module GovernedPaperCycle
    module_function
    def run(input)
      return { "decision" => "deny", "reason" => "mode must be exactly paper" } unless input.is_a?(Hash) && input["mode"] == "paper"
      return { "decision" => "deny", "reason" => "portfolio and prior_events are required" } unless input["portfolio"].is_a?(Hash) && input["prior_events"].is_a?(Array)
      ledger = PaperPortfolioLedger.run({
        "schema" => "acat.paper-portfolio-input", "version" => 1, "mode" => "paper",
        "portfolio" => input["portfolio"], "events" => input["prior_events"]
      })
      risk_input = input.slice("mode", "risk_policy", "strategy_intent", "market_observation", "paper_order", "risk_context", "as_of_ms", "portfolio")
      risk_input["portfolio_ledger"] = ledger
      # The strategy intent is the exact decimal source for risk math; the legacy
      # paper-engine fixture may carry a JSON float, so normalize only this
      # risk-evaluation copy after the cycle's own intent/order consistency check.
      risk_input["paper_order"] = input["paper_order"].merge("quantity" => input.dig("strategy_intent", "quantity")) if input["paper_order"].is_a?(Hash) && input["strategy_intent"].is_a?(Hash)
      if input["market_observation"].is_a?(Hash)
        risk_input["market_observation"] = input["market_observation"].merge(
          "bid" => input["market_observation"]["bid"].to_s,
          "ask" => input["market_observation"]["ask"].to_s
        )
      end
      risk = StrategyRiskAuthority.evaluate(risk_input)
      unless risk["decision"] == "allow_paper_only"
        return { "schema" => "acat.governed-paper-cycle-report", "version" => 1,
          "decision" => "risk_denied", "risk_decision" => risk, "paper_cycle" => nil,
          "authority" => risk["authority"] || {} }
      end
      cycle_input = input.slice("mode", "strategy_intent", "market_observation", "paper_order", "as_of_ms", "limits", "prior_events", "portfolio")
      paper = PaperTradingCycle.run(cycle_input)
      {
        "schema" => "acat.governed-paper-cycle-report", "version" => 1,
        "decision" => paper["decision"] == "paper_cycle_reconciled" || paper["decision"] == "paper_no_fill" ? paper["decision"] : "paper_cycle_quarantined",
        "risk_decision" => risk, "paper_cycle" => paper,
        "authority" => { "strategy_generated" => false, "paper_only" => true,
          "live_order_authorized" => false, "exchange_contacted" => false,
          "credentials_accessed" => false, "funds_transferred" => false }
      }
    end
  end
end

if $PROGRAM_NAME == __FILE__
  begin
    puts JSON.pretty_generate(ACAT::GovernedPaperCycle.run(JSON.parse(STDIN.read)))
  rescue StandardError => error
    warn({ "error" => error.class.name, "message" => error.message }.to_json)
    exit 1
  end
end

#!/usr/bin/env ruby
# frozen_string_literal: true
require "json"
require "digest"
require "bigdecimal"

module ACAT
  module StrategyRiskAuthority
    module_function

    REQUIRED_POLICY = %w[policy_id policy_version status kill_switch max_order_notional max_position_notional max_gross_exposure max_daily_loss max_drawdown_pct max_spread_bps max_observation_age_ms max_open_positions allowed_instruments allowed_sides].freeze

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

    def decimal(value, name, positive: false, non_negative: false)
      raise ArgumentError, "#{name} must be a decimal string or integer" unless value.is_a?(String) || value.is_a?(Integer)
      number = BigDecimal(value.to_s)
      raise ArgumentError, "#{name} must be finite" unless number.finite?
      raise ArgumentError, "#{name} must be positive" if positive && !number.positive?
      raise ArgumentError, "#{name} must be non-negative" if non_negative && number.negative?
      number
    rescue ArgumentError
      raise
    rescue StandardError
      raise ArgumentError, "#{name} is invalid"
    end

    def deny(reason, policy_digest = nil)
      report = {
        "schema" => "acat.strategy-risk-decision", "version" => 1,
        "decision" => "deny", "reason" => reason, "policy_digest" => policy_digest,
        "authority" => { "strategy_generated" => false, "paper_order_authorized" => false,
          "live_order_authorized" => false, "exchange_contacted" => false,
          "credentials_accessed" => false, "funds_transferred" => false }
      }
      report["decision_digest"] = digest(report)
      report
    end

    def evaluate(input)
      return deny("input must be an object") unless input.is_a?(Hash)
      return deny("mode must be exactly paper") unless input["mode"] == "paper"
      policy = input["risk_policy"]
      return deny("risk_policy is required") unless policy.is_a?(Hash)
      missing = REQUIRED_POLICY.reject { |key| policy.key?(key) }
      return deny("risk policy fields missing: #{missing.join(', ')}") unless missing.empty?
      policy_digest = digest(policy)
      return deny("risk policy is not active", policy_digest) unless policy["status"] == "active"
      return deny("risk kill switch is engaged", policy_digest) unless policy["kill_switch"] == false
      return deny("allowed_instruments must be a non-empty array", policy_digest) unless policy["allowed_instruments"].is_a?(Array) && !policy["allowed_instruments"].empty?
      return deny("allowed_sides must be a non-empty array", policy_digest) unless policy["allowed_sides"].is_a?(Array) && !policy["allowed_sides"].empty?

      intent = input["strategy_intent"]
      event = input["market_observation"]
      order = input["paper_order"]
      context = input["risk_context"]
      return deny("strategy_intent, market_observation, paper_order and risk_context are required", policy_digest) unless [intent, event, order, context].all? { |v| v.is_a?(Hash) }
      return deny("strategy intent is not approved", policy_digest) unless intent["approval_state"] == "approved"
      return deny("strategy intent/order mismatch", policy_digest) unless
        intent["order_idempotency_key"] == order["idempotency_key"] &&
        intent["instrument_id"] == order["instrument_id"] &&
        intent["side"] == order["side"] &&
        decimal(intent["quantity"], "intent quantity", positive: true) == decimal(order["quantity"], "order quantity", positive: true)
      return deny("instrument is not allowlisted", policy_digest) unless policy["allowed_instruments"].include?(intent["instrument_id"])
      return deny("side is not allowlisted", policy_digest) unless policy["allowed_sides"].include?(intent["side"])
      return deny("market observation instrument mismatch", policy_digest) unless event["instrument_id"] == intent["instrument_id"]
      return deny("market observation is not accepted", policy_digest) unless event.dig("quality", "status") == "accepted" && event.dig("quality", "conflict") == false

      now_ms = input["as_of_ms"]
      return deny("as_of_ms must be a non-negative integer", policy_digest) unless now_ms.is_a?(Integer) && now_ms >= 0
      return deny("market observation timestamps are invalid", policy_digest) unless [event["received_at"], event["valid_until"]].all? { |v| v.is_a?(Integer) && v >= 0 }
      age = now_ms - event["received_at"]
      return deny("market observation is from the future", policy_digest) if age.negative?
      return deny("market observation expired", policy_digest) if event["valid_until"] < now_ms
      return deny("market observation exceeds freshness limit", policy_digest) if age > Integer(policy["max_observation_age_ms"])

      bid = decimal(event["bid"], "bid", positive: true)
      ask = decimal(event["ask"], "ask", positive: true)
      return deny("crossed or invalid market", policy_digest) if ask < bid
      spread_bps = ((ask - bid) / ((ask + bid) / 2)) * 10_000
      return deny("spread exceeds policy", policy_digest) if spread_bps > decimal(policy["max_spread_bps"], "max_spread_bps", non_negative: true)

      quantity = decimal(intent["quantity"], "intent quantity", positive: true)
      price = intent["side"] == "buy" ? ask : bid
      notional = price * quantity
      return deny("order exceeds max_order_notional", policy_digest) if notional > decimal(policy["max_order_notional"], "max_order_notional", positive: true)

      portfolio = input["portfolio"]
      ledger = input["portfolio_ledger"]
      return deny("portfolio and reconciled portfolio_ledger are required", policy_digest) unless portfolio.is_a?(Hash) && ledger.is_a?(Hash)
      return deny("portfolio ledger is not reconciled", policy_digest) unless ledger["decision"] == "reconciled" && ledger.dig("reconciliation", "balanced") == true
      return deny("unmarked positions prevent exposure assessment", policy_digest) unless ledger.dig("valuation", "unmarked_position_count") == 0
      equity = decimal(ledger.dig("valuation", "equity"), "portfolio equity", positive: true)
      cash = decimal(ledger.dig("valuation", "cash"), "portfolio cash", non_negative: true)
      return deny("portfolio has no positive equity", policy_digest) unless equity.positive?

      base_asset = intent["instrument_id"].to_s.split(":").last.to_s.split("/", 2).first
      existing = Array(ledger["positions"]).find { |p| p["asset"] == base_asset }
      current_qty = existing ? decimal(existing["quantity"], "position quantity", non_negative: true) : BigDecimal("0")
      current_mark = existing && existing["mark_price"] ? decimal(existing["mark_price"], "position mark", positive: true) : price
      projected_qty = intent["side"] == "buy" ? current_qty + quantity : current_qty - quantity
      return deny("sell intent exceeds current paper position", policy_digest) if projected_qty.negative?
      projected_position_value = projected_qty * price
      return deny("projected position exceeds max_position_notional", policy_digest) if projected_position_value > decimal(policy["max_position_notional"], "max_position_notional", positive: true)

      current_exposure = decimal(ledger.dig("valuation", "marked_positions"), "marked exposure", non_negative: true)
      projected_exposure = intent["side"] == "buy" ? current_exposure + notional : [current_exposure - (quantity * current_mark), BigDecimal("0")].max
      max_exposure = decimal(policy["max_gross_exposure"], "max_gross_exposure", positive: true)
      return deny("projected gross exposure exceeds policy", policy_digest) if projected_exposure > max_exposure
      exposure_pct = (projected_exposure / equity) * 100
      return deny("projected portfolio exposure percentage exceeds policy", policy_digest) if exposure_pct > decimal(policy.fetch("max_portfolio_exposure_pct", "100"), "max_portfolio_exposure_pct", positive: true)

      daily_pnl = decimal(context["daily_realized_pnl"], "daily_realized_pnl")
      daily_loss = daily_pnl.negative? ? -daily_pnl : BigDecimal("0")
      return deny("daily loss limit reached", policy_digest) if daily_loss >= decimal(policy["max_daily_loss"], "max_daily_loss", positive: true)
      peak_equity = decimal(context["peak_equity"], "peak_equity", positive: true)
      drawdown_pct = ((peak_equity - equity) / peak_equity) * 100
      drawdown_pct = BigDecimal("0") if drawdown_pct.negative?
      return deny("maximum drawdown exceeded", policy_digest) if drawdown_pct >= decimal(policy["max_drawdown_pct"], "max_drawdown_pct", positive: true)
      open_positions = Integer(context["open_positions_count"])
      return deny("open position count limit reached", policy_digest) if open_positions > Integer(policy["max_open_positions"])

      report = {
        "schema" => "acat.strategy-risk-decision", "version" => 1,
        "decision" => "allow_paper_only", "reason" => "all configured paper risk checks passed",
        "policy_id" => policy["policy_id"], "policy_version" => policy["policy_version"],
        "policy_digest" => policy_digest, "strategy_id" => intent["strategy_id"],
        "strategy_version" => intent["strategy_version"], "instrument_id" => intent["instrument_id"],
        "side" => intent["side"], "quantity" => quantity.to_s("F"), "order_notional" => notional.to_s("F"),
        "spread_bps" => spread_bps.to_s("F"), "observation_age_ms" => age,
        "projected_position_notional" => projected_position_value.to_s("F"),
        "projected_gross_exposure" => projected_exposure.to_s("F"),
        "projected_exposure_pct" => exposure_pct.to_s("F"),
        "daily_loss" => daily_loss.to_s("F"), "drawdown_pct" => drawdown_pct.to_s("F"),
        "authority" => { "strategy_generated" => false, "paper_order_authorized" => true,
          "live_order_authorized" => false, "exchange_contacted" => false,
          "credentials_accessed" => false, "funds_transferred" => false }
      }
      report["decision_digest"] = digest(report)
      report
    rescue KeyError => error
      deny("missing field: #{error.key}", policy_digest)
    rescue ArgumentError, TypeError => error
      deny("invalid risk input: #{error.message}", policy_digest)
    end
  end
end

if $PROGRAM_NAME == __FILE__
  begin
    puts JSON.pretty_generate(ACAT::StrategyRiskAuthority.evaluate(JSON.parse(STDIN.read)))
  rescue StandardError => error
    warn({ "error" => error.class.name, "message" => error.message }.to_json)
    exit 1
  end
end

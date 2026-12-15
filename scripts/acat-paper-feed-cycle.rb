#!/usr/bin/env ruby
# frozen_string_literal: true

require "json"
require_relative "acat-market-observation-adapter"

captured_at_ms = Integer(ENV.fetch("ACAT_CAPTURED_AT_MS", (Time.now.to_f * 1000).to_i.to_s), 10)
raw = JSON.parse(STDIN.read)
input = {
  "source" => {
    "provider_id" => "binance.public.rest",
    "venue" => "binance",
    "market_type" => "spot",
    "instrument_id" => "binance:spot:BTC/USDT",
    "symbol_native" => "BTCUSDT",
    "quote_currency" => "USDT",
    "provider_api_version" => "spot-rest-v3"
  },
  "received_at_ms" => captured_at_ms,
  "as_of_ms" => captured_at_ms,
  "observation_time_ms" => captured_at_ms,
  "ttl_ms" => 15_000,
  "timestamp_basis" => "client_observed_snapshot",
  "correlation_id" => ENV.fetch("GITHUB_RUN_ID", "manual-paper-feed"),
  "payload" => raw
}
event = ACAT::MarketObservationAdapter.normalize(input)
report = {
  "schema" => "acat.paper-feed-cycle",
  "schema_version" => 1,
  "mode" => "paper_observation",
  "provider" => "binance.public.rest",
  "instrument_id" => "binance:spot:BTC/USDT",
  "captured_at_ms" => captured_at_ms,
  "market_observation" => event,
  "paper_engine" => {
    "status" => event["accepted"] ? "awaiting_strategy_intent" : "quarantined",
    "decision" => "no_order_without_approved_strategy_intent",
    "order_created" => false,
    "simulated_fill_created" => false,
    "ledger_persisted" => false
  },
  "authority" => {
    "exchange_account_accessed" => false,
    "credentials_accessed" => false,
    "live_order_created" => false,
    "live_order_cancelled" => false,
    "funds_transferred" => false,
    "withdrawal_requested" => false
  }
}
puts JSON.pretty_generate(report)
exit(event["accepted"] ? 0 : 1)

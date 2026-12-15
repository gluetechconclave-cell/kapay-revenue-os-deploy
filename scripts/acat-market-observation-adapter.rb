#!/usr/bin/env ruby
# frozen_string_literal: true

require "json"
require "digest"

module ACAT
  module MarketObservationAdapter
    module_function

    SUPPORTED_INSTRUMENTS = { "BTCUSDT" => ["binance:spot:BTC/USDT", "USDT"] }.freeze

    def quarantine(reason)
      { "schema" => "acat.market-observation", "schema_version" => 1,
        "quality" => { "status" => "quarantined", "warnings" => [reason] },
        "accepted" => false }
    end

    def positive(value)
      number = Float(value)
      number.finite? && number.positive? ? number : nil
    rescue ArgumentError, TypeError
      nil
    end

    def normalize(input)
      return quarantine("input must be an object") unless input.is_a?(Hash)
      meta = input["source"]
      payload = input["payload"]
      return quarantine("source and payload are required") unless meta.is_a?(Hash) && payload.is_a?(Hash)

      provider = meta["provider_id"]
      venue = meta["venue"]
      market = meta["market_type"]
      instrument = meta["instrument_id"]
      symbol = meta["symbol_native"]
      return quarantine("unsupported source identity") unless provider == "binance.public.rest" && venue == "binance" && market == "spot"
      return quarantine("missing canonical instrument mapping") if [instrument, symbol].any? { |v| v.to_s.empty? }
      mapping = SUPPORTED_INSTRUMENTS[symbol]
      return quarantine("unsupported canonical instrument mapping") unless mapping && mapping[0] == instrument && mapping[1] == meta["quote_currency"]
      return quarantine("provider symbol mismatch") unless payload["symbol"] == symbol

      bid = positive(payload["bidPrice"])
      ask = positive(payload["askPrice"])
      return quarantine("invalid top of book") unless bid && ask && ask >= bid

      provider_event_time = payload["closeTime"] || payload["eventTime"] || payload["E"]
      timestamp_basis = provider_event_time ? "provider_event_time" : input["timestamp_basis"]
      event_time = provider_event_time || (timestamp_basis == "client_observed_snapshot" ? input["observation_time_ms"] : nil)
      received_at = input["received_at_ms"]
      as_of = input["as_of_ms"]
      ttl = input["ttl_ms"]
      unless [event_time, received_at, as_of, ttl].all? { |v| v.is_a?(Integer) && v >= 0 }
        return quarantine("timestamps and ttl must be non-negative integers")
      end
      return quarantine("future-dated source event") if event_time > as_of || received_at > as_of
      return quarantine("receive time precedes source event time") if received_at < event_time
      return quarantine("unsupported timestamp basis") unless %w[provider_event_time client_observed_snapshot].include?(timestamp_basis)
      return quarantine("client observation timestamp missing") if timestamp_basis == "client_observed_snapshot" && !input["observation_time_ms"].is_a?(Integer)
      return quarantine("invalid ttl") unless ttl.positive?
      age = as_of - event_time
      return quarantine("stale source event") if age > ttl

      source_id = [provider, venue, symbol, event_time, payload["firstId"], payload["lastId"]].join(":")
      digest = Digest::SHA256.hexdigest(JSON.generate(payload.sort.to_h))
      event_id = Digest::SHA256.hexdigest([source_id, digest].join("|"))
      {
        "schema" => "acat.market-observation",
        "schema_version" => 1,
        "event_id" => event_id,
        "event_type" => "ticker.top_of_book",
        "correlation_id" => input["correlation_id"] || event_id,
        "idempotency_key" => event_id,
        "provider_id" => provider,
        "adapter_id" => "acat.binance.public-rest.v1",
        "provider_api_version" => meta["provider_api_version"] || "unversioned",
        "source_record_id" => source_id,
        "venue" => venue,
        "market_type" => market,
        "instrument_id" => instrument,
        "symbol_native" => symbol,
        "symbol_canonical" => instrument,
        "event_time" => event_time,
        "event_time_basis" => timestamp_basis,
        "received_at" => received_at,
        "normalized_at" => as_of,
        "valid_until" => event_time + ttl,
        "payload_digest" => digest,
        "normalization_version" => "1.0.0",
        "quality" => {
          "status" => "accepted",
          "freshness_ms" => age,
          "freshness_basis" => timestamp_basis == "provider_event_time" ? "provider_event_time" : "client_capture_age",
          "completeness" => 1.0,
          "conflict_group" => nil,
          "warnings" => (timestamp_basis == "client_observed_snapshot" ? ["provider response has no exchange event timestamp; client capture time used"] : [])
        },
        "classification" => "public_market_data",
        "retention_class" => "bounded",
        "provenance_refs" => [source_id],
        "bid" => bid,
        "ask" => ask,
        "bid_quantity" => positive(payload["bidQty"]),
        "ask_quantity" => positive(payload["askQty"]),
        "quote_currency" => meta["quote_currency"],
        "sequence" => payload["lastUpdateId"] || payload["u"],
        "accepted" => true
      }
    end
  end
end

if $PROGRAM_NAME == __FILE__
  begin
    input = JSON.parse(STDIN.read)
    puts JSON.generate(ACAT::MarketObservationAdapter.normalize(input))
  rescue JSON::ParserError
    puts JSON.generate(ACAT::MarketObservationAdapter.quarantine("invalid JSON"))
    exit 2
  end
end

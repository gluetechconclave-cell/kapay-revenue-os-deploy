# frozen_string_literal: true
require "json"
require_relative "../scripts/acat-market-observation-adapter"

def fixture
  JSON.parse(File.read("tests/fixtures/acat-market-observation-valid.json"))
end

def assert(value, message)
  raise message unless value
end

input = fixture
first = ACAT::MarketObservationAdapter.normalize(input)
second = ACAT::MarketObservationAdapter.normalize(input)
assert(first["accepted"] == true, "valid source event must be accepted")
assert(first["event_id"] == second["event_id"], "event identity must be deterministic")
assert(first["quality"]["status"] == "accepted", "quality must be accepted")
assert(first["bid"] < first["ask"], "book must be ordered")

stale = Marshal.load(Marshal.dump(input))
stale["as_of_ms"] = input["payload"]["eventTime"] + 60_000
assert(ACAT::MarketObservationAdapter.normalize(stale)["accepted"] == false, "stale event must quarantine")

mismatch = Marshal.load(Marshal.dump(input))
mismatch["payload"]["symbol"] = "ETHUSDT"
assert(ACAT::MarketObservationAdapter.normalize(mismatch)["accepted"] == false, "symbol mismatch must quarantine")

crossed = Marshal.load(Marshal.dump(input))
crossed["payload"]["askPrice"] = "99.0"
assert(ACAT::MarketObservationAdapter.normalize(crossed)["accepted"] == false, "crossed book must quarantine")

future = Marshal.load(Marshal.dump(input))
future["payload"]["eventTime"] = input["as_of_ms"] + 1
assert(ACAT::MarketObservationAdapter.normalize(future)["accepted"] == false, "future event must quarantine")

wrong_provider = Marshal.load(Marshal.dump(input))
wrong_provider["source"]["provider_id"] = "unknown"
assert(ACAT::MarketObservationAdapter.normalize(wrong_provider)["accepted"] == false, "unknown provider must quarantine")

constituent = Marshal.load(Marshal.dump(input))
constituent["source"]["instrument_id"] = "binance:spot:ETH/USDT"
assert(ACAT::MarketObservationAdapter.normalize(constituent)["accepted"] == false, "incorrect canonical mapping must quarantine")

clock_skew = Marshal.load(Marshal.dump(input))
clock_skew["received_at_ms"] = input["payload"]["eventTime"] - 1
assert(ACAT::MarketObservationAdapter.normalize(clock_skew)["accepted"] == false, "receive time before event time must quarantine")

puts "market observation adapter tests: PASS"

# ACAT 3A.77 — Read-Only Exchange Market Data Adapter & Snapshot Integrity Gate

**Status:** Draft; read-only evidence contract; offline validator.

## Purpose

Provide a governed boundary between external exchange market data and ACAT Paper/Shadow research. Preserve source provenance and reject stale, malformed or contradictory market snapshots before downstream use.

## Normalized snapshot contract

Required fields: venue, symbol, source_id, source_event_id, update_id, event_time_ms, captured_at_ms, status, bid_price, bid_quantity, ask_price, ask_quantity, price_tick, quantity_step, raw_payload_digest.

## Validation

- Identity and supported venue/symbol are explicit.
- Exchange symbol status must be TRADING.
- Event and capture timestamps are positive; capture cannot precede event time.
- Snapshot age is bounded by caller policy.
- Bid/ask prices and quantities are finite and positive; bid must be below ask.
- Price and quantity increments must be positive.
- Update IDs are monotonic within the source/symbol stream.
- Raw payload digest and normalized report digest are SHA-256.
- Stale or missing evidence returns hold; malformed or contradictory evidence returns quarantine.

## Integration path

Read-only source → normalization → integrity gate → immutable event journal → deterministic replay → Paper/Shadow simulator → independent Risk and Verification → human review.

## Live Trading boundary

This stage does not maintain a persistent WebSocket or polling service and does not access account endpoints, API secrets or trading permissions. It cannot create, amend or cancel orders, move funds, mutate portfolios, write Memory/DB, enable Live mode or deploy production services. Live execution requires a separate least-privilege gateway, testnet evidence, independent risk limits, manual arming and explicit owner approval.

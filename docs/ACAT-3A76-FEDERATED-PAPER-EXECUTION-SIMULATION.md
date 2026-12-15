# ACAT 3A.76 — Federated Paper Execution Simulation & Fill Quality Benchmarking

**Status:** Draft; offline Paper simulation only; no exchange execution authority.

## Objective

Turn replayable market evidence into deterministic simulated order outcomes. This stage closes the gap between evaluating completed trades and testing how hypothetical strategy orders might interact with observed top-of-book liquidity.

## Inputs

- Venue and symbol.
- Quote events with event/capture timestamps, source identity, source sequence, bid/ask and displayed bid/ask quantities.
- Hypothetical market or limit order intents with side, quantity, creation time, expiry, strategy latency and maximum tolerated spread cost.
- Fee rate, maximum quote age and participation-rate ceiling.

## Simulation model

- Orders are processed deterministically by creation time and order ID.
- Quote events are processed by event time, sequence, source and event ID.
- Strategy latency delays order activation.
- Market orders cross at observed ask/bid; limit orders execute only when the observed opposite quote is within the limit.
- Fill quantity is capped by the configured participation fraction of displayed quote size.
- Displayed quote liquidity is shared and consumed once across paper orders.
- Partial fills, remaining quantity, expiry, notional, average price and fees are reported.
- Spread cost is measured against quote midpoint and checked against each order's maximum tolerance.

## Known model limitations

This is a top-of-book approximation. It does not model full depth, hidden liquidity, queue position, exchange matching priority, market impact beyond observed spread, adverse selection or guaranteed real-world fills. A simulated fill is not a prediction or promise of an actual fill. All model assumptions must accompany strategy benchmarks.

## Decision semantics

- paper_simulation_ready_for_human_review: inputs are valid and fresh; simulation report is reproducible.
- hold: quote evidence is stale or unavailable.
- quarantine: malformed or duplicate market events, invalid orders, invalid price/quantity or contradictory venue/symbol data.

## Authority boundary

No exchange order API, account or credential access; no real order creation/cancellation/replacement; no funds transfer; no portfolio, Memory or DB writes; no risk-policy mutation; no Live enablement. Live trading remains governed by the separate 3A.74 gate and explicit owner approval.

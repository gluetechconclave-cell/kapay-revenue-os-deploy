# ACAT 3A.71 — Federated Paper Trading & Strategy Benchmarking

**Status:** Draft; deterministic offline simulator; no exchange execution.

## Purpose

Provide a reproducible evaluation arena for strategy candidates before any live eligibility review. Every candidate is replayed against the same pinned market data, cost assumptions, execution model and risk constraints. The simulator is an evaluator, not an optimizer that autonomously selects or deploys a strategy.

## Data contract

Input candles are chronological OHLC observations with explicit timestamps, source, venue, instrument and a target exposure signal in [-1, 1]. A signal observed at candle close becomes eligible only at the next candle open. This prevents same-bar look-ahead. Duplicate or out-of-order timestamps, invalid OHLC ranges, missing provenance and non-finite numbers are rejected or held.

## Execution model

- Paper-only market fills at next-bar open, adjusted by declared adverse slippage.
- Fees charged on absolute traded notional.
- Funding charged or credited on signed held notional for each subsequent funding interval using the supplied per-interval funding rate.
- No leverage beyond the configured cap; target exposure is bounded.
- No partial-fill, queue-position or market-impact realism is claimed. These require a richer venue-specific model and calibration.
- No order is sent to an exchange. Fills are synthetic ledger events.

## Metrics

Report ending equity, net return, max drawdown, trade count, fees, funding, slippage cost, gross exposure and a deterministic digest. Return and drawdown are derived only from the supplied replay. No annualization or statistical significance is inferred from short samples.

## Benchmark protocol

Compare candidates using identical dataset digest, fee/slippage/funding assumptions, starting equity and risk constraints. Separate development and holdout periods before tuning. Record rejected candidates and negative results. Require minimum sample sufficiency, out-of-sample stability and non-regression checks before a human review. Do not rank by gross return alone.

## Governance

- Simulator has no network, exchange, account, credential, Memory or database access.
- Paper fills are never represented as live fills.
- No strategy auto-promotion, auto-installation or order dispatch.
- The live-trading gate in 3A.70 remains a separate boundary; passing this simulator is not authorization.
- Any later live pilot requires separate approval, security review, venue adapter validation, reconciliation and kill-switch tests.

## Limitations

The simulator does not model queue priority, latency distribution, partial fills, hidden liquidity, market impact, liquidation mechanics, borrow availability or exchange outages. These are explicit model gaps, not zero-cost assumptions.

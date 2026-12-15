# ACAT 3A.71 — Federated Paper Trading & Strategy Benchmarking

**Status:** Draft; deterministic offline simulator; synthetic fixture only.

## Objective
Establish a reproducible paper-trading evaluation lane before any live pilot. Separate market research, strategy proposals, simulation assumptions, risk governance and execution authority.

## Pipeline
Pinned input snapshot → schema/provenance checks → deterministic fill-cost model → per-trade gross/net outcomes → equity path and drawdown → benchmark report → independent review. Parallel Q-Branches must be evaluated against identical data windows, costs, symbols and constraints.

## Simulation contract
- Inputs are normalized completed round-trip trades: entry/exit prices, quantity, side, fee rate, adverse slippage assumption and funding/borrow cost.
- Long and short positions apply adverse slippage to both entry and exit.
- Fees apply to both entry and exit notionals; funding/borrow costs are deducted.
- Report gross PnL, fees, slippage, funding, net PnL, win rate, profit factor and peak-to-trough drawdown.
- Missing values are unknown and invalid; no silent zero-fill.
- Canonical input/report digests make identical inputs reproducible.
- Synthetic fixtures are test data, not evidence of market performance.

## Benchmark governance
Compare candidates on identical pinned datasets and assumptions. Keep train/validation/holdout windows disjoint; disclose sample size, coverage, survivorship/look-ahead limitations and assumptions. No promotion on gross return alone. Require net-of-cost results, drawdown, tail-loss review, regime stability and non-regression guardrails.

## Authority boundary
This evaluator is offline. It does not fetch market data, connect exchange accounts, read credentials, send/cancel orders, transfer funds, write portfolio/Memory/database state, change risk limits, enable live trading or authorize a strategy. Paper simulation eligibility is not live-trading permission or a recommendation.

## Next gates
3A.72 portfolio exposure and capital-allocation stress tests; 3A.73 exchange adapter contract and reconciliation; 3A.74 live governance and bounded pilot proposal. Each requires separate security review and explicit owner approval.
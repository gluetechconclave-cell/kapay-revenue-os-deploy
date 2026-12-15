# ACAT 3A.70 — Federated Market Intelligence & Governed Live Trading

**Status:** Draft; offline risk-gate evaluator; no exchange execution.

## Objective

Make market intelligence and trading a first-class ACAT capability while keeping research, decision support, risk authorization and execution as separate trust domains. Live trading is a priority capability, not an unconditional permission.

## Federated topology

- **Market Data Satellites:** read-only market data from exchange/public-data sources and independent aggregators. Preserve source, instrument, venue, observation time, sequence and freshness.
- **Research Satellites:** parallel Q-Branches for market structure, technical context, derivatives, liquidity, macro/news and alternative hypotheses. Contradictions remain visible.
- **Signal Verification:** normalize signals, test source independence, calibration, out-of-sample stability and data quality. No majority-vote truth.
- **Portfolio & Risk Plane:** independent deterministic limits for symbol allowlists, notional, leverage, daily loss, slippage, exposure, stale data and idempotency.
- **Execution Gateway:** isolated adapter boundary. Read-only by default; private credentials are never stored in Git, prompts, logs or evidence envelopes.
- **Audit & Reconciliation:** append-only decision/approval/order/fill/rejection records, correlation IDs, exchange reconciliation and kill-switch evidence.
- **Human Control Plane:** explicit approval bound to the exact order digest, account, venue, symbol, size, side, price constraints and expiry.

## Operating modes

1. **Research:** public/read-only data; no account access or orders.
2. **Backtest:** historical data with pinned datasets, costs, slippage and reproducibility metadata.
3. **Paper:** simulated fills only; never call a private trading endpoint.
4. **Shadow:** generate proposed orders and compare expected vs observed outcomes without dispatch.
5. **Live-ready:** validate configuration and controls; does not place orders.
6. **Live execution:** separate, explicitly approved capability. Default disabled; per-order approval and all risk gates required.

## Hard controls

- Global live-trading switch defaults to false; independent kill switch must be available outside agent orchestration.
- No autonomous strategy may enable live mode, change risk limits, add symbols, increase leverage or issue credentials.
- Per-order approval is digest-bound, time-limited, single-use and account/venue/symbol/side/size/price-specific.
- Reject stale, missing, conflicting or unverifiable market/account state; never treat unknown as zero.
- Enforce maximum order notional, daily loss, leverage, slippage, position concentration and exposure before dispatch.
- Require idempotency keys, duplicate-order protection, rate limits, timeout handling and exchange-state reconciliation.
- Fail closed on missing audit sink, risk evaluator, account snapshot, permissions or kill-switch health.
- Separate API credentials by environment and capability; use withdrawal-disabled keys and minimum trade scopes if live execution is later approved.
- Secrets stay in external secret storage; never expose them to model context, repository, telemetry or user-facing reports.
- No leverage by default; any leverage allowance requires a separately reviewed policy.
- Every live action must be attributable, reproducible and reversible where the venue permits; cancellation is not assumed to reverse fills.

## Offline gate contract

The evaluator accepts a normalized order/risk snapshot and emits only `paper_simulation_eligible`, `live_order_gate_ready_for_explicit_dispatch_confirmation`, `hold` or `quarantine`. It does not contact an exchange, read credentials, create orders, cancel orders, transfer funds, mutate account settings or persist portfolio state.

A passing gate is not a trade recommendation and is not an execution command. A separate execution service must independently revalidate account state, market freshness, approval digest, limits and kill-switch immediately before any order.

## Rollout sequence

Research/read-only → deterministic backtests → paper trading → shadow comparison → security and failure-injection review → limited live pilot only after explicit owner approval → monitored expansion after evidence-based review. Each phase has its own approval and rollback gate.

## Evaluation

Track data freshness, source independence, signal calibration, out-of-sample performance, slippage, fees, drawdown, exposure, rejected-order correctness, duplicate prevention, reconciliation drift, kill-switch latency and operational recovery. Report gross and net results separately; include fees, funding, borrow costs and execution assumptions. No strategy is promoted solely on historical return.

## Non-goals and authority boundary

This stage does not provide investment advice, select a trade, connect an exchange account, request API keys, enable live trading, dispatch tasks to providers, place/cancel orders, transfer assets, write to Memory/DB/vector stores, alter risk policy, merge or deploy. Any future live pilot requires separate human approval and independent security review.

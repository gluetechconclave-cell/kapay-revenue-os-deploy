# ACAT 3A.74 — Live Trading Governance & Bounded Pilot Readiness

**Status:** Draft; offline readiness evaluator; no execution authority.

## Purpose

Define the governance and evidence required before a narrowly scoped live-trading pilot can even be considered. This stage separates technical readiness from authorization. A passing result means only that declared controls and evidence are present for human review.

## Required evidence and controls

- Successful exchange testnet exercise with reproducible evidence.
- Minimum paper and shadow sample thresholds met across relevant market regimes.
- Exchange adapter reconciliation tests cover acceptance, partial fills, fills, rejection, cancellation, duplicate events, stale data and outage recovery.
- Trade-only API key design; withdrawals disabled; secrets held in an external secret manager and never exposed to model context.
- IP allowlist configured where supported.
- Explicit per-order notional, aggregate exposure, leverage, daily-loss and drawdown ceilings.
- Stale quote, excessive slippage, rate-limit and exchange-outage stops.
- Independent kill switch tested; manual arming required.
- Immutable audit trail, incident response, rollback and emergency-stop runbooks tested.
- Approval scope prepared with venue, account alias, symbol allowlist, capital ceiling and expiry.

## Decision semantics

- bounded-pilot proposal ready for human review: all declared controls and evidence are present; no authorization is granted.
- hold: one or more controls/evidence items are missing or unverified.
- quarantine: malformed evidence, impossible limits, withdrawal permission, live mode, order submission or contradictory authority declarations are present.

## Explicit authority boundary

This evaluator is offline. It does not contact exchanges, inspect accounts, create credentials, enable live mode, arm execution, submit/cancel/replace orders, transfer funds or change risk policies. A readiness pass cannot be interpreted as consent. Owner approval must be a separate explicit action bound to exact venue, account alias, symbols, maximum capital, maximum order size, loss limits, duration and expiry.

## Rollout sequence

1. Historical replay and paper evaluation.
2. Exchange testnet with fault injection.
3. Shadow mode with read-only market data and simulated fills.
4. Independent reconciliation and risk review.
5. Bounded pilot proposal and human approval.
6. Manual arming under independent kill switch.
7. Continuous monitoring and automatic halt on breached limits.

No phase automatically advances to the next.

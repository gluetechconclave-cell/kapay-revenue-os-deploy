# ACAT 3A.73 — Federated Exchange Adapter & Reconciliation Contract

**Status:** Draft; offline deterministic contract evaluator; simulated-only fixtures.

## Objective

Create a safe boundary between ACAT market intelligence, paper/shadow simulation and any future exchange execution gateway. Normalize order intent and execution events so that independent systems can reconcile what was requested, acknowledged, filled, rejected or cancelled without trusting a strategy agent's narrative.

## Contract

A versioned request contains:
- explicit simulated-only mode;
- stable client order ID and idempotency key;
- symbol, side, quantity, limit price and order type;
- market snapshot with bid/ask, event-age, tick size, quantity step and minimum notional;
- ordered execution events with unique event IDs, sequence numbers, event types, fill quantity/price and fee;
- declared maximum quote age and allowed slippage/limit constraints.

## Reconciliation

The evaluator derives requested, accepted, partially filled, filled, rejected or cancelled state from the event stream. It computes filled and remaining quantity, average fill price and total fees. Duplicate IDs, repeated sequence numbers, out-of-order events, impossible state transitions, overfills, invalid precision, minimum-notional violations and limit-price breaches are held or quarantined with deterministic reason codes.

Missing or malformed identity/quantity/price/provenance is quarantined. Stale quotes and policy/limit breaches are held. Unknown data is never coerced to zero. Event order is authoritative only within the supplied snapshot; it is not proof of exchange-side finality.

## Federation

- Market Data Satellite supplies timestamped, venue-attributed read-only snapshots.
- Research Q-Branches submit proposals, never credentials.
- Paper/Shadow Runtime replays deterministic event fixtures.
- Verification checks provenance, freshness, sequence and idempotency.
- Risk Plane independently checks exposure and loss ceilings.
- Execution Gateway remains a separate trust domain with no inherited strategy authority.
- Memory may retain only reviewed outcomes through its own admission gate.

## Safety boundary

This stage is offline-only. It does not call exchange APIs, access accounts, request or store credentials, submit/cancel/replace orders, transfer funds, write portfolio/Memory/database state, change risk limits or enable Live mode. The Binance connector currently available in this environment is read-only; it supports market research, not order execution.

## Future Live Trading gates

Live readiness is not live authorization. A future bounded pilot must separately demonstrate: exchange testnet coverage; least-privilege key scopes with withdrawals disabled; secret storage outside model context; IP restrictions where supported; per-order and aggregate notional ceilings; daily loss and drawdown stops; stale-data and slippage stops; rate-limit and outage handling; duplicate-order prevention; independent kill switch; manual arming; immutable audit; reconciliation of venue acknowledgements and fills; emergency stop/flatten semantics reviewed for venue-specific risks; rollback and incident procedures. The owner must explicitly approve credentials, account, venue, symbols, capital limits and activation. No such approval is implied by this PR.

## Non-goals

No autonomous capital allocation, no strategy promotion, no credential replication, no trust-root mutation, no live dispatch, no production deployment and no merge.

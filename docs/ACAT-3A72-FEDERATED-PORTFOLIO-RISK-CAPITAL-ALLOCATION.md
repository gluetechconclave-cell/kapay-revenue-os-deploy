# ACAT 3A.72 — Federated Portfolio Risk & Capital Allocation

**Status:** Draft; deterministic offline portfolio risk evaluator; synthetic fixtures only.

## Purpose
Add a portfolio-level risk plane between paper strategy evaluation and any future execution gateway. Strategy agents propose exposures; this independent evaluator applies declared limits and stress scenarios. It does not allocate or move real capital.

## Contract
A request contains a versioned policy, current positions, account equity, daily realized loss, peak-to-current drawdown, and named stress scenarios. Every position has a stable ID, symbol, asset class, long/short side, notional and optional scenario sensitivity. All monetary values use one declared reporting currency.

## Evaluated controls
- Gross and net exposure relative to equity.
- Per-symbol and per-asset-class concentration.
- Leverage, daily loss and peak-to-current drawdown.
- Scenario loss under declared shocks.
- Missing, stale or malformed evidence is never interpreted as zero.
- Threshold breaches produce hold; malformed values, duplicate position IDs, unsupported fields and impossible bounds quarantine.
- Results include deterministic input/report digests and explicit reason codes.

## Capital allocation
The evaluator reports remaining headroom under each limit. It does not choose assets, recommend a portfolio, size orders, rebalance, transfer funds or change limits. Any future sizing proposal must be a separate human-review artifact, compared against a pinned baseline and stress-tested.

## Federation
Research Q-Branches submit candidate exposure snapshots with provenance and timestamps. Memory retains reviewed outcomes; Verification checks source lineage and contradictions; Orchestration routes only review tasks; the Risk Plane remains independent of strategy authors and execution credentials. Shared source lineage is not independent corroboration.

## Authority boundary
Offline only: no exchange/account access, credentials, market-data calls, order creation/cancellation, funds movement, portfolio/Memory/database writes, live-mode enablement or policy mutation. A pass means only that the supplied synthetic/snapshot portfolio meets declared limits; it is not a trade recommendation or permission to execute.

## Next stages
3A.73 Exchange Execution Adapter & Reconciliation Contract; 3A.74 Live Trading Governance and bounded pilot proposal. Both require independent security review and explicit owner approval.
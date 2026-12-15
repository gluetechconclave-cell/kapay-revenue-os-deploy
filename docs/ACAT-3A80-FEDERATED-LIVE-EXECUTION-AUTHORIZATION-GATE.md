# ACAT 3A.80 — Federated Live Execution Gateway & Independent Authorization Barrier

**Status:** offline authorization evaluator / design contract. Live execution remains disabled.

## Purpose
Define a separate execution boundary between strategy proposals and any exchange order endpoint. Strategy, market-data and research satellites cannot hold or mint execution authority. The gateway accepts only a typed intent and independently evaluates owner, risk and security approvals, environment, symbol/side/type allowlists, order notional, loss and position ceilings, expiry, idempotency and kill-switch state.

## Authorization gates
1. **Environment:** this stage permits eligibility review only for testnet. Production requests are held for the separate bounded-pilot governance stage.
2. **Approvals:** owner, independent risk reviewer and security reviewer must each approve the exact intent digest; approvals are time-bounded and cannot be inferred from PR creation.
3. **Least privilege:** the proposed credential profile is spot-trade-only, withdrawals disabled, no transfer scope, no account-management scope. This evaluator does not inspect or receive secrets.
4. **Risk:** enforce symbol, side, order type, quantity/notional, max position, daily-loss ceiling and freshness constraints. Missing limits quarantine; breached limits hold.
5. **Kill switch:** an engaged, unavailable or unverified independent kill switch blocks eligibility.
6. **Idempotency:** intent ID and digest are unique; repeated IDs with changed content quarantine.

## Decision semantics
- `testnet_execution_proposal_eligible_for_manual_review`: all offline gates pass for a testnet proposal. This is not permission to dispatch.
- `hold`: missing/expired approvals, kill switch engaged/unverified, production environment, or risk ceiling breach.
- `quarantine`: malformed intent, duplicate/conflicting identity, unsupported scope, invalid digest or missing mandatory policy.

## Hard boundary in 3A.80
The evaluator never calls an exchange, never receives API keys, never signs or sends an order, never creates/cancels/replaces an order, never moves funds and never enables Live mode. It emits only a deterministic review report. Any real execution requires a separate explicit owner authorization, security review, testnet validation, bounded pilot plan and independently verified kill switch.

## Governance
No strategy can approve itself. No Q-Branch majority can override the risk barrier. The execution gateway is a narrow capability boundary, not an autonomous agent. The independent kill switch must remain outside the strategy runtime and fail closed.

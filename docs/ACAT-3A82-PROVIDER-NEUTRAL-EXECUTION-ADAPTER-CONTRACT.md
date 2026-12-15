# ACAT 3A.82 — Provider-Neutral Execution Adapter Contract

**Status:** offline lifecycle contract and conformance simulator. No exchange adapter is connected.

## Purpose
Define a common, provider-neutral contract for venue adapters without coupling strategy, Risk Authority or portfolio accounting to one exchange SDK. This makes Binance Spot Testnet (or another explicitly approved venue) an adapter implementation choice rather than a rewrite of the core.

## Contract invariants
- Testnet environment only; production/live capability is rejected.
- Explicit capability manifest: submit/query/cancel may be described for a future testnet adapter; transfer, withdrawal and Live are always false.
- Every event carries a unique event ID and strictly increasing sequence.
- Duplicate event IDs are idempotent only when payloads match; collisions quarantine.
- Fill quantities and fees are cumulative integer micros; quantities must be monotonic and cannot exceed the order quantity.
- A timeout creates an uncertain state. Query/reconciliation must happen before any retry.
- A retry must reuse the same client order ID; an open order cannot be resubmitted.
- Terminal states reject later lifecycle events.
- Cancellation is a lifecycle intent/confirmation in the simulator, not a network cancellation.

## Federated collaboration
Strategy emits versioned intents only. Independent Risk Authority authorizes or denies. The adapter translates approved intents into venue-specific requests and returns normalized lifecycle events. Portfolio Ledger consumes only reconciled events. Observability correlates every stage by correlation/order identifiers. No satellite receives another satellite's secrets or execution authority.

## Safety boundary
This stage does not perform HTTP, WebSocket, SDK calls, authentication, signing, balance reads, order submission, cancellation, transfers, withdrawals, database writes or Live activation. It is not a trading runtime and cannot place even testnet orders. No secrets are accepted by this evaluator.

## Next gate
After contract conformance, select the venue explicitly and review the adapter implementation plan. Binance Spot Testnet remains a candidate, not an implicit selection. Testnet-only credentials must be provisioned directly in an approved secret manager. Live production is a separate owner-approved deployment and risk decision.

# ACAT 3A.75 — Testnet Execution Contract & Reconciliation Design

**Status:** implemented in isolated Draft PR #137; focused adapter tests and the complete Paper/Risk/Live-gate regression workflow passed on commit b1d81b622b9a81dffc202d1d8adef3c4d3a7e7c8. No runtime activation.
**Intent:** move Paper Trading toward a venue-neutral execution contract while preserving a hard boundary between deterministic simulation, exchange testnet and Live Trading.

## Approaches considered

1. Direct connection to a named exchange testnet now — rejected for this stage because no venue/account choice or testnet credentials have been designated, and the available Binance connector is read-only.
2. Provider-neutral lifecycle contract and deterministic conformance simulator — selected because it validates order-state transitions, idempotency, partial fills, fee limits and reconciliation without external calls or credentials. A venue adapter can later implement the same contract after an explicit venue choice.
3. Enable Live execution directly — rejected because it bypasses required testnet evidence, protected trade-only credentials, independent execution controls and owner approval.

## Goals

- Define a canonical order lifecycle and execution-event contract.
- Validate order allowlists, quantity, price and notional limits before processing events.
- Reconcile accepted, partial-fill, filled, cancelled, rejected and expired states.
- Quarantine identity collisions, invalid transitions, out-of-order events, excess fills and fee breaches.
- Produce deterministic, digest-addressed evidence with explicit non-live authority flags.
- Extend ACAT integration documentation with a capability-based satellite model and Q-Branch candidate review.

## Non-goals

- No connection to a real exchange or testnet in this stage.
- No account balances, API credentials, request signing, order submission/cancellation, transfers or withdrawals.
- No database persistence, new Cloudflare resources, paid services, merge or production deployment.
- No autonomous policy promotion or permission escalation.

## Architecture

Strategy Intent → Independent Risk Authority → Execution Contract → Deterministic Testnet Simulator → Reconciliation Report.

The simulator accepts only mode=testnet_simulation. A future venue-specific adapter must implement the same contract, remain isolated from Live, and prove idempotent submit/query/cancel semantics, partial-fill handling, fee accounting, timeout recovery and reconciliation in the selected venue's testnet. The existing Live Execution Gate remains independently fail-closed.

## Cross-satellite integration model

- Market data: read-only observations with source, venue, instrument, event/receive timestamps, freshness and conflict status.
- Research/analytics: source-attributed hypotheses only; never execution authority.
- Strategy: emits versioned intent, not orders.
- Risk Authority: independently evaluates intent and portfolio state; owns kill switch and limits.
- Execution adapter: capability-scoped order lifecycle only; cannot transfer or withdraw.
- Portfolio ledger: reconciles fills and fees; durable writes remain blocked until tenant isolation/RLS approval.
- Observability/evidence: correlation IDs, deterministic digests, event lineage, error/quarantine reasons and bounded CI artifacts.
- Q-Branch: parallel candidate policies/adapters replay the same fixtures and benchmark digests. Only reviewed artifacts can be promoted; branches cannot grant themselves permissions.

## Acceptance gates

- Deterministic decimal arithmetic and report digest.
- Strict venue/instrument/side allowlists and order notional cap.
- Valid lifecycle transitions, partial/full fill accounting and fee cap.
- Idempotent duplicate handling and collision quarantine.
- Strict event sequence and non-decreasing event time.
- All non-live authority flags remain false.
- Ruby syntax, focused tests and existing Paper/Risk/Live-gate regression suite pass on the exact PR head.
- No resource creation, database mutation, secrets, external execution or production change.

## Next gates

1. Select the exchange and exact testnet environment before building a provider adapter.
2. Obtain testnet-only credentials through an approved secret manager; never paste them into chat or commit them.
3. Complete venue-specific submit/query/cancel and reconciliation contract tests.
4. Resolve Supabase tenant isolation/RLS before durable portfolio storage.
5. Require testnet evidence and a separate owner approval before any Live pilot.


## Verification evidence

- GitHub Actions run: 49585161371 — ACAT Paper Portfolio Ledger, completed successfully on the exact implementation commit.
- Adapter tests: 14 runs, 43 assertions, 0 failures, 0 errors, 0 skips.
- Existing regressions: portfolio ledger, integrated paper cycle, strategy risk authority, governed paper cycle, forward paper engine, market feed and Live gateway fail-closed all passed in the same workflow.
- Registry validator passed in that workflow.
- A separate registry-validation workflow run ended before creating any jobs; it is not used as acceptance evidence because the in-workflow registry validation passed.
- Cloudflare Pages Preview is a documentation/UI preview only; the Worker deployment was skipped and no trading runtime was deployed.

## Remaining limitations

- No real exchange testnet connection or provider-specific adapter exists yet.
- No durable execution journal or production Paper runtime activation.
- The simulator validates lifecycle reports supplied as input; it does not send, query or cancel an exchange order.
- Live Trading remains blocked and unauthorized.

## Cloudflare deployment-surface verification (exact PR head)

- Cloudflare Pages Preview for commit 45b80b9526a7319c22bbb881dc861a3a8ec547d3 succeeded: https://22994006.kapay-revenue-os.pages.dev. This is a UI/documentation preview, not a trading runtime.
- The existing Worker build for the same commit failed with the exact Wrangler error: the configuration is missing a previews block. Cloudflare's configured deploy command is npx wrangler preview.
- The repository tree contains no authoritative wrangler.toml/wrangler.jsonc or Worker entrypoint. The deployed Worker settings currently report no bindings.
- No speculative Wrangler file, Worker source, binding, secret or resource was created. Repair is deferred until the authoritative Worker source/configuration is identified and reviewed.

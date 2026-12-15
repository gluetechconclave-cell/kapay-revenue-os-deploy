# ACAT 3A.72 — Forward Paper Feed & Live Gateway Controls

**Priority:** P0 trading integration.  
**Parent:** 3A.71 Market Feed Adapter → 3A.70 Forward Paper Engine.  
**Implementation status:** scheduled workflow and fail-closed gate implemented in a Draft branch; not activated on the default branch.  
**Live execution:** disabled.

## 1. Forward market observation loop

The new GitHub Actions workflow is designed to poll Binance Spot's public `ticker/bookTicker` endpoint every five minutes after the workflow reaches the default branch. It requires no exchange key and has read-only network scope. Each run normalizes BTC/USDT top-of-book data into the ACAT market-observation envelope and uploads a JSON evidence artifact with seven-day retention.

The REST book-ticker response does not carry the same exchange event timestamp as a WebSocket market stream. Therefore this stage records a **client-observed snapshot time**, explicitly marked `client_observed_snapshot`; it does not claim exchange event-time precision or continuous tick capture. TTL controls only how long the captured snapshot may be consumed after capture.

The workflow runs validation on pull requests. The scheduled market fetch is excluded from PR events and runs only on schedule or manual dispatch. Since this branch is not merged to the default branch and no manual dispatch has been triggered, the recurring schedule is not active yet.

## 2. Paper execution boundary

The feed cycle deliberately creates no order by itself. It records an accepted market observation and waits for an approved strategy intent. This avoids silently inventing an investment strategy or repeating an arbitrary buy/sell every five minutes. 3A.70 remains the deterministic paper fill evaluator and is invoked only with an explicit paper-only order intent and configured notional, fee and slippage bounds.

Artifacts are bounded evidence, not a durable append-only ledger. A persistent portfolio/ledger requires a verified existing storage resource and tenant isolation. Existing Supabase RLS blockers remain; this stage does not write to Supabase, create D1/R2/KV resources or create a duplicate database.

## 3. Live execution gateway control

`scripts/acat-live-execution-gate.rb` is a fail-closed policy stub. It always returns `blocked` while no separately reviewed execution adapter is connected and attested. Even a supplied order digest, owner-approval boolean or risk flag cannot make this stub send an order. It has no network client, credentials, signing, exchange order endpoint, cancel or transfer path.

A real Live Trading pilot requires all of the following as separate approvals and implementation gates:
- a named venue, account, market type and allowlisted instruments;
- an exchange API key stored only in an external secret manager, with trade-only permissions and withdrawals disabled;
- independently enforced max order notional, max position, daily loss, drawdown, price collar, rate limits and duplicate-order controls;
- explicit order-digest approval and a time-bounded authorization grant;
- a separate risk service and externally reachable kill switch;
- pre-trade balance/position reconciliation and post-trade fill reconciliation;
- idempotent order submission, uncertain-timeout handling and cancel/replace state machine;
- testnet evidence, failure injection, audit trail and owner sign-off before any live order.

The project may prepare the architecture autonomously, but it must not infer account authority, trade size, strategy or risk appetite from a general request to enable Live Trading. No withdrawals or transfers are in scope.

## 4. Autonomy and Q-Branch collaboration model

ACAT's cross-system integration mesh should use capability-scoped adapters and a common event envelope. Provider adapters publish observations; strategy satellites publish signed/versioned intents; the Paper Engine simulates; the Risk Authority evaluates independently; the Live Gateway remains a separate consumer of explicitly approved commands. No satellite can escalate its own capabilities.

"Quantum replication" is implemented as isolated Q-Branches: candidate adapters and strategy variants run against identical immutable fixtures/replay windows, with deterministic benchmarks, provenance and independent safety checks. Promotion is evidence-based and human-governed; no autonomous self-copying, secret propagation or production mutation.

## 5. Acceptance criteria

- Public market snapshot normalization passes valid and adversarial tests.
- Snapshot time basis is explicit and does not masquerade as provider event time.
- The scheduled workflow uses only public GET requests, no credentials, no paid services and bounded artifact retention.
- No order is emitted without a strategy intent.
- Live gate always blocks while execution adapter attestation is absent.
- No DB write, production deploy, key provisioning, live order, merge or paid action is performed by this stage.


## 6. Existing storage and runtime inventory (read-only, 2026-12-15)

A read-only Cloudflare inventory found one existing D1 database named `admin-db`. Its current tables are subscription/customer-oriented (`customer_subscriptions`, `customers`, `features`, `subscription_features`, `subscriptions`, plus `d1_migrations`). It is not assumed to be a trading ledger and will not be repurposed without schema ownership review and explicit approval.

No Workers KV namespaces were returned. R2 bucket enumeration is unavailable because R2 has not been enabled for the account; no bucket was created or enabled. The deployed `kapay-revenue-os-deploy` Worker currently reports no resource bindings. Therefore no existing Cloudflare object store or trading-specific persistence path is verified.

The existing Supabase project remains the preferred relational system only after its previously identified tenant-isolation/RLS blockers are resolved. Until then, this stage uses short-lived GitHub Actions evidence artifacts only. No storage writes or schema changes were made.


## 7. Cloudflare deployment surface finding

Cloudflare Pages Preview succeeds for the current PR head. The separate Worker preview build fails because its configured deploy command runs `npx wrangler preview` without a Wrangler `previews` configuration block. The repository tree also contains no Wrangler configuration or Worker entrypoint source to safely amend in this branch. The deployed Worker has no resource bindings. This is recorded as an existing integration blocker; no Worker code, bindings, routes, schedules or production deployment were changed.

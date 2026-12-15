# ACAT 3A.73 — Paper Portfolio Ledger & Reconciliation

**Priority:** P0 — Paper Trading foundation.  
**Parent:** 3A.72 Forward Paper Feed & Live Gateway Controls.  
**Status:** deterministic offline ledger and integrated paper cycle implemented in an isolated Draft branch; targeted GitHub Actions validation passed (run #3); no merge or runtime activation.  
**Live execution:** disabled and technically disconnected.

## 1. Purpose

3A.73 extends the existing 3A.70 fill simulator and 3A.72 observation feed with a deterministic portfolio reducer. It reuses the existing ACAT event, task-ledger, evidence and Q-Branch conventions. It does not create a second orchestration plane or a new database.

The reducer consumes an ordered event stream and produces a replayable append-only journal, cash balances, positions, realized/unrealized PnL, mark-to-market equity and reconciliation evidence. It uses decimal arithmetic (BigDecimal) and string-encoded monetary values to avoid binary floating-point drift.

## 2. Event contract

Supported event types:
- fill: one execution fragment. Multiple fill events can represent partial fills for the same paper order. Buy/sell direction, quantity, price, fee and quote currency are explicit.
- funding: signed funding cash movement in the portfolio base currency.
- mark: a mark-price update for an existing position.

The first version deliberately supports one quote/base currency per portfolio. Fee and funding assets must match that currency. Unsupported currencies, unknown assets, insufficient cash/position, negative fees, invalid decimal values, out-of-order timestamps, malformed identities and idempotency collisions quarantine the complete replay.

Each event requires a unique event_id, an idempotency_key and monotonic occurred_at_ms. Repeated identical events are ignored; a reused identity with changed content quarantines the replay. Every accepted journal row links to the previous row hash and includes a digest of its source event.

## 3. Accounting and reconciliation

- Buy fill: debit quote cash by notional plus fee; increase base position and fee-inclusive average cost.
- Sell fill: require sufficient base quantity; credit quote cash net of fee; realize PnL against moving average cost basis.
- Funding: apply the signed amount to quote cash.
- Mark: update the last mark for an existing position.
- Equity: quote cash plus marked position value. Unmarked positions are explicitly counted and excluded from marked value; they are never silently valued at zero.
- Partial fills: represented as independent fill fragments with their own event and idempotency identities.
- Reconciliation: event counts, ignored duplicates, hash-chain head, balances, position quantities and PnL are emitted in one deterministic report.

A replay is all-or-quarantine: invalid later events do not return a partial journal as if it were committed. This is an offline evaluator, not a durable storage transaction.

## 4. Persistence boundary

No external persistence is enabled by this stage. The existing Cloudflare D1 admin-db is customer/subscription-oriented and is not repurposed. R2 is not enabled, KV has no namespaces, and the deployed Worker has no verified bindings. Supabase remains blocked for portfolio writes until tenant isolation, RLS policies and negative cross-workspace tests are reviewed and approved.

The hash-chained report can be retained as bounded CI evidence during validation, but GitHub Actions artifacts are not a production ledger and have limited retention. Durable persistence must be a separately reviewed stage using an approved existing datastore, not a duplicate database.

## 5. Q-Branch and cross-satellite evolution

The Q-Branch method is applied to portfolio accounting alternatives: candidate reducers use the same immutable fixture/replay window, schema version, fee assumptions, and benchmark digest. Candidate reports retain artifact/environment digests, regression counts and rollback references. Pareto comparison may identify non-dominated candidates, but it does not autonomously promote a candidate or alter production.

Integration roles:
- GitHub Actions: deterministic CI, replay fixtures and evidence.
- Binance public market feed: observation input only; no account/order permissions.
- Existing Paper Engine: simulated fill producer.
- Paper Portfolio Ledger: accounting/reconciliation reducer.
- Existing Q-Branch Lab: isolated candidate comparison and evidence admission.
- Cloudflare/Supabase: no new resource and no write until reviewed persistence boundary.
- Read-only market research satellites: context and source-attributed signals only; no execution authority.

No model-weight copying, literal self-replication, secret propagation or autonomous permission escalation is implied by “quantum replication.” The operational interpretation is parallel isolated hypotheses and verified transfer of reviewed artifacts.

## 6. Live readiness remains a separate gate

3A.73 does not implement a live order router. The 3A.72 Live Execution Gate remains fail-closed. A future Live pilot still requires a named venue/account/market/instrument allowlist, trade-only key in a secret manager with withdrawals disabled, independent risk authority, max order/position/daily-loss/drawdown limits, price collars, duplicate-order protection, time-bounded owner approval, kill switch, balance/position reconciliation, testnet execution, failure injection and audit evidence. No real order, cancel, transfer or withdrawal is performed.

## 7. Acceptance criteria

- Deterministic decimal accounting and replay.
- Partial fills, fees, funding and mark-to-market supported.
- Idempotent duplicate handling and collision quarantine.
- Hash-chained append-only journal with stable report digest.
- Oversell, insufficient cash, unsupported currency and out-of-order events fail closed.
- All authority flags remain false.
- Existing paper engine, feed and live-gate regression tests remain green.
- No database write, resource creation, merge, production deploy, key provisioning or paid action.


## 8. Integrated Paper Trading cycle

The 3A.73 paper-cycle adapter connects the existing 3A.70 Forward Paper Engine to the new portfolio reducer. It accepts a validated market observation, a paper-only order and an explicit strategy-intent envelope. The envelope must carry strategy ID/version, approval reference, approved state, order idempotency key, instrument, side and quantity. The adapter rejects any mismatch between the intent and the submitted paper order.

When the paper engine emits a simulated fill, the adapter maps that fill into a portfolio-ledger event and replays it with prior paper events. A valid non-marketable limit order remains a no-fill outcome. Engine or ledger validation failures quarantine the cycle. The adapter has no network client, exchange credentials, order endpoint or persistence client.

The approval reference in the fixture is synthetic test metadata, not proof of an authenticated human signature. Production strategy approval must be provided by a separately governed Policy Guardian/Risk Authority before any autonomous paper strategy is enabled. The scheduled market feed continues to collect observations only; it does not invent or emit strategy intents. This preserves the distinction between automated data collection, approved paper decisions and real execution authority.

---
## 9. ACAT 3A.74 — Strategy Intent & Independent Risk Authority

3A.74 adds an independent policy evaluator and governed paper-cycle adapter. It checks policy status and kill switch, instrument/side allowlists, order and position notional limits, gross and percentage exposure, daily loss, drawdown, market spread, observation freshness and open-position count. Policy input is hashed deterministically for audit correlation. The orchestrator derives current portfolio state from a replay of the 3A.73 prior-event journal; a denied risk decision prevents the Paper Engine from being invoked.

The stage intentionally does not generate strategy signals or pick trades. A strategy intent must already exist and carry an approved state. That approval field is not an authenticated signature: the test fixture is illustrative. The current daily PnL, peak-equity and open-position risk context is not durably attested, and policy digests are not signed. Therefore this is an offline paper risk evaluator only, not production unattended strategy automation. Do not promote it to runtime until authenticated approval, trusted durable policy/context and negative tests are in place.

No live order, exchange access, credentials, transfers, persistent storage writes, merge or production deployment are enabled.

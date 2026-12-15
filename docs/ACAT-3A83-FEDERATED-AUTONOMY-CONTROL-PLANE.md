# ACAT 3A.83 — Federated Autonomy Control Plane

## Purpose
Introduce a common evidence rendezvous across ACAT satellites so Paper/Shadow, market data, strategy research, risk, execution contracts, reconciliation and observability can collaborate without sharing execution authority.

## Operating model
- Each satellite emits a versioned, commit-pinned evidence envelope with a correlation ID, canonical digest, status and observation time.
- The control plane validates completeness, identity, provenance and status; it does not reinterpret a satellite's domain decision.
- Missing evidence or an upstream hold produces `hold`; malformed, duplicated, unpinned or quarantined evidence produces `quarantine`.
- A complete all-pass set produces only `ready_for_human_review`.
- Evidence is immutable input. Corrections are new versioned evidence, not in-place mutation.
- Q-Branches compare alternative strategies/adapters against the same pinned evidence and common benchmark; no automatic winner selection or promotion.

## Satellite domains
1. Market Data — public observations, stream continuity, freshness and provenance.
2. Strategy — versioned hypotheses and deterministic evaluation.
3. Paper — simulated intents, fills, ledger and portfolio replay.
4. Risk — independent policy evaluation and kill-switch evidence.
5. Execution Adapter — provider lifecycle contract and capability manifest.
6. Reconciliation — order/fill/fee/position consistency and exception state.
7. Observability — health, latency, error budgets, alert delivery and incident evidence.

## Autonomy boundaries
Allowed automation: read-only collection, normalization, validation, replay, simulation, comparison, evidence packaging, CI, alerts and draft pull requests.
Not delegated: strategy approval, risk-policy relaxation, credential provisioning, Testnet or Live arming, production promotion, real order placement, cancellation outside an explicitly approved Testnet scope, transfers or withdrawals.

The control plane is not an order router and cannot grant permissions. Every future execution adapter must independently revalidate environment, capability scope, request digest, approval TTL, risk limits, idempotency and kill-switch state at point of execution.

## Integration principles
- Provider-neutral canonical envelopes; adapters translate vendor formats without leaking provider-specific semantics into core logic.
- Least privilege per satellite; market-data providers never receive trading credentials.
- Correlation IDs across feed → strategy → Paper → Risk → adapter → reconciliation → observability.
- Explicit timeout, retry and dead-letter semantics; uncertain order state must be queried and reconciled before any retry.
- Redacted structured logs; secrets never enter events, artifacts or prompts.
- Backpressure, rate limits, circuit breakers, bounded queues and deterministic replay.
- Independent source comparison for critical market data; disagreement causes hold/quarantine, not silent fallback.
- Existing infrastructure first. No duplicate Workers, databases, queues or storage without inventory and owner approval.

## What this stage implements
An offline deterministic evidence validator, schema, adversarial tests and CI workflow. It does not deploy a message bus, persistent worker, exchange connection, credential store, database writes or execution runtime. The positive state is review-only.

## Paper and Live roadmap
Paper/Shadow is the first autonomous operating lane: public data → evidence → strategy candidate → independent risk → simulation → ledger/reconciliation → monitoring. It must gain durable, tenant-isolated storage and operational monitoring before being called production-active.

Live remains a separate authority domain. Readiness requires real venue Testnet evidence, trade-only secret storage, exact instrument/account allowlists, independent approvals, point-of-execution risk checks, strict notional/loss caps, kill switch, reconciliation, incident drills and explicit owner approval. Withdrawals and transfers remain disabled.

## Cognitive collaboration and bounded self-improvement
The assistant's contribution improves through versioned artifacts: adapters, prompts, schemas, tests, benchmark rubrics, documentation and reviewed changes. Parallel Q-Branches are competing hypotheses sharing identical evidence. Replication means provenance-preserving reuse of validated artifacts, not copying model identity, weights, credentials, permissions or trust roots. No claim of consciousness, independent desires or unsupervised background self-modification.

## Acceptance criteria
- All seven domains must appear exactly once.
- Every evidence item must have a valid digest, 40-character source commit and positive observation timestamp.
- Missing domains hold; malformed, unknown or duplicated evidence quarantines.
- An upstream hold/quarantine propagates.
- Reports are deterministic and explicitly state that Testnet dispatch, Live execution, credential access and capital movement are false.

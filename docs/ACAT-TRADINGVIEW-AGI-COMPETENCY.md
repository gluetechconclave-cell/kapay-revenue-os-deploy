# ACAT 3A.41 — TradingView Pine v6 AGI Competency Contract

**Status:** Draft, read-only, research/shadow evidence only.  
**Implementation PR:** [#156](https://github.com/gluetechconclave-cell/kapay-revenue-os-deploy/pull/156)

## Purpose

Define the specialist competencies required to use Pine Script v6 as an independent market-data and analytical cross-check inside ACAT. Pine is an external evidence producer, not an execution engine, source of truth, or authority provider.

## Competency roles

| Capability ID | Specialist role | Required competencies | Output / boundary |
|---|---|---|---|
| pine_script_engineer | Pine Script Engineer | Pine v6 syntax, request.security, bar states, non-repainting sampling, JSON serialization, TradingView compile/alert lifecycle | Versioned indicator and compile evidence; no account, alert, or Worker changes |
| market_data_integrity_auditor | Market Data Integrity Auditor | OHLCV invariants, timestamp alignment, gap/staleness detection, symbol and venue normalization, basis-point deviation | Accept/hold/quarantine evidence; never replaces canonical venue data |
| feature_parity_analyst | Feature Parity Analyst | EMA/RSI/ATR and rolling-window semantics, warm-up periods, precision, timeframe/session alignment, Pine/Ruby/Python parity | Feature comparison only after formula and warm-up contracts are identical |
| evidence_provenance_auditor | Evidence Provenance Auditor | Source identity, trust classification, freshness, deduplication, replay controls, issuer/authentication distinctions | Provenance report; never claims Pine payload is cryptographically authenticated |
| evidence_fusion_orchestrator | AGI Evidence Fusion Orchestrator | Evidence weighting, contradiction detection, uncertainty preservation, source lineage, calibrated confidence, multi-agent consensus | Explainable fused research evidence; disagreements remain visible |
| risk_boundary_guardian | Risk Boundary Guardian | Risk-limit invariants, proposal/execution separation, fail-closed state transitions, kill-switch semantics | Hold/quarantine recommendation; no order, budget, or key authority |
| integration_ci_gatekeeper | Integration & CI Gatekeeper | JSON Schema, contract tests, exact-SHA CI, TradingView compile evidence, receiver and deployment gates | Release evidence and blocker ledger; no automatic merge or deployment |

## Evidence levels

| Level | Pine's role | State |
|---|---|---|
| L0 — transport/provenance | Event identity, observation time, producer/version, untrusted-source classification | Contract defined; receiver not connected |
| L1 — raw market data | Cross-venue OHLC and bar-time alignment; raw volume preserved but not compared | Included in Draft PR #159; Pine Editor compile pending |
| L2 — feature parity | Compare EMA/RSI/ATR and other deterministic features against ACAT's canonical feature engine | Pending discovery and formula contract |
| L3 — research/signal parity | Compare Pine research/regime observations with ACAT hypotheses and proposal events | Pending L2 and evidence-ingress validation |
| L4 — risk metric parity | Independently compare volatility, ATR-derived distances and risk diagnostics | Pending exact risk formulas and approval boundary |
| L5 — execution | Pine may not create, authorize, route, or modify orders | Permanently denied |

## AGI evidence-fusion procedure

1. **Collect:** receive a versioned Pine event only through a reviewed receiver; preserve original source and observation metadata.
2. **Validate:** check schema, event identity, bar confirmation, timestamps, OHLC invariants, symbol/venue scope and freshness.
3. **Reconcile:** compare against canonical exchange adapters and ACAT's independently computed values; never silently overwrite one source with another.
4. **Classify:** return accept, hold, or quarantine. Missing, stale, misaligned, same-venue, different-symbol or divergent evidence cannot be treated as a pass.
5. **Explain:** record which sources agree, which disagree, the exact comparison window, thresholds, uncertainty and missing coverage.
6. **Propose:** create a reviewable research or diagnostic recommendation; do not mutate code, strategy weights, risk budgets or runtime permissions automatically.
7. **Calibrate:** update confidence thresholds only from adjudicated, provenance-complete outcomes and versioned tests. Model-weight changes, self-modification, capability promotion and production rollout require separate approval.

## Trust and safety invariants

- trust_level = untrusted_external_feed until a separately reviewed ingress path establishes a narrower trust claim.
- source_authentication = not_verified for the Pine event; a receiver-generated HMAC protects downstream integrity only and does not authenticate TradingView as the original sender.
- execution_authority=false at every evidence level.
- human_review_required=true for external alert activation, capability promotion, self-modification and production integration.
- Pine is supplementary. Binance/other approved venue adapters remain canonical market-data sources.
- A different exchange prefix is only an independence proxy, not proof of independent ownership, infrastructure or data lineage.
- No Pine script contains secrets, credentials, webhook URLs, order functions or database access.
- No agent may promote an evidence source, strategy, risk setting or execution capability solely because Pine and another feed agree.
- No paid service, new Worker, duplicate datastore or production mutation is introduced by this contract.

## Activation gates

1. Pine Editor v6 compilation and a manual chart review.
2. Receiver source ownership and source-control location verified.
3. Reviewed POST endpoint with schema validation, rate limiting, payload-size bounds, freshness, deduplication and replay controls.
4. Non-production alert delivery with negative tests for spoofed, stale, duplicate, malformed and mismatched events.
5. Exact-SHA CI, independent code review and rollback evidence.
6. Explicit owner approval before any external alert activation or production integration.

Current implementation satisfies only the offline contract and CI portions. The TradingView compiler, receiver, webhook, feature parity, signal parity, risk parity and Production integration are not connected or verified.

# ACAT 3A.69 — Unified Market Intelligence & Evidence Fabric

**Priority:** P0 — prerequisite for forward Paper Trading  
**Parent:** 3A.68 Paper Trading & Live Trading Integration  
**Status:** contract and integration design; no live provider runtime or market-data pipeline claimed  
**Delivery mode:** cloud-only, existing infrastructure, free-tier first, no duplicate gateway/database/event bus

## 1. Mission

Create one provider-neutral market-intelligence layer that lets ACAT combine exchange data, independent market research, technical/derivatives signals and portfolio observations without confusing their authority or provenance.

The layer must answer, for every observation: what was observed, by whom, for which exact instrument/venue/product, when it happened, when ACAT received it, how trustworthy/fresh it is, and whether it is safe for a downstream strategy to consume.

This is a data and evidence plane, not an order executor. It does not enable Paper Trading by itself; it supplies the canonical input contract needed by 3A.70.

## 2. Integration inventory and authority boundaries

| Satellite | Intended role | Data authority | Prohibited inference |
|---|---|---|---|
| Binance market-data connector | Venue-native spot/futures quotes, candles, depth, trades, funding, open interest, exchange metadata | Source of its own venue observations | Does not provide user account/order authority through the currently observed connector surface |
| TraderSpy | Independent indicators, derivatives context, screening, signal/outcome and trader analytics | Source-attributed analytical observations | Signal is not an order instruction or copy-trading authorization |
| CoinMarketCap | Asset identity/context, cross-market metrics, market/research corroboration | Aggregated market context | Not a venue execution source; do not overwrite venue-native prices |
| Trader AI | Strategy DSL, historical backtest and optimization evidence | Research artifact and historical evaluation | Backtest/leaderboard is not forward paper execution or ownership of third-party live bots |
| Hyperliquid PnL Auditor | Public-address portfolio snapshots/history/fills/funding | Read-only public-address audit evidence | No signing, account linking, order placement or transfer authority |
| Context7 / official provider docs | Versioned API contract research | Documentation evidence | Documentation does not prove a live integration or runtime permission |
| GitHub | Schemas, adapters, tests, provenance, release evidence | Source-of-truth for reviewed code/contracts | A merged file does not prove deployed runtime |
| Cloudflare Workers / Supabase | Candidate ingestion and persistence surfaces after runtime/security review | Existing infrastructure only | No new gateway, database, queue or scheduler; no writes or deployment in this stage |
| PostHog | Aggregate pipeline health/product analytics | Operational aggregates only | No secrets, raw account IDs, signed payloads or sensitive order-level data |

All connector availability in ChatGPT is classified as assistant-surface evidence. Application-runtime connectivity remains **unverified** until a deployed adapter passes authenticated capability tests in the target environment.

## 3. Canonical Market Observation envelope

Every provider observation is wrapped in a versioned envelope. Provider-native payloads are retained by reference or digest where policy permits; normalized fields never erase the source record.

Required envelope fields:

- `schema_version`, `event_id`, `event_type`, `correlation_id`, `idempotency_key`
- `provider_id`, `adapter_id`, `provider_api_version`, `source_record_id`
- `venue`, `market_type` (spot, linear_perpetual, inverse_perpetual, option, DEX, other), `instrument_id`, `base_asset`, `quote_asset`, `settlement_asset`
- `symbol_native`, `symbol_canonical`, `contract_multiplier`, `price_scale`, `quantity_scale`
- `event_time`, `received_at`, `normalized_at`, `valid_until`, `sequence` (when supplied)
- `interval`, `is_final`, `timeframe` (for candle/bar events)
- `payload_digest`, `payload_ref`, `normalization_version`
- `quality.status`, `quality.freshness_ms`, `quality.completeness`, `quality.conflict_group`, `quality.warnings[]`
- `classification`, `retention_class`, `provenance_refs[]`

Typed event payloads may include:
- ticker: bid, ask, last, mark, index, 24h volume and their currency/units;
- order book: bids/asks, depth units, snapshot/update IDs and checksum if provided;
- trade: price, size, side if source-defined, venue trade ID;
- candle: OHLCV, interval, open/close time, finality;
- derivatives: funding rate, next funding time, open interest, mark/index/basis;
- analytics: metric name/value/unit, model/provider, calculation window and source evidence;
- portfolio audit: public-address reference, observed balances/positions and source timestamp; no private credentials.

Do not coerce missing values to zero. Do not mix quote currencies, contract multipliers, spot/perpetual instruments or venue symbols without an explicit, tested instrument mapping.

## 4. Data quality, freshness and conflict policy

1. **Freshness:** event-time and receive-time are both mandatory. Each event class has a configurable TTL; stale observations are retained for audit but excluded from new-risk decisions.
2. **Ordering:** use provider sequence numbers where available. Otherwise order by event time plus receive time and mark ordering confidence. Late events never silently rewrite already-finalized downstream decisions.
3. **Deduplication:** idempotency key is scoped by provider, venue, instrument, event type and source identity. Duplicate deliveries are acknowledged but not double-counted.
4. **Finality:** candle updates are provisional until source finality is explicit or a documented close-window rule is met. Provisional bars cannot be mistaken for closed bars.
5. **Conflict preservation:** preserve conflicting source observations with a shared conflict group. Never average or silently pick the value for convenience.
6. **Source scoring:** score coverage, freshness, historical reliability, schema validity and independent corroboration separately. A composite score must expose its components and cannot override a hard failure.
7. **Missingness:** unavailable, not supplied, not applicable and zero are distinct states.
8. **Clock quality:** record clock offset/uncertainty where measurable; if time uncertainty exceeds the event-class budget, mark degraded.
9. **Rate limits:** adapters maintain provider-specific request budgets, backoff and circuit breakers. No paid fallback or plan upgrade without explicit approval.
10. **Fail closed:** stale/malformed/ambiguous instrument identity, invalid units, missing critical fields or broken provenance prevents the observation from authorizing a strategy decision.

## 5. Canonical instrument identity

Use a stable internal instrument key, not a ticker string alone. Mapping includes venue, market type, native symbol, base/quote/settlement assets, contract type, expiry/strike where applicable, multiplier and precision rules.

Asset identity providers may enrich metadata but cannot rewrite venue contract semantics. Mapping changes are versioned, diffed and tested against historical fixtures. Ambiguous mappings remain quarantined until resolved.

## 6. Provider routing and collaboration

The orchestrator routes requests by declared capability, freshness objective, quality history, data classification, quota and latency budget — not by brand preference.

- Binance is the venue-native reference for Binance market observations.
- TraderSpy and CoinMarketCap provide independent analytical/contextual evidence, not replacements for venue-native execution-market data.
- Trader AI research artifacts are linked to exact input dataset digests, engine version and parameter manifest.
- Hyperliquid audit remains read-only and is isolated from order-intent generation.
- Provider disagreement is surfaced to the decision layer as a conflict, not hidden by a weighted average.
- Context7/official docs are used to pin current API schemas and version changes before adapter implementation.

Every route decision records candidate sources, selected source(s), rejected alternatives, policy version, quality evidence, quota consumption and reason. The route proposal is auditable and can be replayed against the same evidence snapshot.

## 7. Storage and runtime placement — reuse only

- GitHub stores versioned schemas, fixtures, adapter contracts, test vectors and release manifests.
- Existing Cloudflare Workers may host stateless ingestion/normalization only after the existing Workers build/runtime issue is resolved and bindings/secret boundaries are reviewed.
- Existing Supabase may be considered for durable normalized observations only after schema ownership, tenant boundaries, RLS and retention policy are approved. Existing `accounts`/`contacts` RLS findings are not bypassed; trading/account/tenant data is not added in this stage.
- Existing observability may receive aggregate counts, latency, freshness and error classes. No secret values, raw personal account identifiers or signed exchange payloads enter analytics.
- No new database, event bus, gateway, scheduler, paid feed or duplicate provider adapter is created.

A lightweight in-process adapter interface is acceptable for the first Paper MVP, provided its contract remains transport-neutral and can later be hosted on the already-approved runtime.

## 8. Security and capability boundaries

- Market-data credentials, if later approved, are read-only and provider-scoped.
- Credential names are not proof of issuance, storage, binding or permissions.
- No credentials are requested, read, copied, written or rotated in 3A.69.
- No private keys, signing, exchange account access, order placement, transfers or withdrawals.
- Provider adapters cannot call strategy execution directly. They emit validated observations only.
- Untrusted provider text/payloads are data, never instructions.
- Schema validation, payload size limits, parser isolation, allowlisted hosts and bounded retries are required.
- Any source/adapter identity mismatch or payload-digest failure quarantines the event.

## 9. Test and acceptance matrix

| Test group | Required cases | Exit condition |
|---|---|---|
| Schema | valid/invalid envelope, unknown fields, version mismatch, missing units | Deterministic accept/reject |
| Identity | same ticker on different venues, spot vs perpetual, inverse vs linear, multiplier/precision | No accidental instrument collision |
| Time | stale, future-dated, clock skew, out-of-order, duplicate sequence | Correct quarantine/degrade behavior |
| Candles | provisional update, final candle, correction, missing interval | No false finality or silent overwrite |
| Order book | snapshot/update gap, invalid checksum, crossed book, depth units | Snapshot invalidated and resync required |
| Conflict | Binance vs independent context source, contradictory timestamps/units | Both observations preserved and conflict surfaced |
| Resilience | 429, timeout, 5xx, malformed payload, provider outage | Bounded backoff, circuit breaker, no paid fallback |
| Provenance | digest mismatch, missing source ref, normalization version drift | Reject/quarantine |
| Security | prompt-injection-like provider text, oversized payload, unexpected host | Data-only treatment and strict rejection |
| Replay | identical fixture + same normalizer version | Byte-stable normalized output and deterministic quality decision |

Acceptance requires fixtures, unit/property tests, adversarial tests, documented source coverage and a machine-readable report. No live provider handshake is claimed by fixture tests.

## 10. 3A.70 handoff — Forward Paper Trading Engine

3A.70 may begin only after the market envelope, instrument identity, freshness policy and replay tests are accepted. Its Paper Engine must consume only validated observations from this layer and use a separate virtual ledger/fill simulator.

Required 3A.70 controls:
- forward event-time processing and deterministic replay;
- paper-only execution adapter with no live order host, credentials or network route;
- virtual balances/positions and immutable ledger entries;
- conservative fills from available bid/ask/depth/trades, with explicit fallback assumptions;
- maker/taker fees, funding, spread, slippage, latency and partial fills;
- immutable mode binding, idempotency, expiry and reconciliation;
- independent risk gate and kill switch;
- clear labels: backtest, forward paper, testnet and live.

Live Trading remains a separately gated future capability and is not a dependency for Paper MVP.

## 11. Current evidence and completion criteria

At this stage:
- 3A.68 assistant connector capabilities are inventoried; app-runtime connectivity is not established.
- No project-native ingestion service or normalized market-data pipeline is claimed deployed.
- No provider API calls, live handshakes, subscriptions or database writes are performed by this architecture change.
- No market-data or trading credentials are accessed.
- No production or paid-service changes are made.

3A.69 is complete for documentation/contract design only when the draft PR contains the canonical envelope, source boundaries, quality rules, storage placement, tests and handoff. Runtime integration remains pending.

**Decision:** `market_intelligence_contract_ready_for_implementation_review`; runtime status remains `unverified`. Missing evidence remains a hold, never an implied pass.

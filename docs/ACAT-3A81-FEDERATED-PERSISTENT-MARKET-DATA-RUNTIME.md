# ACAT 3A.81 — Federated Persistent Market Data Runtime

## Objective

Advance Paper/Shadow from isolated replay fixtures toward a continuously maintainable, read-only public market-data lane. The stream is an evidence producer; it is never a trading authority.

## Runtime contract

- Public market data only. No account/user-data stream, API credentials, order endpoints or exchange write scopes.
- Preserve event identity, venue, symbol, source, event-time, capture-time, sequence/update identity, event type and payload digest.
- Bound in-memory buffering. The evaluator requires an explicit `evaluation_time_ms`; a missing heartbeat or heartbeat older than `heartbeat_timeout_ms` at that evaluation instant, stale data or incomplete reconnect backfill produces `hold`. Evaluation earlier than any captured event is quarantined.
- Duplicate identities/sequences, malformed digests, impossible timestamps and out-of-order sequence produce `quarantine`.
- Reconnect is not continuity proof: backfill must cover the requested sequence range before the stream can be considered review-ready.
- Accepted events are deterministically ordered and hashed for reproducible replay.
- The only positive state is `stream_ready_for_paper_shadow_review`; it is not a trade signal, fill guarantee, live readiness or permission to execute.

## Integration topology

Public exchange feed → read-only adapter → bounded stream buffer → sequence/heartbeat gate → immutable event evidence → deterministic replay → Paper/Shadow → independent Verification and Risk → human review.

Research Q-Branches consume the same pinned event window. Memory admission remains separately governed. The Execution Satellite is unreachable from this data plane.

## What this PR actually implements

An offline evaluator, schema, synthetic fixture, adversarial tests and CI workflow for the persistent-stream contract. It does **not** create or deploy a WebSocket daemon, poll exchange endpoints, maintain a persistent connection, write a database/event bus or establish a production SLA. Existing read-only Binance tools remain a manually invoked data source; their availability is not a persistent stream.

## Operational gates for a real adapter

1. Inventory the existing Cloudflare Worker/Pages/Supabase resources and select one verified runtime; do not create duplicate infrastructure.
2. Confirm public endpoint, protocol, rate limits, reconnect/backfill semantics and symbol-specific sequence guarantees from current venue documentation.
3. Implement a read-only adapter behind an explicit capability contract and secret-free public market-data path.
4. Add integration tests for disconnects, delayed/out-of-order events, sequence gaps, replay, buffer pressure, provider outage and clock skew.
5. Prove bounded CPU/memory, rate-limit compliance, structured redacted logs, health/heartbeat monitoring and deterministic recovery.
6. Run Shadow first; compare event completeness and latency with an independent source. Require human review before promotion.

## Authority boundary

This stage does not enable Live Trading. Live execution remains a separate trust domain governed by the 3A.80 authorization barrier and future point-of-execution controls. No strategy, market feed, orchestrator or assistant may arm execution or relax risk limits. Testnet and bounded live pilot remain future, separately approved stages.

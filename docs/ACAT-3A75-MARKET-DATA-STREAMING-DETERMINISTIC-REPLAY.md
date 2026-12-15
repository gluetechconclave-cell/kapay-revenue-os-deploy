# ACAT 3A.75 — Federated Market Data Streaming & Deterministic Event-Time Replay

**Status:** Draft; offline fixture replay; no provider or execution authority.

## Objective

Create a reproducible market-data evidence layer for Paper/Shadow research. Preserve event-time semantics and source provenance so that competing strategy branches can be evaluated against identical, replayable inputs.

## Event contract

Each event carries:
- immutable event ID and source ID;
- venue and symbol;
- event type: quote or trade;
- source sequence number;
- event timestamp and local capture timestamp in milliseconds;
- quote bid/ask, or trade price/quantity.

The request pins the interval, expected event count, maximum allowed lateness and maximum capture lag.

## Replay semantics

- Validate all required fields, types, ranges, event IDs and source/sequence uniqueness.
- Detect source sequence gaps and event-time disorder from arrival order.
- Hold when a sequence gap exists, an event exceeds the lateness bound or capture lag exceeds the configured ceiling.
- Quarantine malformed timestamps, impossible capture-before-event time, duplicate identities/sequences, invalid quote spreads and non-positive trade values.
- Sort accepted events deterministically by event time, source sequence, source ID and event ID.
- Reconstruct OHLCV bars from trade events only; quote observations remain separate and are never converted into trades.
- Never synthesize missing ticks, interpolate prices, or zero-fill missing market data.
- Emit canonical event, bar and report SHA-256 digests.

## Decision semantics

- deterministic_replay_ready_for_human_review: complete, valid, bounded-lateness event set with no detected gaps or stale capture lag.
- hold: incomplete event count, sequence gaps, late events beyond the bound, or excessive capture lag.
- quarantine: malformed event, duplicate ID/sequence, invalid timestamps, invalid price/quantity, unsupported event type or symbol/venue mismatch.

## Paper/Shadow integration

Replay output becomes a pinned input to strategy Q-Branches and later simulated-fill evaluation. It is not an execution simulator by itself: fill assumptions, fees, latency, partial fills, funding and market impact remain separately modeled and must be recorded as assumptions. Identical event digests are required for fair strategy comparisons.

## Authority boundary

This evaluator is offline and fixture-driven. It does not open WebSocket/REST connections, contact exchanges, access accounts or credentials, submit/cancel/replace orders, transfer funds, mutate risk limits, write portfolio/Memory/DB state, enable Live mode or arm an execution gateway. A future provider adapter must be read-only, least-privilege, separately reviewed and explicitly authorized.

# ACAT 3A.78 — Federated Market Event Stream, Sequence Integrity & Deterministic Replay

**Status:** Draft implementation / offline evaluator. **Authority:** public market data only.

## Objective
Create a deterministic, bounded, auditable event-stream contract between read-only market-data providers and Paper/Shadow consumers. This stage does not claim a deployed persistent WebSocket service.

## Envelope
Each event carries schema/version, venue, symbol, source ID, event ID, positive sequence/update ID, event timestamp, capture timestamp, event type, raw payload SHA-256 and bounded payload metadata. Credentials, account identifiers and private user streams are forbidden.

## Stream decisions
- `stream_ready_for_paper_shadow_review`: ordered, unique, fresh events with no unresolved sequence gaps.
- `hold`: recoverable sequence gap, stale event, heartbeat timeout or incomplete backfill range.
- `quarantine`: malformed envelope, duplicate event identity, duplicate/out-of-order sequence, invalid digest or unsupported source.

## Recovery and replay
Reconnect records the last accepted sequence. Backfill must cover the missing inclusive range and pass the same validator before the stream can leave hold. Replay is deterministic over a pinned ordered event set and bounded window; report digest includes source event digests and replay parameters. No silent gap skipping.

## Resource controls
Bound event count and payload size; define heartbeat timeout and maximum event age; never grow queues without limit. Overflow is a hold condition and must be observable. Rate limiting and reconnect backoff belong to the transport adapter.

## Integration boundary
The output may feed Paper/Shadow signal evaluation and the 3A.76 fill simulator. It cannot access account streams, credentials, order endpoints, balances, withdrawals or production execution. Live execution requires a separate least-privilege gateway, independent risk barrier, human arming and kill switch.

## Validation
Run `ruby tests/acat-market-event-stream-test.rb`. The fixture is synthetic and proves contract behavior only, not live exchange connectivity or market completeness.

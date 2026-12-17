# ACAT 3A.87 — Binance Public Market Feed Integrity v2

**Status:** Draft, contract-tested; local adapter only. Not deployed.

## Objective

Provide a read-only Node.js 22 adapter for Binance Spot public trade and best-bid/ask streams. The adapter emits normalized evidence, preserves source identity and fails closed on detected integrity problems. It is not a Paper eligibility gate, broker account connection, execution adapter or production daemon.

## Correct Binance message handling

- Trade stream: `@trade`; requires the trade event fields `e=trade`, `E`, `s`, `t`, `p`, `q`, `m`.
- Best-bid/ask stream: `@bookTicker`; the payload is identified by the stream name and commonly contains `u`, `s`, `b`, `B`, `a`, `A`. It must not require an `e` or `E` field.
- For bookTicker, the adapter records capture time separately and does not invent an exchange event timestamp.
- The stream symbol must match the payload symbol.

## Sequence and continuity semantics

- Trade IDs are tracked per symbol. Duplicates are ignored, regressions are quarantined, and a detected trade-ID gap holds subsequent trade evidence pending independent reconciliation.
- bookTicker update IDs are treated as monotonic observations only. A jump in update ID is not treated as a contiguous-sequence gap because best-bid/ask updates do not provide a complete order-book diff stream.
- Full order-book continuity requires a separate depth snapshot plus diff-depth update protocol. It is not implemented by this adapter.
- Reconnect resets the adapter's observation baseline. A new connection remains unverified.
- The adapter has no method that accepts a caller-supplied boolean or digest string to grant continuity. A digest-shaped string is not signature verification.

## Evidence and authority boundary

Every event carries venue, market, symbol, stream, event identity, capture timestamp, payload digest, and explicit no-credential/no-account/no-order/no-execution flags.

The adapter always emits:
- `paper_eligible=false`;
- `execution_authority=false`;
- `live_execution_enabled=false`.

Only an independent downstream reconciler may evaluate persisted evidence, authenticated source provenance, signed backfill proof, replay/idempotency state and freshness. The adapter cannot grant Paper or execution authority.

## Buffer and failure behavior

The in-memory buffer is bounded. Consumers must explicitly acknowledge an event after successful handoff/persistence. If the buffer overflows, the adapter records the dropped event ID, halts the socket and does not silently continue. The buffer is not durable storage and is not a substitute for a transactional outbox.

## Run locally

```bash
node scripts/acat-binance-realtime-public-feed.mjs --symbols=BTCUSDT,ETHUSDT
node --test tests/acat-binance-realtime-public-feed.test.mjs
```

Node.js 22+ is required for the built-in WebSocket implementation. No API key or npm dependency is required. The endpoint is restricted to Binance's public Spot WebSocket host; subscriptions are bounded to 20 symbols.

## Explicit non-goals

- No exchange account/user-data stream.
- No credentials, wallet, order, transfer or withdrawal capability.
- No database writes, Cloudflare deployment, scheduled daemon or durable queue.
- No claim of complete order-book reconstruction, signed backfill verification, Paper readiness or live trading readiness.
- No production integration until an approved existing runtime target, durable storage, independent reconciler, health monitoring, rate controls and rollback evidence are verified.

## Next gates

1. Integrate events with an existing durable market-data ingress/outbox only after verifying its source and schema; do not create a parallel queue.
2. Implement depth snapshot/diff reconciliation if order-book continuity is required.
3. Verify signed backfill evidence in the canonical cryptographic trust plane, not in this adapter.
4. Run bounded read-only live feed tests and measure event latency, disconnect recovery, buffer pressure and data gaps.
5. Keep Paper eligibility false until the downstream evidence gate proves freshness, persistence, replay safety and source integrity.

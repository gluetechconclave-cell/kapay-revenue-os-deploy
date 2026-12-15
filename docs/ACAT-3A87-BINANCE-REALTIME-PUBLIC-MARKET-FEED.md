# ACAT 3A.87 — Binance Real-Time Public Market Feed

## Objective
Provide a runnable, read-only Node.js 22+ WebSocket adapter for Binance Spot public trade and best-bid/ask streams, so the Market Data satellite can receive events continuously rather than relying only on manually requested snapshots.

## Run locally
```bash
node scripts/acat-binance-realtime-public-feed.mjs --symbols=BTCUSDT,ETHUSDT
```
The process emits normalized market events as JSON Lines to stdout and health state to stderr. It uses Node's built-in WebSocket and fetch/runtime facilities; no npm package or API key is required. The endpoint is fixed to the public Binance Spot stream host and symbols are bounded to 20.

## Safety and integrity
- Public market-data WebSocket only: `@trade` and `@bookTicker`.
- No account/user-data stream, API key, secret, order endpoint, wallet or withdrawal capability.
- Each event carries source, venue, market, symbol, event/capture times, sequence identity and SHA-256 payload digest.
- Per-symbol/per-event-type sequence gate; duplicates are ignored, regressions quarantined, gaps held.
- Reconnect resets continuity. A stream remains held until an external backfill/reconciliation step supplies a SHA-256 proof envelope whose per-stream reconciled-through sequence exactly matches the adapter's observed sequence state.
- Bounded buffer refuses overflow; it never silently drops evidence and then labels the stream healthy.
- Paper eligibility is false until continuity is explicitly confirmed. A gap or overflow requires a fresh reconciliation.
- The adapter does not create Paper fills or live orders. It only supplies market events to the downstream Paper/Shadow runtime.

## Current limitations
This PR adds the runnable adapter and deterministic tests, but does not start a daemon in Cloudflare, create a database/event bus, or deploy anything. A local operator must start the process. A production always-on service needs an approved existing runtime target, health monitoring, durable sequence/backfill storage and deployment verification. Binance's public stream is not an exchange account connection.

## Next integration gate
Bind the feed's event IDs and payload digests to the Paper/Shadow strategy runtime, add an independent replay/backfill reconciler and prove latency, reconnect continuity, buffer bounds and fail-closed behavior. Testnet order transport remains separately isolated; Live Trading remains disabled and requires explicit authorization, risk caps, independent kill switch and human approval.

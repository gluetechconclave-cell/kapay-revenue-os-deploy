# ACAT 3A.71 — Market Feed Adapter & Deterministic Replay Boundary

**Priority:** P0 — Paper Trading prerequisite.  
**Parent:** 3A.70 Forward Paper Engine; canonical contract: 3A.69.  
**Status:** deterministic provider-payload adapter implemented; runtime connectivity remains unverified.  
**Execution authority:** public market data only; no exchange account or order permissions.

## Objective

Turn the 3A.69 provider-neutral event contract into a tested ingestion boundary that can feed 3A.70 without granting a data adapter strategy or execution authority. Reuse the existing GitHub/Actions pipeline and existing Cloudflare Worker candidates only after their runtime bindings and deployment path are verified. Do not create a second event bus, database, scheduler or gateway.

## Implemented

- `scripts/acat-market-observation-adapter.rb` normalizes a bounded Binance Spot public REST ticker payload into a versioned ACAT market observation.
- Provider, venue, market type, canonical instrument and native symbol must match an explicit mapping.
- Bid/ask, event time, receive time, TTL and source symbol are validated; crossed books, stale/future events and unknown provider identities are quarantined.
- Event identity, idempotency key and payload digest are deterministic.
- Quality, freshness, source provenance and adapter version are emitted.
- Synthetic fixture and adversarial CI tests cover valid, stale, future, crossed-book, symbol-mismatch and provider-mismatch cases.

## Integration contract

The adapter consumes an already-obtained provider payload. It does not open a socket or make HTTP requests. The current fixture is synthetic and is not evidence of a live Binance connection. A later runtime adapter must:
1. use only public market-data endpoints or explicitly read-only credentials;
2. respect provider quotas, bounded retry/backoff and circuit breakers;
3. preserve provider event time and receive time separately;
4. emit the same canonical envelope and quarantine invalid events;
5. never invoke the Paper Engine or any live executor directly;
6. expose runtime health through aggregate metrics without raw account data or secrets.

The normalized envelope can be mapped into the 3A.70 evaluator input only through an explicit, tested adapter; do not silently drop provenance or quality metadata.

## Paper Trading progression

3A.70 remains a deterministic offline simulator. 3A.71 makes the market-data boundary executable and testable but does not claim continuous forward Paper Trading. The next stage must add deterministic event-time replay, bounded feed polling/stream transport, append-only paper ledger and portfolio state. User-specific persistence in the existing Supabase project remains blocked until tenant isolation and RLS negative tests pass.

## Live Trading separation

Live execution is not enabled by this stage. The project must maintain separate data, decision, risk and execution planes. The market adapter cannot access exchange credentials, sign payloads, create/cancel orders or move funds. A future live gateway requires a dedicated venue/account connector, trade-only least-privilege key, allowlisted instruments, order digest approval, independent risk service, kill switch, reconciliation, failure-injection tests and explicit owner approval. Withdrawals and transfers remain out of scope.

## Evidence and limits

CI proves deterministic normalization and fail-closed behavior for the tested payloads. It does not prove provider connectivity, websocket health, latency, continuous ingestion, Paper PnL, profitability, exchange account access or live order capability.

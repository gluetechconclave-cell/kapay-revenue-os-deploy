# ACAT 3A.70 — Forward Paper Trading Engine

**Priority:** P0 trading milestone.  
**Implementation status:** deterministic offline simulation kernel implemented on an isolated feature branch; no continuous feed, deployed service or exchange runtime integration claimed.  
**Parent contract:** 3A.69 Unified Market Intelligence.  
**Operating rule:** Paper is the only executable mode in this stage. Live execution remains disabled.

## 1. Design intent

ACAT must move beyond static backtests into a forward, event-driven paper environment. Market observations are accepted only through the 3A.69 canonical envelope. Research satellites may propose hypotheses and paper intents, but they do not own execution authority.

This is a deterministic simulation kernel, not a broker or exchange client. It consumes a supplied market snapshot and a paper-only order intent, calculates a conservative top-of-book fill, applies explicit fee and slippage assumptions, and emits a digestible report plus immutable ledger-entry identity.

## 2. Current implementation

- \`scripts/acat-forward-paper-engine.rb\`: offline deterministic evaluator.
- \`tests/acat-forward-paper-engine-test.rb\`: adversarial tests.
- \`tests/fixtures/acat-forward-paper-valid.json\`: synthetic fixture only.
- \`.github/workflows/acat-forward-paper-engine.yml\`: PR validation.
- No websocket subscription, polling scheduler, persistent ledger, user portfolio store or live exchange endpoint is implemented.
- The fixture is synthetic; it is not a claim of live market-data capture or profitability.

## 3. Execution semantics

- The input mode and order mode must both equal \`paper\`.
- Market observation must be accepted, fresh, non-conflicted, correctly timestamped and match the exact canonical instrument ID.
- Buy market orders simulate against ask; sell market orders against bid.
- Marketable limit orders may simulate at the current top-of-book reference; non-marketable limits remain unfilled. This is a conservative simplified model, not queue-position simulation.
- Slippage and fees are explicit basis-point assumptions; the report shows reference price, simulated fill price, notional, fee and assumptions.
- Per-order notional is bounded by a configured maximum.
- Missing or invalid values are quarantined; they are never coerced to zero.
- Idempotency key and event identity are included in deterministic fill/ledger digests.

## 4. Authority and isolation

The engine has no HTTP client, exchange SDK, account credentials, signing code, order endpoint, withdrawal capability or network dispatch. Its output is a simulation report only. A \`paper_fill_simulated\` decision is never a live order authorization.

Live execution requires a separate future implementation, separate trade-only credentials held outside model context, venue/account/symbol allowlists, exact order-digest approval, independent deterministic risk gate, external kill switch, reconciliation and explicit owner approval. No approval is inferred from this PR.

## 5. Known limitations and next gates

1. Add a streaming event adapter from 3A.69 only after exact schema/fixture compatibility tests.
2. Add deterministic event-time replay and persistent append-only paper ledger on an approved existing store.
3. Add partial fills, depth-aware execution, funding, maker/taker fees by venue, latency and market-impact assumptions.
4. Add portfolio-level exposure, daily loss, drawdown and independent kill-switch simulation.
5. Run shadow comparisons and failure injection before any testnet work.
6. Resolve existing Supabase RLS/tenant-isolation blockers before user-specific portfolio persistence.
7. Live trading remains a separate security and approval project, not an automatic follow-on.

## 6. Acceptance

The stage is accepted only when CI validates syntax, unit/adversarial tests, deterministic fixture output and authority invariants on the exact PR head. CI acceptance does not prove deployment, streaming connectivity, exchange integration or profitability.

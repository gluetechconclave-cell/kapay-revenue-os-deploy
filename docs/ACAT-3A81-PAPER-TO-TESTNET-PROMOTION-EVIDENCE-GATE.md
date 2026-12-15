# ACAT 3A.81 — Paper-to-Testnet Promotion Evidence Gate

**Status:** offline evidence evaluator; no exchange connectivity or execution.

## Objective
Unify the evidence from the existing Paper ledger, normalized market feed, event-stream integrity, Paper/Shadow strategy evaluation, testnet conformance simulator and independent Live authorization barrier. A single deterministic gate identifies whether the project may proceed to a *human-reviewed testnet configuration step*.

## Decision
- `eligible_for_manual_testnet_configuration_review`: all six evidence classes are present, current, pinned to immutable 40-character commit IDs, have non-empty successful checks, and the venue is explicitly named as testnet.
- `hold`: missing/stale/failed evidence, no venue selection, production environment, automatic promotion, or a Live execution flag.
- `quarantine`: malformed request or invalid evaluation envelope.

Eligibility is not permission to connect, receive credentials, submit orders or enable Live.

## Federated evidence contract
Required evidence keys: `paper_ledger`, `market_feed`, `stream_integrity`, `shadow_strategy`, `testnet_conformance`, `live_authorization`. Each must carry a pinned commit, timestamp, positive freshness window and successful check map. A green label without a commit and checks is not evidence.

## Autonomous collaboration model
1. GitHub CI produces immutable commit-bound evidence.
2. Market-data satellites publish observations only; they cannot create execution authority.
3. Paper/Shadow evaluators compare predeclared branches on identical replay windows; no automatic winner selection.
4. The evidence gate reconciles freshness and check outcomes across satellites.
5. Risk and security authorities remain independent.
6. A human explicitly selects venue/environment and approves the next configuration step.
7. Any disagreement, stale source or incomplete evidence yields hold/quarantine.

## Explicit non-capabilities
No network calls, exchange SDK, credentials, signatures, account streams, order submit/cancel, transfers, withdrawals, database writes, production deployment, automatic promotion or Live activation. The report records these as false. Existing Supabase RLS/tenant isolation blockers remain unresolved; do not persist user-specific trading records there.

## Next external dependency
A venue must be explicitly selected before a provider-specific adapter can be built. Binance Spot Testnet is a candidate, not an assumed approval. Testnet-only credentials must be configured directly in an approved secret manager, never pasted into chat. Live production remains a separate approval and pilot process.

## Verification
Run `ruby tests/acat-paper-testnet-promotion-gate-test.rb` and parse `docs/schemas/acat-paper-testnet-promotion-request.schema.json`. The evaluator is deterministic and fail-closed.

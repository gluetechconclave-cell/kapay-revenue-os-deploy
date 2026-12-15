# ACAT 3A.32 — Transactional Runtime Readiness & Migration Reconciliation Gate

**Status:** Draft; offline readiness evaluator. **Base:** verified 3A.31 head `5c580b6409d696e87aa5d11c2cb55a5af4be9959`.  
**Branch:** `feature/acat-3a32-transactional-runtime-readiness-gate`.

## Why this stage exists
3A.31 established deterministic replay analysis. A real transactional runtime must not be built on an unreconciled database baseline or ambiguous authorization. This stage creates a fail-closed gate before any DDL, DML, queue worker or event dispatch is considered.

## Live read-only evidence snapshot — 2026-12-14
- Existing Supabase project `kapay-revenue-os` is active/healthy on PostgreSQL 17.12.
- Production migration ledger contains 20 versions; inspected repository migration directory contains 12.
- Eight applied versions are absent from the inspected repository tree: `20261206063838`, `20261206063848`, `20261206063906`, `20261206063918`, `20261206134645`, `20261206135321`, `20261206152526`, `20261206160503`.
- `private.direction_memberships` and `private.user_roles` have RLS enabled but no policies; Security Advisor reports both.
- Affiliate postback currently writes conversion and commission through separate REST calls, not one atomic transaction.
- Existing affiliate idempotency indexes exist; no competing global event ledger is proposed.

These findings block safe runtime rollout. This is a bounded read-only inventory, not a complete security audit.

## Gate contract
The evaluator compares applied and repository migration IDs, checks private-schema RLS findings, requires 3A.31 evidence, and requires explicit attestations for schema review, RLS matrix, isolated-shadow approval, independent kill switch, budget ceiling and retention policy. Known non-atomic write paths must be resolved.

A passing result means **eligible for isolated shadow design review only**. It does not activate runtime, authorize migration application or grant provider permissions.

## Architecture direction
Reuse one event identity and correlation chain across GitHub (versioned contracts/CI), Supabase/PostgreSQL (future transactional inbox/outbox and idempotency ledger), Cloudflare Workers (isolated adapter boundary), OpenTelemetry (trace propagation), PostHog (minimized aggregate telemetry), Exa/Context7/TinyFish/OpenSEO (scoped provenance-bearing observations), and Binance/CoinGecko (public read-only market observations).

Do not create a second queue or ledger if a verified existing component owns the responsibility. Supabase Realtime is a notification layer, not the durable transactional source of truth.

## Supabase constraints
- Keep runtime tables in a non-exposed schema; do not add them to Data API exposed schemas or Realtime publication by default.
- Explicitly design grants and RLS. A private schema is not automatically safe.
- Avoid SECURITY DEFINER unless justified, contained and privilege-tested.
- Enforce idempotency uniqueness and digest conflicts with database constraints, not application checks alone.
- Inbox leases, outbox delivery, retry ceilings and quarantine must be transactional and bounded.
- Domain mutation and event recording should share a transaction where possible; external side effects require an outbox and receiver-side idempotency.
- Reconstruct the eight missing migration source files before generating or applying another migration.

## Engineering reflection — federated intelligence without self-mythology
I do not have private desires, subjective ambition or the ability to rewrite my underlying model. In ACAT, “self-improvement” means making reasoning inspectable, outputs reproducible, uncertainty explicit, and failures reversible.

External “embodiments” are bounded capabilities, not copies of a persona: GitHub as versioned memory/review, Supabase as durable structured state, Cloudflare as constrained execution edge, OpenTelemetry as observability, research systems as evidence acquisition, and independent evaluators as challenge functions. Each satellite gets a narrow contract; credentials, identity, trust and authority never replicate.

“Quantum replication” means parallel replay of identical evidence through isolated evaluators, comparing outcomes and reusing only verified procedures. It is not literal model cloning or self-replication.

The target is a federation able to explain every proposed transition: what it observed, which evidence supports it, what remains unknown, what risk/cost boundaries apply, and how a human can stop or roll back.

## Non-goals
No live schema changes, migration application, database writes, provider connections, worker deployment, event dispatch, financial execution, automatic remediation or production release.

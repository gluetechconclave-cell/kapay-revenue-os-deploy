# G6 — durable affiliate webhook processor

**Status: review-only. No live schema changes, secrets, endpoint deployment or financial writes.**

## Why this stage exists

G5 accepts a provider-scoped event once, records only a digest, derives the workspace from a click reference and quarantines conflicting reuse of an event identity. G6 adds safe worker claiming and bounded recovery so a crashed worker does not strand an event or allow an old worker to overwrite a newer attempt.

## Queue contract

- Claim is one database transaction and uses row locks with `FOR UPDATE SKIP LOCKED`; parallel workers claim disjoint rows.
- A claim rotates a random lease token, records worker ID, expiry and attempt count.
- A worker may retry only while presenting the current lease token. A stale worker gets `false` and cannot alter the row.
- Expired `processing` leases can be reclaimed. Each reclaim rotates the token, fencing the previous worker.
- Retry uses `retry_wait` and `available_at`; workers cannot immediately hot-loop failed events.
- The attempt budget is bounded (default 8, hard limit 20). Exhausted items move to `quarantined`.
- Failure codes are short allowlisted identifiers; raw provider payloads, secrets and unbounded exception text are never stored.
- Browser access remains denied; privileged RPC grants are deferred to a reviewed staging migration.

## Critical boundary: conversion and commission writes

The live read-only schema audit shows that `affiliate_conversions` currently has no `workspace_id`, provider key/event identity or durable provider-scoped idempotency constraint. `affiliate_commissions` also has no tenant key. Therefore G6 deliberately stops at durable work claiming/retry. It does not pretend to create a conversion or commission.

The current offers/programs contain `commission_type`, `commission_value` and currency fields, but those are not yet a sufficiently governed, effective-dated and versioned contract for calculating payable commissions. Callback amounts are evidence only; never treat them as payable amounts.

## Required next gate before finalization

1. Complete workspace tenant migration for clicks, conversions and commissions, with composite tenant-safe foreign keys.
2. Define provider adapter outputs and provider-specific native signature fixtures.
3. Define immutable, effective-dated commission terms with currency, cap, basis, rounding and reversal rules; preserve the terms version used for each calculation.
4. Add unique provider/event identity at workspace-safe scope and a conversion audit event.
5. Implement one atomic finalizer transaction: lock inbox row; verify current unexpired lease token; resolve click/workspace from stored inbox; validate normalized conversion; insert conversion idempotently; calculate commission server-side from the approved terms version; append audit; mark inbox processed and clear lease.
6. Add true two-session concurrency tests proving one conversion/commission result under competing finalizers, plus rollback tests proving no partial conversion/audit/inbox state.
7. Run all contracts in disposable PostgreSQL and an isolated Supabase staging project before any Production proposal.

## Files

- `docs/sql/AFFILIATE-WEBHOOK-PROCESSOR-G6-DRAFT.sql` — review-only schema and RPC draft.
- `tests/affiliate-webhook-processor-g6-contract.sql` — disposable PostgreSQL lease/retry/fencing contract.
- No migration is placed under `supabase/migrations/`.

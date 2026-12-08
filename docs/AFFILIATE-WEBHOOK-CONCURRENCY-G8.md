# G8 — two-session webhook concurrency and rollback contract

**Status: disposable PostgreSQL test harness only. It does not deploy a worker, create a Supabase object, or authorize financial writes.**

## Why this gate exists

G6's single-session contract checks lease rotation and stale-token rejection. It does not prove that two independent database sessions cannot claim the same row concurrently. G8 adds a real two-session PostgreSQL test in GitHub Actions.

## What the test proves

- Session A locks the oldest queue row and holds the transaction open.
- Session B claims with `FOR UPDATE SKIP LOCKED` and must claim the next row rather than block or duplicate Session A's claim.
- After Session A commits, the released row becomes claimable.
- Two concurrent inserts for the same provider/event identity leave exactly one durable event row under a unique constraint.
- A simulated finalization transaction that inserts conversion and audit records and changes inbox state, then rolls back, leaves no partial conversion/audit writes and keeps the inbox unprocessed.

## Important boundary

This is a database primitive contract, not proof of an end-to-end production finalizer. The actual G5/G6 inbox schema and privileged RPCs are still review-only drafts. The live Supabase conversion and commission tables still lack tenant-safe ownership and provider-scoped idempotency. A production finalizer remains blocked until those prerequisites, approved versioned commission terms, provider adapters and isolated staging tests exist.

## Execution

`tests/affiliate-webhook-concurrency-g8.sh` runs only against the ephemeral PostgreSQL 17 service in the GitHub Actions workflow. It creates and drops its own test schema. No Supabase credentials or network access are used.

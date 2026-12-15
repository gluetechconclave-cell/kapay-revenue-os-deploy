# ACAT 3A.85 — Paper Journal Storage Port & Atomic Commit Conformance

## Purpose

Specify the storage boundary required by a future persistent Paper journal without selecting or provisioning a database. The stage provides a thread-safe in-memory reference adapter to exercise the contract, not a durable runtime.

## Required adapter semantics

- Append a batch and its checkpoint atomically: readers must never observe one without the other.
- Use compare-and-swap against the expected prior checkpoint digest to prevent concurrent writers from silently overwriting each other.
- Enforce event-ID idempotency: exact retries are no-ops; same ID with different content is quarantined.
- Validate the complete resulting journal through the 3A.84 replay/hash-chain evaluator before commit.
- Reject gaps, collisions, tampered checkpoints and stale checkpoint writes without partial mutation.
- Make a committed snapshot recoverable and independently replay-verifiable.

## Reference implementation

The in-memory adapter uses a process-local mutex and cloned snapshots to test atomic visibility, retry behavior and concurrent compare-and-swap. It intentionally loses all state when the process exits. Passing these tests proves only the contract implementation, not durability, cross-process locking, database transaction semantics, backup/restore or production availability.

## Provider selection and project constraints

No database or Cloudflare resource is selected or created here. Supabase remains the preferred relational system of record only after workspace/tenant isolation, RLS policy enforcement and negative cross-tenant tests are repaired. Existing D1 `admin-db` is a SaaS administration database and must not be repurposed as a trading ledger. KV, R2 and queues remain unprovisioned unless the owner approves a justified need.

A future adapter must pass provider-specific transaction, uniqueness, concurrency, crash-recovery, retention, backup/restore and tenant-isolation conformance tests before any user-specific trading data is persisted.

## Authority boundary

This contract grants no market/account access, credentials, order API access, order placement/cancellation, funds movement or Live permission. It does not merge, deploy or mutate any existing database. Live remains independently gated.

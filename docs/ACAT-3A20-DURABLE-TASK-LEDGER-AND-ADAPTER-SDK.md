# ACAT 3A.20 — Durable Task Ledger & Provider Adapter SDK

**Status:** offline contract candidate; no persistence or adapter execution.  
**Branch:** \`feature/acat-3a20-durable-task-ledger-adapter-sdk\`  
**Base:** 3A.19 verified head \`839ffb5287319a94c930df2dea4757596a08b93f\`.

## Purpose

Introduce a consistent task lifecycle across independent provider systems. The ledger contract defines identity, correlation, idempotency, state transitions, retry budgets, leases and dead-letter handling. The adapter SDK contract defines what a provider adapter must declare before a task can be planned against it.

## Task identity and lifecycle

Each task carries a stable task ID, idempotency key, correlation ID, adapter ID, capability, contract version and retry budget. Proposed states:

\`queued → claimed → succeeded | failed | retry_wait | dead_letter | cancelled\`

\`retry_wait → queued | dead_letter | cancelled\`

Terminal states cannot silently re-enter execution. Claimed tasks require an unexpired lease bound to the task ID before a completion/failure transition can be planned. Retry attempts are bounded; exhausted tasks move to dead-letter. Dead-letter replay requires explicit approval and fresh authorization.

## Adapter SDK manifest

An adapter declares:
- stable adapter ID and semantic contract version;
- explicit status (\`tested\` or \`connected\` for eligibility);
- enabled flag;
- exact capability identifiers;
- required scopes;
- provider and environment boundary;
- read/write classification and cost class in the broader registry.

The planner rejects mismatched adapter IDs or versions, missing capabilities/scopes, disabled adapters and observed-only providers. This prevents a catalog entry from being mistaken for an executable integration.

## Durability boundary

This stage defines an append-only ledger expectation and deterministic transition plan, but does **not** create a database table, queue, lease lock, or persistent write. Real durability needs a separately reviewed storage implementation with:
- unique constraints on task ID and idempotency key;
- transactional compare-and-swap state transitions;
- lease owner, expiry and heartbeat;
- append-only transition history;
- outbox/inbox pattern for provider delivery;
- dead-letter retention and audited replay;
- retention, privacy and deletion policy;
- concurrency and crash-recovery tests.

Never claim exactly-once execution across independent systems. Use at-least-once delivery, idempotent consumers and reconciliation.

## Security and governance

- Planner, policy guardian, durable store and executor remain separate.
- A lease is concurrency control, not authorization.
- Adapter status does not grant blanket access.
- Credentials remain provider-owned and are resolved only by a future scoped executor.
- No secret values, customer payloads or PII belong in task audit metadata by default.
- No automatic retry of ambiguous writes; reconcile outcome before retry.
- Free-tier/existing-quota first; paid actions require explicit approval.
- No production execution from a Draft PR.

## Q-Branch / experimental replication

Lean, Resilient and Scale branches may compare storage backends, lease strategies and adapter SDK shapes using identical synthetic fixtures. Replicate contracts and tests, never credentials, PII or production authority. Promote only after concurrency, idempotency, crash recovery, isolation and observability tests pass.

## Acceptance

The offline harness checks valid/invalid transitions, lease expiry, adapter contract compatibility, scope/capability requirements, retry exhaustion, dead-letter approval and non-execution invariants. This proves planner behavior only, not storage durability or live provider connectivity.

## Engineering position

**A task is a contract, not a side effect.** The ledger records intent and evidence; the policy layer authorizes; the executor acts; reconciliation verifies. Each boundary must be independently observable and testable.

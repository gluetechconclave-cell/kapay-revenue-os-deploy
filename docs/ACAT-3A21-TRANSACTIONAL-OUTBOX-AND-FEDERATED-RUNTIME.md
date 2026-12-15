# ACAT 3A.21 — Transactional Outbox & Federated Runtime

**Status:** offline reference contract; no database transaction or provider delivery executed.  
**Branch:** \`feature/acat-3a21-transactional-outbox-federated-runtime\`  
**Base:** 3A.20 candidate HEAD \`c6702f5cd670dd8fb350e18db567f19db712383b\`.

## Why this layer exists

A distributed workflow must not update its local task state and lose the corresponding event between systems. The transactional outbox pattern requires the task transition and its outbound event to commit in one database transaction. A separate dispatcher publishes committed outbox records. Consumers use an inbox/idempotency ledger to make duplicate delivery safe.

## Contract implemented here

The offline planner enforces:
- optimistic concurrency via expected revision / compare-and-swap;
- monotonic task revision and event revision binding;
- task/event correlation consistency;
- payload digest validation;
- atomic task + outbox commit as a required storage invariant;
- inbox decisions: accept new, duplicate no-op, conflicting payload quarantine;
- adapter eligibility, capability and exact-scope validation;
- explicit approval for write-class delivery;
- no blind retry after an ambiguous provider outcome.

The output is a deterministic plan only. It does not persist task state, lock a row, insert an outbox record, or call a provider.

## Reference production design (not deployed)

### Storage model
- \`tasks\`: stable ID, idempotency key, correlation ID, state, revision, owner, retry budget, lease metadata.
- \`task_transitions\`: append-only transition evidence with actor, reason, previous/next revision and timestamp.
- \`outbox_events\`: event ID, aggregate/task ID, revision, type, schema version, payload digest, status, next attempt, delivery evidence.
- \`inbox_events\`: consumer ID, event ID, payload digest, first-seen time and outcome.
- Unique constraints: task ID; idempotency key within tenant/workspace; outbox event ID; (consumer ID, event ID).
- Outbox event creation and task compare-and-swap update occur inside the same database transaction.

### Dispatcher
1. Claim eligible outbox rows using a short transaction and lease (e.g. \`FOR UPDATE SKIP LOCKED\` where supported).
2. Commit claim before network I/O.
3. Invoke the adapter outside the database transaction.
4. Record provider receipt / response digest and mark acknowledged.
5. On definite non-delivery, schedule bounded retry with jitter.
6. On timeout or uncertain result, mark reconciliation-required; do not blindly retry a non-idempotent write.
7. Quarantine contract/auth failures and surface a human-readable incident.

### Consumer
1. Validate schema, source identity, signature/authentication and authorization.
2. Insert inbox identity under unique constraint.
3. Same event ID + same digest → duplicate no-op.
4. Same event ID + different digest → quarantine and alert.
5. Apply consumer state change and inbox completion atomically.

## Delivery semantics

Do not promise exactly-once delivery across independent providers. The realistic guarantee is at-least-once transport with idempotent effects, durable deduplication and reconciliation. A provider's idempotency API can strengthen the boundary but must be explicitly documented per adapter.

## Failure and recovery matrix

| Condition | Required behavior |
|---|---|
| Revision conflict | Reload state; recompute transition |
| Duplicate event, same digest | No-op |
| Duplicate event, different digest | Quarantine |
| Provider definite rejection | Classify; bounded retry only if safe |
| Provider timeout / ambiguous write | Reconcile before retry |
| Expired dispatcher lease | Reclaim after expiry with fencing token |
| Schema or scope drift | Quarantine adapter/event; require review |
| Dead-letter replay | Human approval + fresh authorization + new replay identity |

## Governance and safety

- Leases coordinate workers; they do not grant authorization.
- Use fencing tokens or monotonically increasing lease generations to reject stale workers.
- Never hold a DB transaction open during external network calls.
- Keep PII and secrets out of event metadata; payload storage needs explicit classification and retention.
- Use tenant/workspace-scoped unique keys and RLS tests before multi-tenant rollout.
- Separate read and write adapter capabilities; write routes require approval until policy and reconciliation tests are production-grade.
- Free-tier/existing quota first; no paid fallback without approval.

## Q-Branch experiments

Lean: one relational outbox and polling dispatcher.  
Resilient: leases, fencing tokens, retry jitter, dead-letter and reconciliation.  
Scale: partitioned outbox, per-provider concurrency limits, event ordering keys and backpressure.

All variants use the same synthetic event corpus and contract suite. Replicate tested contracts, not credentials, user data or production authority.

## Acceptance boundary

The tests prove planner and decision logic only. Production readiness additionally requires database migrations, transactional integration tests, concurrent worker tests, crash injection, provider-specific idempotency tests, RLS/tenant isolation, observability and a reviewed rollback plan.

## Engineering position

**Commit intent atomically; deliver externally at least once; make effects idempotent; reconcile uncertainty.** The database owns durable truth, adapters own provider-specific semantics, and the policy guardian owns authorization.

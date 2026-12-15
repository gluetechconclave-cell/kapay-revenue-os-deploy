# ACAT 3A.51 — Federated Task Ledger & Lifecycle Contract

## Purpose

Give every cross-satellite task one stable identity and an auditable lifecycle without coupling provider execution to planning. This stage defines an append-only event contract and an offline validator. It does not introduce a database, queue, scheduler, dispatcher or provider client.

## System boundary

`INTENT → TASK ENVELOPE → VALIDATION → PLANNING → APPROVAL → (FUTURE EXECUTOR) → RESULT → AUDIT`

The ledger records declared lifecycle facts. It does not prove that an external action occurred. A future runtime must verify provider receipts independently.

## Task identity

Every task carries:
- globally unique `task_id`;
- `correlation_id` linking related work across satellites;
- caller-supplied `idempotency_key` scoped to the tenant and operation;
- schema/version and created/expiry timestamps;
- source provider, requested capability and target environment;
- data classification, requested scopes and side-effect declaration;
- canonical payload digest and provenance reference.

Secrets, credentials, access tokens, raw personal data and full payloads must not be stored in the ledger. Store references and minimized metadata only.

## Event ledger

Each event has a monotonically increasing per-task sequence, event ID, previous-event digest, task digest, event type, timestamp, actor class and evidence reference. Events are append-only. A correction is a new compensating event, never an edit or deletion of history.

The offline verifier rejects:
- duplicate event IDs or sequence numbers;
- sequence gaps and broken previous-digest links;
- task identity or task digest drift;
- invalid, future or expired timestamps;
- unsupported transitions;
- terminal-state reopening;
- idempotency collisions across distinct task identities.

## Lifecycle state machine

`received → validated → planned → approval_pending → approved | rejected → dispatched → succeeded | failed`

`received/validated/planned/approval_pending → cancelled | expired`

Only a future separately governed executor may emit `dispatched` or terminal execution results. This repository stage only validates supplied evidence; it does not create or dispatch events.

## Delivery semantics

The contract is at-least-once friendly, not exactly-once. Idempotency keys allow a future executor to suppress duplicate effects, but only with a durable atomic uniqueness constraint and provider-side idempotency/receipt support. Retries must be bounded and only permitted for explicitly idempotent operations. Ambiguous timeouts enter reconciliation, not blind replay.

## Federation roles

- GitHub: source and CI evidence; PR/commit references correlate implementation work.
- Cloudflare: Pages/Workers build and deployment evidence; deployment ID and source SHA are separate identities.
- Supabase: future durable task storage only after schema, RLS, migration provenance and transactional guarantees pass review.
- Exa: research evidence references; retrieved content remains untrusted.
- TinyFish: browser task evidence; account changes, submissions and purchases require approval.
- PostHog: minimized operational measurements, never the task payload store.
- Vercel: build/runtime evidence when project linkage is verified.
- n8n / Apps Script: possible orchestrators, not trusted policy authorities.
- Telegram: human notification/approval interface, not identity proof by itself.
- Admitad / Rewardful: monetization event sources only after signature, replay and atomicity contracts are verified.

Tool availability is not equivalent to account connection, app integration or production readiness. The Integration Registry remains the source of declared capability and evidence status.

## Governance

- Free-tier-first; no paid action without explicit authorization.
- Least privilege and tenant isolation are mandatory.
- PII, secrets, financial data, external messaging and production mutations require approval.
- Approval must bind to the exact task digest, operation, target and expiry; any task mutation invalidates prior approval.
- The eventual executor must re-check authorization, current evidence, kill switch, idempotency and budget immediately before execution.
- No production action is authorized by a valid ledger alone.

## Q-Branch / “quantum replication”

Parallel task-ledger implementations may be tested in isolated branches against identical synthetic fixtures. Compare deterministic state transitions, tamper detection, recovery behavior and operational cost. Replicate verified contracts and tests—not credentials, personal data, authority or running production state.

## Acceptance criteria

- Strict task-event JSON Schema.
- Deterministic append-only chain validation.
- Duplicate, gap, fork, digest drift and illegal transition rejection.
- Terminal states cannot be reopened.
- Offline tests cover valid and adversarial ledgers.
- Explicit `execution=not_executed` and `provider_mutations=false` in reports.

## Non-goals and release gates

No Supabase DDL/DML, migrations, RLS changes, queue activation, scheduler, provider API calls, credentials, webhook activation, production deployment, merge or paid service use. Durable storage requires a separate architecture decision after the existing Supabase migration and CRM authorization blockers are resolved.

**Evolution principle:** a task is not complete because an agent says it is complete. It is complete only when the relevant system returns verifiable evidence, and that evidence is reconciled against the task contract.

# ACAT 3A.62 — Cross-System Evidence Exchange Contract

**Status:** Draft / offline envelope validator / no transport or persistence.  
**Parent:** 3A.61 Federated Capability Runtime.

## Objective
Define one interoperable evidence event envelope for Cognitive, Research, Memory, Evolution, Alignment, Verification and external service adapters. Reuse existing GitHub, Cloudflare and Supabase capabilities; do not create a new message bus or duplicate database.

## Envelope
Event ID/type, source, target, correlation and idempotency IDs, schema version, monotonic source sequence, payload digest, provenance digest, capability-review digest, classification, emitted time and expiry.

## Controls
- Event types, sources and targets must be allowlisted.
- Duplicate event IDs/idempotency keys and sequence rollback are quarantined.
- Payload is represented by digest/reference, not raw evidence or secrets.
- Classification ceiling and 24-hour maximum TTL.
- Provenance and capability-review evidence references are mandatory.
- Deterministic report with hold/quarantine reasons.

## Decisions
- `evidence_event_eligible_for_human_review`: envelope is structurally eligible for review only.
- `hold`: missing or invalid evidence.
- `quarantine`: unknown source/target/type, duplicate/replay, sequence rollback, forbidden payload field or classification escalation.

## No hidden bus
This PR does not deliver, persist, replay or consume events. Sequence floors and seen-ID sets are supplied snapshots, not atomic global state. Actual delivery requires an existing approved transport/storage adapter with durable idempotency, atomic sequence consumption, retry/dead-letter policy, access control, retention and independent audit.

## Federated flow
Cognitive/Orchestration proposes event → Capability Gate reviews adapter authority → Evidence Exchange validates envelope → adapter transport (future, separately approved) → Verification validates receipt → Memory Admission evaluates any knowledge proposal. No event can directly mutate Memory, trust, permissions, routes or production.

## Safety
No network calls, provider invocation, task dispatch, Memory/DB writes, credential issuance, route changes, trust changes, merge, deploy or production mutation.

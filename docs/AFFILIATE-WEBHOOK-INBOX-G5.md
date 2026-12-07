# G5 — durable callback inbox, idempotency and conflict quarantine

**Status:** review-only DDL + isolated PostgreSQL contract. Not applied to Supabase; no webhook endpoint or provider adapter deployed.

## Data model

- `affiliate_webhook_inbox`: one durable row per `(provider_key, external_event_id)`; stores only body SHA-256, event type/time, resolved click/workspace, processing state and a bounded failure code. Raw callback body and secrets are not stored.
- `affiliate_webhook_conflicts`: digest-only record when the same provider event identity is reused with a different body or attribution.
- Composite FK `(workspace_id, click_id)` binds inbox events to the click's workspace.
- Unique provider/event key is the primary idempotency barrier. Database uniqueness, not edge memory, serializes duplicate deliveries.
- State machine: received → processing → processed | rejected | quarantined. Terminal states cannot be reopened.
- Browser access is default-deny. The ingestion RPC is revoked from public, anon and authenticated; service-role grant is intentionally left as a deployment-time review gate.

## Ingestion contract

1. Provider adapter authenticates the native signature over exact raw bytes and validates timestamp/nonce.
2. Adapter parses a bounded payload and resolves a provider event ID plus click reference.
3. It passes only the verified body digest and event metadata to the database RPC. It cannot supply workspace ID or click UUID.
4. The RPC resolves `click_ref` to exactly one server-captured click and derives workspace/click IDs.
5. First delivery is accepted. Same provider/event + same digest + same click is acknowledged as duplicate. Reuse with different digest or click is recorded as a conflict and quarantined.
6. Unknown or ambiguous click references are rejected without creating a conversion.
7. A separate processor claims received rows, validates provider event semantics and allowed conversion status transitions, then writes normalized conversion and audit event atomically.
8. Commission amount is calculated server-side from verified program terms; callback amounts never directly become payable ledger entries.

## Why conversion writes are not in this stage

Current live `affiliate_conversions` has no provider key, event idempotency column, workspace_id or conversion-state audit trigger. Existing `affiliate_clicks` has no workspace_id or tracking_link_id. The additive tracking-event SQL draft introduces prerequisites, but has not been applied or validated against a dedicated Supabase staging database. G5 therefore adds the durable inbox contract and test harness only; it does not write into current tables.

## CI contract

`tests/affiliate-webhook-inbox-contract.sql` uses a disposable schema in ephemeral PostgreSQL 17. It tests first delivery, duplicate delivery, same event ID with conflicting digest, provider-scoped event IDs, unknown click rejection, server-derived workspace attribution and composite-FK cross-workspace rejection.

## Staging gates

- Apply identity + tracking-event prerequisite drafts to a disposable database.
- Add provider-specific native signature adapters and fixtures for the selected network.
- Review service-role-only RPC grant and Edge Function call path.
- Add worker claim/lease and stale-processing recovery policy before parallel processing.
- Add conversion state transition matrix, append-only audit and atomic normalized write.
- Add concurrency test with two database sessions delivering the same event simultaneously.
- Run tenant isolation and backup/restore tests.
- Obtain explicit approval before staging secrets/deployment or Production changes.

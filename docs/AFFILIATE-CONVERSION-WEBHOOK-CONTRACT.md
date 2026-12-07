# Affiliate conversion callbacks — review-only contract

**Status:** provider-neutral design and unit tests only. No webhook endpoint is deployed; no database schema, secrets, financial records or Production settings have been changed.

## What is implemented in this repository

- A canonical HMAC-SHA256 envelope verifier in `supabase/functions/_shared/affiliate-conversion-webhook-auth.ts`.
- The signed message binds timestamp, normalized provider key, provider event ID and SHA-256 digest of the exact raw request body.
- Timestamp policy: up to 300 seconds old and no more than 60 seconds in the future.
- Maximum raw body size: 64 KiB.
- Constant-time comparison for fixed-length lowercase hexadecimal signatures.
- Provider-scoped idempotency identity helper: `provider:event_id`.
- Deno tests cover valid signatures, body/event tampering, wrong secret, malformed signatures, stale/future timestamps, oversized bodies and provider-scoped identity.

## Important provider-adapter boundary

This helper is a canonical internal contract, **not** a universal affiliate-network signature implementation. Real networks use different signature headers, canonicalization, timestamp rules and sometimes asymmetric signatures. Before accepting a real provider, implement and test a dedicated adapter against that provider's official documentation and real staging fixtures. The adapter must authenticate the exact raw bytes before parsing or normalizing JSON.

No real provider was named or credentials supplied, so this stage intentionally does not pretend that any network is integrated.

## Required ingestion pipeline

1. Receive the raw HTTP body with strict method, content-type and 64 KiB size limits.
2. Identify the configured provider from a server-controlled route/configuration, not an untrusted body field.
3. Verify the provider's native signature against raw bytes and enforce its timestamp/nonce rules.
4. Validate the provider event ID and derive a stable key scoped to provider/network.
5. Persist a redacted receipt/inbox record with a database UNIQUE constraint on `(provider_id, external_event_id)`; a duplicate must return the prior acknowledgement without creating a second conversion.
6. Resolve `click_ref` to the existing server-recorded click. Derive workspace, direction, campaign and offer from that click; never accept these identifiers from the callback as authoritative.
7. Validate allowed state transitions and provider-specific event semantics.
8. Calculate commission server-side from trusted program terms or a verified network statement. Never trust a callback's commission/payout amount as the payable ledger value.
9. Write an append-only audit event and normalized conversion in one database transaction. Keep raw payload retention minimal; redact PII and secrets.
10. Return provider-specific acknowledgement only after durable receipt/idempotency outcome is known.

## Replay and idempotency

- Timestamp freshness limits old replay but does not alone stop replay within the acceptance window.
- Provider event ID + unique database constraint is the primary idempotency guard.
- If a provider supports a nonce but does not guarantee unique event IDs, persist a provider-scoped nonce with a unique constraint and expiry/retention policy.
- Distinguish a duplicate delivery from a conflicting payload reusing the same event ID. Same key + same body digest is a safe duplicate; same key + different digest must be quarantined and alerted.
- Never use an in-memory map or edge isolate state as the idempotency authority.

## Financial reconciliation

- Read-only SQL: `docs/sql/AFFILIATE-CONVERSION-RECONCILIATION-READONLY.sql`.
- The report groups conversions and commissions by direction, offer, currency and status; it flags orphaned groups and missing click/external identifiers.
- Amounts are never aggregated across currencies.
- This is a diagnostic comparison, not an accounting ledger and not proof of partner payout.
- Provider statements and payout references must be reconciled separately before any payable balance or payout action.

## Staging gates

- [ ] Select the actual affiliate network/provider and obtain its official callback specification.
- [ ] Implement provider-native signature verification and staging fixtures.
- [ ] Add inbox schema with unique provider/event identity and payload digest.
- [ ] Add transaction-level duplicate/conflict handling and tenant-safe click resolution.
- [ ] Add explicit status transition matrix and append-only audit tests.
- [ ] Test cross-workspace click IDs, unknown clicks, stale signatures, nonce replay, duplicate event IDs, conflicting payloads and concurrent duplicate deliveries.
- [ ] Run the reconciliation report against synthetic staging events and compare with provider statements.
- [ ] Obtain explicit approval before any staging secrets/deployment or Production change.

## Non-goals

- No live callback endpoint, provider credentials or secrets.
- No database migration, RLS/grant/trigger change or financial write.
- No payouts, commission approval, partner settlement or external network registration.
- No paid services or Production deployment.

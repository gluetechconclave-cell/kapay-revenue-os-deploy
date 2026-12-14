# Affiliate postback security and atomic-ingestion contract

**Status: design/review artifact only. Not deployed. No live Edge Function, provider credential, database schema, or network integration was changed.**

## Executive decision

Do not extend the current GET/query-token postback handler as the long-term integration. Keep it only as a legacy compatibility surface until provider migration is planned. The target contract is:

1. Provider sends an HTTPS **POST** with its native event body and provider-specific signature headers.
2. A provider adapter verifies the signature against that provider's dedicated secret, validates the signed timestamp/replay window where supported, and extracts a stable provider event ID.
3. The adapter computes SHA-256 over the exact raw request bytes (before JSON parsing), validates and normalizes the event, and calls one private database ingestion function.
4. The database transaction resolves workspace/direction/campaign/offer exclusively from the persisted click graph, then commits the provider receipt, conversion and commission atomically.
5. Duplicate event ID + identical body digest is a no-op; duplicate event ID + different digest is a conflict; invalid state transitions and attribution mismatches are rejected.

The existing review-only `private.ingest_affiliate_conversion(...)` draft and its disposable PostgreSQL contract are the preferred database foundation. It is not compatible with the current deployed `affiliate-postback` handler without a new adapter and the workspace-aware schema.

## Current-state findings

The deployed `affiliate-postback` handler (read-only source inspection) currently:

- Accepts GET only and reads event fields from query parameters.
- Accepts a shared `AFFILIATE_POSTBACK_TOKEN` either as Bearer Authorization or as `?token=`.
- Reads a click by `click_ref`, then performs a conversion upsert and a separate commission insert/upsert or PATCH.
- Does not use the provider event receipt ledger or the atomic SQL ingestion function.
- Can leave a conversion committed if the later commission request fails.
- Uses `source + external_conversion_id` as the conversion upsert key, but that alone does not provide provider-event replay/conflict semantics.

Query-string credentials can leak into request logs, analytics, browser history, monitoring and intermediary systems. GET also makes event payloads and credentials easier to capture accidentally. CORS is not provider authentication and must not be treated as such.

The current database draft is explicitly workspace-aware and has prerequisites absent from Production: `workspace_id` on click/conversion/commission records and the private provider receipt ledger. The draft must remain unapplied until its complete schema prerequisites and provenance are reconciled in an isolated staging database.

## Target HTTP contract

### Transport

- HTTPS POST only; reject GET, HEAD and unsupported content types.
- `Content-Type: application/json`; enforce a conservative body-size limit per provider adapter.
- Never accept credentials in URL path or query parameters.
- Do not log raw body, signature, Authorization header, tokens, email, phone, or full referrer.
- Return generic errors to callers; keep structured internal reason codes without secrets or payload values.
- Use a provider-specific route/adapter identity. Do not accept a caller-supplied provider name as proof of identity.

### Authentication and replay protection

Provider adapters must use the provider's documented signing scheme. Do not invent one universal signature format where providers differ.

- Verify the signature over the exact raw body and the provider-defined canonical request components.
- Where the provider signs a timestamp, enforce a bounded clock-skew window and reject stale requests.
- Require a stable provider event ID (or a provider-specific deterministic fallback documented and tested).
- If a provider offers no signed timestamp or nonce, document the residual replay window; the durable event receipt ledger still prevents repeated financial effects for the same event ID.
- Store provider secrets separately per provider, rotateable and revocable. Never reuse the click-ingress token or a single shared cross-provider token.
- Compare signatures in constant time after validating encoding and expected length.
- Reject duplicate signature headers, duplicate event-ID headers, ambiguous encodings and malformed JSON.

A timestamp check alone is not idempotency. An event ID alone is not authentication. Both signature verification and the database receipt ledger are required.

### Normalized event

The adapter should produce only validated values for the database function:

- provider ID (fixed by the route/adapter);
- provider event ID;
- SHA-256 digest of the exact raw body bytes;
- opaque click reference;
- external conversion ID;
- conversion type and status;
- amount/currency and optional commission amount/currency;
- occurred-at timestamp.

Workspace ID, direction ID, campaign ID, offer ID and click row ID must never be accepted from provider input. They are derived from the validated click graph inside the database function.

## Database atomicity and idempotency

The review draft `docs/sql/AFFILIATE-POSTBACK-ATOMIC-INGESTION-DRAFT.sql` is the target transaction boundary:

- Provider allowlist is disabled by default.
- Receipt uniqueness is `(provider_id, provider_event_id)`.
- Same event ID and same SHA-256 digest returns `duplicate` without writing financial rows.
- Same event ID with a different digest returns `conflict`.
- The click must resolve to a non-test click whose workspace, direction, campaign and offer agree with the corresponding parent records.
- Conversion identity is checked before status transitions.
- Commission creation/update and conversion status change happen in the same transaction.
- A failed conversion or commission write rolls back the receipt and all related changes.
- Raw provider payload is not persisted by this function.

The current SQL contract tests duplicates, conflicting replays, valid forward status transitions, refunds, tenant derivation, test-click rejection, cross-workspace/cross-direction attribution and simulated commission failure. Keep extending this disposable-database contract; do not use Production as a test environment.

### Important adapter invariant

The digest passed to SQL must be calculated from the exact raw request bytes, not a re-serialized parsed JSON object. JSON key order, whitespace and number formatting can change during parsing/stringification. Provider signature verification must also use the provider's documented raw/canonical representation.

## Migration plan

1. **Contract freeze:** document each supported provider's signature algorithm, event ID, timestamp semantics, retry behavior, status mapping, currency rules and refund model.
2. **Staging schema:** recover/validate the missing migration provenance and establish the complete workspace-aware affiliate schema in a disposable database or approved isolated Supabase branch.
3. **Adapter implementation:** add provider-specific POST verification, body limits, redacted structured logs, raw-body digest and normalized event mapping. No provider allowlist entry is enabled by default.
4. **Contract tests:** valid signature; invalid signature; stale timestamp; malformed/oversized body; duplicate headers; duplicate same event; same ID/different body; event retry; status-only update; refund; unknown click; test click; cross-workspace mismatch; commission-write failure; secret rotation.
5. **Staging end-to-end:** click -> provider action -> signed postback -> conversion + commission; verify exactly one ledger effect after provider retries.
6. **Compatibility window:** if an existing partner requires the legacy GET endpoint, keep a separate explicitly time-bounded adapter with query-token logging redaction and a unique rotatable per-provider credential. Do not allow the legacy endpoint to bypass receipt/idempotency controls.
7. **Cutover:** only after explicit owner approval, partner-by-partner, with monitoring and rollback plan. Disable legacy GET only after partner delivery is confirmed on the new endpoint.

## Release gates

- [ ] Original Production schema and missing migration source provenance reconciled.
- [ ] Disposable staging schema passes all atomic-ingestion contracts.
- [ ] Provider signature verification is implemented and tested for each actual provider.
- [ ] Raw-body digest, stable event ID and replay behavior verified.
- [ ] Provider allowlist remains disabled until partner-specific approval.
- [ ] No secrets appear in URLs, logs, CI output or repository history.
- [ ] End-to-end click/action/conversion/commission test passes in staging.
- [ ] Explicit approval obtained before changing live Edge Functions, secrets, database schema, provider callbacks or public routes.

## Explicitly not done

No Production migration, function replacement, secret rotation, provider onboarding, callback URL change, Cloudflare route or public traffic activation was performed. This document is a review contract, not a deployment instruction.

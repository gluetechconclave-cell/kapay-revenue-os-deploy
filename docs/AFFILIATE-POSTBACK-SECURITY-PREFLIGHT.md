# Affiliate conversion postback — live security preflight

**Status: read-only audit only. No live function, secret, or financial record was changed.**

## Current deployed function

The linked Supabase project has an ACTIVE `affiliate-postback` Edge Function, version 2, with `verify_jwt=false`.

Read-only source inspection found:
- It accepts `GET` requests.
- It accepts a shared token in either `Authorization: Bearer ...` or the URL query parameter `?token=`.
- It compares the token in constant-time, but there is no provider-specific HMAC/signature verification in the handler.
- It accepts source, click reference, conversion ID, status, amount, commission, currency and notes from query parameters.
- It writes to `affiliate_conversions` and `affiliate_commissions`, including upsert/update paths.
- A status-only callback can update commission status without a new commission amount.
- The callback uses a project secret key internally to perform privileged REST writes.

This is a financial write endpoint. A shared bearer token in a URL is not an adequate long-term partner authentication contract because URLs can be retained in browser history, proxy logs, analytics and referrer data. CORS is not authentication and does not protect server-to-server requests.

## Current data state

A read-only count query at this checkpoint returned:
- `affiliate_clicks`: 0
- `affiliate_conversions`: 0
- `affiliate_commissions`: 0
- `affiliate_payouts`: 0

Zero rows does not make an unauthenticated financial write path safe; it only means no existing rows were counted at the time of this check.

## Compatibility gap with the tenant event contract

The review-only `AFFILIATE-TRACKING-EVENTS-TENANT-DRAFT.sql` adds a required idempotency key contract and derives tenant context from the captured click. The current live postback does not provide `idempotency_key` and predates that contract. Its existing upsert key `source,external_conversion_id` is not a substitute for provider signature verification or tenant ownership enforcement.

## Required provider-specific design before changing the live endpoint

1. Inventory active affiliate networks and their official callback signature specifications.
2. Implement a separate verifier per provider: canonical payload, HMAC/signature algorithm, timestamp tolerance, key rotation and replay protection must match that provider's documentation.
3. Accept POST only; authenticate over the raw request body using provider signature headers. Never accept authentication secrets in query parameters.
4. Resolve provider/network identity from a server-side allowlist, not a caller-supplied arbitrary `source`.
5. Require a captured `click_ref`, resolve the click server-side, and derive workspace/direction/campaign/offer only from the click row.
6. Generate a deterministic, provider-scoped idempotency key after successful signature verification; reject replayed or conflicting events.
7. Validate allowed status transitions and immutable conversion identity; never let a callback silently reassign a conversion to another click or tenant.
8. Write conversion and commission in a transaction or through a single database RPC with a redacted audit event. Avoid partial success where a conversion is saved but its commission write fails.
9. Add provider fixtures, invalid-signature, expired-timestamp, replay, duplicate, cross-workspace, amount/currency and partial-write tests.
10. Replace the live function only after staging verification and explicit owner approval.

## Explicitly not done

No postback function deployment/replacement/disable, no secret inspection or rotation, no SQL writes, no financial writes, no RLS/grants/migrations, and no public routing changes were performed.

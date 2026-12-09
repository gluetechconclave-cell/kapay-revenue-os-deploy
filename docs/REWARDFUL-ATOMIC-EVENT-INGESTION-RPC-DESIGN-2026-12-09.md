# Rewardful atomic event ingestion RPC — design contract — 2026-12-09

Status: design only. No executable RPC or migration is created by this document.

## Goal

Provide one database transaction boundary for every verified Rewardful webhook delivery. The handler must never write the receipt, sale, commission, referral mapping or adjustment through separate REST calls.

The database function accepts a normalized, allowlisted event—not raw HTTP bytes, secrets, arbitrary browser data or customer PII.

## Trust boundaries

1. Edge handler reads a bounded raw request body.
2. Handler verifies Rewardful HMAC against the exact raw bytes before parsing.
3. Handler validates JSON envelope and exact provider event type allowlist.
4. Handler normalizes only required financial/provider identifiers and computes SHA-256 over the original raw body.
5. Handler calls one service-only RPC.
6. RPC derives workspace/direction from a trusted KAPAY click row; it does not accept tenant IDs from the request.
7. RPC commits the receipt and all event effects together, or commits a durable quarantine receipt with no partial business effects.

The browser must never call this RPC. No client-provided `workspace_id`, `direction_id`, `click_id`, campaign, offer, destination URL or payout decision is authoritative.

## Proposed RPC boundary

Conceptual signature (types are illustrative; final PostgreSQL composite types/JSONB contract require a separate implementation review):

```sql
private.ingest_rewardful_event_v1(
  p_provider_event_id text,
  p_provider_request_id text,
  p_event_type text,
  p_payload_sha256 bytea,
  p_normalized_event jsonb
) returns table(outcome text, receipt_id uuid, outcome_code text)
```

The normalized event object must be validated against an exact event-specific schema. JSONB is transport between the trusted edge handler and the function only; it is not stored as a raw payload. Reject unknown keys, wrong JSON types, oversized arrays, invalid currency/scale, negative amounts and malformed provider IDs.

The final function must have a fixed `search_path`, be SECURITY DEFINER only if a separate security review proves it necessary, revoke execution from PUBLIC/anon/authenticated, and grant EXECUTE only to the backend service role. Prefer SECURITY INVOKER where grants allow safe execution.

## Transaction algorithm

1. Validate function arguments and digest length (32 bytes). Reject before receipt creation when the normalized envelope is structurally invalid.
2. Insert `affiliate_provider_event_receipts_v2` as `received` with unique key `(provider_id, provider_event_id)`, using `ON CONFLICT DO NOTHING`.
3. If a receipt already exists, lock it:
   - same digest: return `duplicate` with prior processing state; do not reapply effects;
   - different digest: append a digest-conflict record (separate table required), return `conflict`; never overwrite the original digest or effects.
4. Resolve attribution only from a trusted server-side binding: provider referral UUID plus KAPAY first-party checkout/click context. Resolve the actual click row and derive workspace/direction from it. If no unambiguous mapping exists, set receipt to `quarantined` with a bounded outcome code and commit no sale/commission/adjustment rows.
5. Lock the provider sale identity row (or insert it under the provider/sale unique key). Original sale amount/currency/scale/provider identity are immutable. A mismatch against an existing financial basis is quarantined, not overwritten.
6. Insert/update only mutable provider lifecycle fields (state, deletion marker, provider-updated timestamp) under monotonic timestamp rules. Stale provider updates cannot regress state.
7. Insert each provider commission under its own provider commission identity. One sale may have multiple commissions. Financial basis is immutable; payable eligibility remains false until a separate reviewed finance decision.
8. Insert sale refunds/reversals into the sale adjustment ledger and commission adjustments into the commission adjustment ledger. Never derive a commission reversal by applying a sale refund percentage unless provider data explicitly supplies that commission adjustment.
9. Enforce adjustment identity uniqueness, append-only behavior, currency/scale consistency, serialized cumulative bounds, and post-payout recovery accounting policy.
10. Mark receipt `processed` with `processed_at` and a non-sensitive outcome code. Commit once. Any unexpected DB error rolls back receipt and all event effects; handler returns non-2xx so provider retry can occur.

## Event and financial semantics

- Event ID is the webhook idempotency key.
- Request ID is diagnostic only and is not a business identity.
- Sale, commission and adjustment IDs are separate provider object identities.
- Provider status is preserved verbatim after enum/length validation; internal payout state is not inferred from it.
- Sale refunds and commission reversals remain separate ledgers.
- Multiple partial refunds are append-only and cumulatively bounded by the sale amount.
- Provider cumulative snapshots must not be ingested as new incremental adjustments. The exact Rewardful refund payload semantics must be verified with official docs and merchant-supplied test deliveries before enabling refund event types.
- No raw webhook body, signature, API key, secret, email, name, address or payment data is stored in the receipt ledger.

## Durable acknowledgement policy

| Result | Database outcome | HTTP response |
|---|---|---|
| New valid event | receipt + all effects committed as processed | 2xx |
| Exact redelivery | existing digest matched; no effects repeated | 2xx |
| Same event ID, different digest | conflict durably recorded; original receipt unchanged | 2xx only after conflict record commit |
| Valid but unsupported/missing attribution | receipt durably quarantined; no partial business writes | 2xx only after quarantine commit |
| Transient DB/lock/serialization error | full transaction rollback | non-2xx for provider retry |
| Invalid signature/body/envelope | no receipt or business writes | 4xx |

A dedicated append-only table, `private.affiliate_provider_event_conflicts`, is now drafted in `docs/sql/REWARDFUL-EVENT-CONFLICTS-DRAFT.sql`; the contract test checks unique conflict digest identity and immutability. The atomic RPC must insert into this table before returning a durable conflict acknowledgement.

## Required tests before handler integration

1. New event creates receipt + referral mapping + sale + N commissions atomically.
2. Exact same event ID/digest returns duplicate and creates no second financial object.
3. Same event ID/different digest appends one conflict record and leaves original receipt unchanged.
4. Different event IDs racing to create the same sale/commission object do not duplicate financial objects.
5. Sale event with unverified/missing/cross-tenant referral is durably quarantined with zero sale/commission writes.
6. A failure after receipt insert rolls back the receipt and every child write.
7. A failure after sale insert rolls back sale and commission rows.
8. A failure after one of several commissions rolls back all commissions and receipt.
9. Duplicate adjustment ID across distinct events is idempotent or quarantined according to matching content; never double-counted.
10. Concurrent partial sale refunds cannot exceed sale amount.
11. Concurrent commission adjustments cannot exceed commission amount.
12. Stale provider updates cannot regress lifecycle state.
13. Provider status changes do not change internal payable eligibility.
14. Unknown event types cannot reach generic business-write branches.
15. Function execute grants are service-only; RLS/FORCE RLS and direct-table privileges are verified under anon/authenticated/service roles.
16. Raw payload, signature and PII are absent from persisted tables and logs.

## Release gates

- Restore provenance for the missing Production migration sources and reconcile the workspace-aware schema in a disposable rehearsal DB.
- Verify exact Rewardful webhook event names, signature header, retry behavior and refund object semantics against current official documentation and real merchant test deliveries.
- Implement conflict ledger and atomic RPC; pass all tests above including independent-session races.
- Wire a versioned POST handler that verifies raw-body HMAC before parse and calls only the RPC.
- Run provider test deliveries in isolated staging.
- Obtain explicit approval before any Production schema change, secret creation, endpoint exposure, Cloudflare change or deployment.

Current status remains NO-GO for Production cutover.


## Prototype implementation added (review-only)

A first PostgreSQL implementation draft now exists at
`docs/sql/REWARDFUL-ATOMIC-EVENT-INGESTION-RPC-DRAFT.sql`.

It implements a SECURITY INVOKER/service-role-only transaction boundary for
KAPAY-normalized `sale`, `sale_adjustment` and `commission_adjustment`
objects. It:
- inserts and locks the event receipt;
- treats same event ID + same digest as a duplicate;
- durably records same event ID + different digest in the conflict ledger;
- resolves only an already verified referral attribution and derives tenant/click
  lineage from that trusted row;
- inserts a sale and its commission objects in the same transaction;
- durably quarantines missing referral/sale/commission mappings;
- records sale and commission adjustments through their append-only ledgers;
- treats matching repeated adjustment IDs as idempotent and quarantines
  conflicting financial identities;
- relies on database constraints/triggers for financial immutability and refund caps;
- rolls back the receipt and all effects if an unexpected validation/database
  exception escapes.

The `kind` values are KAPAY adapter vocabulary, not asserted Rewardful event
names. Exact provider event mapping, webhook signature/header, refund semantics,
and real payload normalization remain unverified and must not be guessed.

The disposable contract has been expanded to cover sale + commission atomic
writes, exact redelivery, digest conflict durability, missing-referral quarantine,
sale and commission adjustments, adjustment redelivery, rollback after receipt
insert, and service-role-only function execution. CI validation for the latest
revision is pending.

This prototype does not yet handle provider lifecycle update reconciliation,
provider deletion events, payout transitions, manual referral capture RPC, or
recovery after payout. Production cutover remains NO-GO.


## Concurrency and conflict-integrity hardening — follow-up

The RPC adjustment branches now acquire `FOR UPDATE` on the sale or
commission parent row before inserting an adjustment. This matches the
integrity trigger lock mode and avoids a lock-upgrade deadlock pattern in
which two sessions first hold `FOR KEY SHARE` and then both attempt to
upgrade to `FOR UPDATE`.

The event-conflict table now has a restrictive foreign key to the original
receipt identity, plus a BEFORE INSERT guard that checks
`original_payload_sha256` against the receipt's immutable digest. Contract
tests cover orphan conflict records and incorrect claimed original digests.

The independent-session concurrency fixture now loads the actual RPC and
tests competing sale and commission adjustment calls through that RPC, in
addition to direct ledger-trigger races. The new revision still requires a
fresh GitHub Actions run before these changes can be marked CI-passed.

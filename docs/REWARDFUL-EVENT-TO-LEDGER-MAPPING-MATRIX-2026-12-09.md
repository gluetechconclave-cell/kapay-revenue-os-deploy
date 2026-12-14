# Rewardful event-to-ledger mapping matrix — 2026-12-09

Status: review contract / draft. This document does not authorize provider onboarding, production writes, migrations, or deployment.

## 1. Verified envelope facts

The documented webhook envelope contains top-level `object`, `event`, and `request`. The event metadata includes `event.id`, `event.type`, `event.created_at`, and `event.api_version`; delivery metadata includes `request.id`. The signature is `X-Rewardful-Signature`, computed as HMAC-SHA256 over the raw request body with the endpoint signing secret. Verify the signature against raw bytes before parsing JSON. A successful delivery receives HTTP 200; non-200 responses are retried with exponential backoff (up to three days).

These envelope facts do not establish the exact merchant-specific shape or semantics of every nested object.

## 2. Event mapping and release gates

| Provider event | Intended normalized operation | Safe behavior now | Evidence required before enabling |
|---|---|---|---|
| `sale.created` | Immutable sale + commission financial bases; initial lifecycle watermark | Existing atomic RPC contract can accept a normalized sale fixture only | Redacted real merchant delivery; exact sale/commission identity, amounts, currency, referral relation, object update timestamp and commission nesting |
| `sale.updated` | Lifecycle reconciliation only; never rewrite financial basis | Do not wire to ingestion adapter | Real payload; authoritative `sale.updated_at` field and state mapping; verify event ordering semantics |
| `sale.refunded` | Append-only sale refund adjustment(s), potentially with separate commission reversal(s) | Quarantine / do not create adjustment from an assumed amount | Determine whether payload is cumulative snapshot or delta; stable refund/adjustment identity; amount sign and currency semantics; repeated and partial-refund examples |
| `sale.deleted` | Monotonic sale tombstone | Lifecycle draft supports tombstone semantics in isolated tests | Real deletion delivery and confirmation whether deletion is reversible or terminal |
| `commission.created` | Immutable commission financial basis and initial provider state | Do not assume it is always nested in `sale.created` | Redacted delivery; commission identity, amount, currency, state, parent sale relation |
| `commission.updated` | Lifecycle-only state reconciliation | Draft RPC tested in disposable PostgreSQL; not connected to live ingestion | Real payload; state allowlist, object update timestamp and paid timestamp semantics |
| `commission.paid` | Provider lifecycle state `paid` + provider `paid_at` | Keep distinct from KAPAY internal payable approval and payout | Real payload; exact paid timestamp and whether event is authoritative for the full commission |
| `commission.voided` | Provider lifecycle state `voided` | Do not treat as a KAPAY payout or internal approval | Real payload; void semantics and whether a reversal adjustment is separately emitted |
| `commission.deleted` | Monotonic commission tombstone | Lifecycle draft supports tombstone semantics in isolated tests | Real deletion delivery and terminality/reversal semantics |

## 3. Identity and ordering contract

- `event.id` is the provider event idempotency key.
- `request.id` is delivery diagnostics only; it is not the business event identity.
- `object.id` identifies the provider sale or commission object.
- Provider object `updated_at` is required as the primary lifecycle ordering watermark. Envelope `event.created_at` is the secondary ordering key; `event.id` with bytewise `COLLATE "C"` ordering is the deterministic final tie-breaker.
- Missing incoming ordering timestamps, or an existing object watermark without the persisted secondary watermark, must quarantine the lifecycle mutation. Do not substitute local receipt time.
- Exact same event id + same payload digest is a duplicate. Same event id + different digest is a durable conflict.
- A tombstone is monotonic in the current contract: ordinary updates cannot resurrect a deleted provider object.

## 4. Financial invariants

- Provider lifecycle state is separate from KAPAY internal payable eligibility, approval, and payout state.
- Sale and commission financial bases are immutable after initial ingestion.
- Refunds and commission reversals are append-only adjustments with stable provider adjustment identities; never overwrite the original amount.
- A sale refund snapshot must reconcile to the sum of its append-only sale adjustments and may not exceed the original sale amount.
- Commission reversal limits are checked against the commission basis.
- All monetary values are integer minor units with explicit currency and scale. Do not use JavaScript floating-point arithmetic for ledger values.
- Sale refund and commission reversal are separate ledger facts; one must not be inferred from the other without provider evidence.

## 5. Required merchant test-delivery bundle

Request one redacted example for each available event type above, including:
1. a normal sale with one commission and a sale with multiple commissions;
2. sale update before and after a later update, plus a deletion;
3. a partial refund, a second partial refund, a repeated delivery, and a full refund;
4. commission created, updated, paid, voided, and deleted;
5. the same event redelivered and an event with conflicting content if the provider test facility can safely produce it.

Redact names, email addresses, IP addresses, payment identifiers, customer data, secrets, and signature values. Preserve event IDs, request IDs, object IDs, nesting, numeric amounts, currency, state values, timestamps, and field names. Do not redact or normalize timestamp formats before the sample is reviewed.

## 6. Adapter transaction boundary

When evidence is complete, the adapter must verify the raw-body HMAC, parse and validate the documented envelope, normalize only allowlisted fields, then process receipt ingestion and the relevant lifecycle/adjustment operation in one database transaction. Return 2xx only after durable processing, duplicate recognition, or durable quarantine. Transient database failures must remain retryable. Never store raw request bodies, signatures, secrets, or unnecessary PII.

The lifecycle reconciliation RPC remains deliberately unconnected to `ingest_rewardful_event_v1`. No provider event mapping is enabled by this document.

## 7. Explicit unresolved questions

- Does each sale/commission object expose a reliable `updated_at` on every lifecycle event?
- Are `sale.refunded` amounts cumulative or per-refund deltas, and where is the stable refund ID?
- Does a commission reversal arrive as a separate event/object, or only as a commission state transition?
- Can a commission be paid and later voided, and what is the provider's authoritative correction path?
- What is the exact relationship between the browser referral UUID and webhook referral UUID for the merchant integration?
- What currency minor-unit scale applies to every supported currency?

Until these are answered from merchant test deliveries and provider documentation, lifecycle adapter wiring and refund automation remain release-blocked.

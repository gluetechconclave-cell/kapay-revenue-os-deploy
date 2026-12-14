# Rewardful attribution, money and refund mapping — design gate — 2026-12-09

**Status: design only. No provider account, endpoint, API key, secret, database, Production resource or Cloudflare setting was changed.**

## 1. Confirmed attribution capture path

Rewardful's official JavaScript API documentation establishes a practical referral-ID capture path:

- Rewardful.referral returns the current visitor's Rewardful referral UUID (or an empty string when the visitor is not referred).
- Rewardful recommends reading it inside rewardful('ready', ...).
- A form marked data-rewardful="true" receives a hidden referral input automatically; the submitted form includes this UUID.
- Rewardful recommends sending the referral UUID to the merchant's server and storing it with the customer/Stripe record for later attribution.
- The Rewardful referral UUID is a provider identity, not a KAPAY click_ref.

Official sources:
- https://developers.rewardful.com/javascript-api/overview
- https://developers.rewardful.com/rest-api/referrals/object
- https://developers.rewardful.com/rest-api/referrals/list

This removes the earlier assumption that there is no supported capture route. It does not prove that the current KAPAY application has a Rewardful integration or that a submitted referral UUID is trustworthy by itself.

## 2. Recommended attribution model

Introduce a provider-attribution mapping in the isolated target schema, conceptually:

| Field | Purpose |
|---|---|
| id | Internal primary key |
| provider_id | rewardful |
| provider_referral_id | Rewardful UUID, unique per provider |
| click_id | FK to KAPAY affiliate_clicks.id |
| click_ref_snapshot | Immutable KAPAY click_ref snapshot |
| workspace_id, direction_id, campaign_id, offer_id | Derived from trusted click lineage |
| attribution_method | server_checkout_capture or verified_provider_sync |
| verified_at, created_at, updated_at | Audit timestamps |

Required constraints and rules:

1. Unique (provider_id, provider_referral_id); one Rewardful referral cannot resolve to multiple KAPAY clicks.
2. Composite tenant/lineage constraints must prove the referenced click, campaign, offer, workspace and direction are the same lineage. Derive these fields from the click row, never from the browser or webhook.
3. Keep the provider referral UUID separate from KAPAY click_ref. Never copy one into the other.
4. Treat the browser-submitted referral UUID as an untrusted attribution claim until server-side validation.
5. At signup/checkout, the server must independently resolve the first-party KAPAY click context (prefer a signed, HttpOnly first-party attribution cookie or a server-side session reference). Do not accept an arbitrary click_ref supplied by the browser.
6. Verify the Rewardful referral exists and is associated with the expected merchant/campaign using a server-side Rewardful API lookup or a verified provider event/reconciliation process. The Rewardful API secret must remain server-side and must never be sent to the browser or committed.
7. Bind the verified Rewardful referral UUID to the trusted KAPAY click in one transaction. A repeated identical binding is idempotent; a second, conflicting click binding is quarantined for manual review, not overwritten.
8. If there is no KAPAY click, no Rewardful referral, or verification fails, retain the business signup/payment but mark affiliate attribution as unresolved. Never fabricate a click or commission.

### Capture sequence

1. KAPAY click ingress creates the internal click row and returns/sets an opaque first-party attribution context.
2. The landing page loads Rewardful. After its documented ready callback, capture Rewardful.referral only when non-empty; the Rewardful hidden form field may be used where the integration uses standard forms.
3. Signup/checkout sends the Rewardful referral UUID together with the first-party session context. It does not send authoritative workspace, direction, campaign, offer or commission values.
4. The server resolves the KAPAY click from its trusted session/cookie, validates the referral UUID with Rewardful, checks that the referral and click are not already bound elsewhere, and persists the mapping.
5. Later Rewardful sale/commission webhooks resolve object.sale.referral.id through this mapping to the internal click. Missing or conflicting mappings are not auto-attributed.

**Important limitation:** Rewardful's public docs establish JavaScript referral capture and the referral API, but do not establish a KAPAY click identifier being echoed in Rewardful webhook objects. Server-side binding at signup/checkout is therefore the preferred join. A provider API lookup is a verification step, not a substitute for the KAPAY click context.

## 3. Provider event and business object identity

Keep these identities distinct:

- event.id: durable webhook event idempotency key.
- request.id: delivery/request diagnostic identifier only.
- object.id: provider business object ID (sale, commission, referral, etc.).
- sale.referral.id: attribution join key to provider_referral_id.
- sale.id and commission.id: separate financial object identities.

A single sale may have more than one commission-related event. Do not use commission.id as a replacement for event.id, and do not collapse distinct sales into one conversion solely because they share a referral.

Recommended internal identity:
- conversion/sale identity: (provider_id, sale.id), subject to provider sample verification and documented event semantics;
- commission identity: (provider_id, commission.id);
- event receipt identity: (provider_id, event.id).

The current atomic-ingestion draft uses one external_conversion_id and one commission per conversion. That is too narrow for the provider's separate sale and commission objects unless a deliberate one-sale/one-commission invariant is proven. Before implementing Rewardful, extend the target model to represent one sale and one or more commission records, each with its own provider object ID, while keeping event receipts separate.

## 4. Exact money normalization

Rewardful documents commission amount as an integer number of cents and sale amounts/refunds as integer cent fields.

Rules:

1. Preserve original provider integers exactly: amount_minor, sale_amount_minor, refund_amount_minor; use PostgreSQL bigint with non-negative checks.
2. Preserve currency as the provider's ISO currency code.
3. Persist the documented scale (currently cents = 2) alongside the raw integer. Do not use JavaScript binary floating-point for financial calculations.
4. Normalize in PostgreSQL using exact numeric arithmetic, e.g. amount_minor::numeric / 100::numeric, only after provider cents semantics and supported currencies are confirmed for the actual account.
5. Do not round via Number(value) / 100, parseFloat, or a floating-point intermediate.
6. Validate normalized amount against internal numeric precision and business limits before posting.
7. Store commission currency separately from sale currency if provider objects permit them to differ. Never assume the two are equal.
8. Reject or quarantine unsupported currency/scale combinations; do not silently reinterpret them.

Example: 12345 provider cents → exact numeric 123.45. This is a unit conversion, not a commission-rate calculation.

## 5. Commission state mapping — unresolved business decision

Rewardful documents states pending, due, paid, and voided. KAPAY's draft currently uses internal commission states pending, approved, rejected, reversed, and paid.

Do not finalize a lossy mapping until product/finance policy is approved. Recommended storage:
- preserve provider_state exactly;
- preserve provider transition event and timestamps;
- keep internal operational state separate;
- derive payable eligibility from an explicit reviewed rule, not a guessed string mapping.

Candidate interpretation for review only:
- pending: provider commission pending; internal payable eligibility remains pending.
- due: provider says commission has reached due state; may map to internal approved/payable only if KAPAY's approved state means eligible for payout, not merely accepted.
- paid: map to paid only after a verified provider event and reconciliation of payout identity/amount/currency.
- voided: preserve as voided provider state; do not automatically map to conversion refunded or commission rejected. It may require a reversal entry, depending on whether the commission was previously accrued or paid.

No candidate mapping above is authorized for production.

## 6. Partial refunds and adjustment ledger

The current draft treats conversion amount/currency as immutable and models a refund as a status transition. That cannot faithfully represent partial refunds or repeated refund adjustments.

Add an append-only financial adjustment ledger to the isolated target schema, conceptually:

| Field | Purpose |
|---|---|
| id | Internal primary key |
| workspace_id, direction_id, offer_id | Tenant and direction lineage |
| commission_id | Related internal commission |
| provider_id | Provider namespace |
| provider_adjustment_id | Stable provider refund/reversal identity |
| adjustment_type | refund, reversal, correction |
| amount_minor | Signed integer; never overwrite original commission |
| currency | Currency code |
| provider_state | Original provider state |
| effective_at, source_event_id, created_at | Audit and idempotency data |

Rules:
- Never overwrite the original sale or commission amount to represent a refund.
- Each distinct refund/reversal must have a stable idempotency identity.
- Record cumulative refunded amount and enforce it cannot exceed the original captured sale amount unless a separately reviewed correction event allows it.
- Recalculate net commission only from the original commission plus immutable adjustments under a documented rate/rounding policy.
- Support multiple partial refunds, a later full refund, duplicate webhook deliveries, out-of-order events and corrections.
- A refund after payout creates a payable balance/recovery item; it must not silently rewrite a completed payout.
- Currency must match the source financial object unless an explicit FX ledger is designed.
- Reconcile provider totals against the adjustment ledger before a payout is marked settled.

## 7. Event handling matrix

| Event family | Target handling |
|---|---|
| referral.created | Verify and bind only when a trusted KAPAY click context exists; otherwise store as unresolved provider attribution. |
| referral.lead / referral.converted | Update provider referral lifecycle metadata; do not create a financial commission by itself. |
| sale.created / sale.updated | Upsert sale by provider sale ID; preserve amount/refund snapshots and event history. |
| sale.refunded | Append refund adjustment(s); never overwrite original sale amount. |
| commission.created / commission.updated | Upsert commission by provider commission ID; preserve provider state and exact integer amount. |
| commission.paid | Reconcile payout/payment evidence before marking settled. |
| commission.voided | Preserve voided state and append reversal only under reviewed rules. |
| sale.deleted / commission.deleted | Do not hard-delete financial history; mark provider object unavailable/deleted and reconcile. |
| payout.* | Separate payout ledger; do not treat payout event as a sale conversion. |

Webhook event allowlist must be configured to events actually required. Unknown event types may be acknowledged only under a deliberate, observable ignore policy. Unsupported financial transitions must fail closed and remain retryable or enter a durable quarantine path; do not return 200 after silently dropping financial meaning.

## 8. Atomic processing and acknowledgement contract

- Verify HMAC against the exact raw body before JSON parsing or database writes.
- Enforce a bounded body size and strict envelope/type/version validation.
- Use event.id as the receipt key; store request.id separately for diagnostics.
- Persist receipt, provider sale/commission snapshots, attribution resolution, conversion and adjustment entries in one transaction/RPC.
- A same event ID + same digest that is already durably processed may return HTTP 200.
- Same event ID + different digest is a security conflict: record/quarantine without mutating financial rows.
- Mapping miss or conflicting attribution must not create a conversion or commission.
- Transient DB/lock/serialization failure returns non-200 so Rewardful retries.
- Durable quarantine may return 200 only if the full signed event and reason are safely persisted and a replay/reconciliation process is guaranteed. Otherwise return non-200.
- Never use sequential PostgREST writes as a fallback.

## 9. Required tests before handler implementation

1. Referral UUID captured through the documented Rewardful ready/form path.
2. Missing/empty referral leaves ordinary signup intact and creates no affiliate attribution.
3. Forged referral UUID fails server-side provider validation.
4. Forged KAPAY click_ref/workspace/direction/campaign/offer from browser is ignored.
5. Verified referral binds once to the correct first-party click.
6. Same referral + same click is idempotent; same referral + different click is quarantined.
7. Unknown click, expired click context, cross-workspace/cross-direction mismatch fail closed.
8. Exact integer-cent normalization, including very large values and zero; no floating-point rounding.
9. Unsupported currency/scale rejected.
10. One sale with multiple commission IDs does not collapse commissions.
11. Repeated event ID + same digest is duplicate; same event ID + changed digest is conflict.
12. Multiple partial refunds, duplicate refund, cumulative refund, full refund after partial refund.
13. Refund after payout produces a recovery balance rather than rewriting payout history.
14. Out-of-order sale/commission/refund events reconcile deterministically.
15. Provider states due, voided, paid retain exact provider state and do not use unapproved mapping.
16. RPC rollback on injected failure; HTTP response is non-200 on transient DB failure.
17. No raw PII, API secret, signing secret or complete webhook body is written to ordinary logs.

## 10. Release gate

The official JavaScript documentation provides a supported way to capture Rewardful referral UUIDs at signup/checkout. This is a viable design path for the missing referral-to-click join, provided KAPAY's first-party click context is bound and verified server-side.

Still NO-GO for provider activation or Production cutover:
- no Rewardful account/API secret/webhook configured;
- no real test payloads from the merchant's account reviewed;
- no referral-to-click mapping table or verified checkout binding implemented;
- current RPC shape assumes one conversion/one commission and lacks sale/commission object ledgers and partial refund adjustments;
- migration provenance and workspace-aware Production schema blockers remain open;
- current handler still does not invoke the HMAC helper.

Next implementation stage is to revise the isolated schema/RPC contract and tests to model provider referral mapping, sale identity, commission identity and append-only adjustments. Only after disposable PostgreSQL tests pass should a Deno adapter be implemented. Production remains untouched.

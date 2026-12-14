# Rewardful webhook event-to-ledger mapping audit — 2026-12-09

Status: provider event catalog confirmed; financial normalization remains partially blocked.
This is a design/audit artifact only. No Production changes.

## Verified webhook envelope

Rewardful sends a JSON POST with three root keys:
- `object`: the business object which triggered the event; structure follows the corresponding REST API object.
- `event`: metadata including `id`, `type`, `created_at`, and `api_version`.
- `request`: per-delivery metadata including `id`.

Use `event.id` as the idempotency key. `request.id` identifies a delivery attempt only.
Rewardful treats HTTP 200 as success; non-200 responses are failures and are retried with
exponential backoff for up to three days.

## Verified signature contract

Header: `X-Rewardful-Signature`.
Algorithm: HMAC-SHA256 over the exact raw request body using the endpoint Signing Secret.
The raw bytes must be verified before JSON parsing. Do not normalize whitespace or reserialize
JSON before signature verification.

## Official event families relevant to the ledger

The official event catalog documents:
- Referral: `referral.created`, `referral.lead`, `referral.converted`, `referral.deleted`.
- Sale: `sale.created`, `sale.updated`, `sale.refunded`, `sale.deleted`.
- Commission: `commission.created`, `commission.updated`, `commission.paid`,
  `commission.voided`, `commission.deleted`.

The catalog also documents affiliate, affiliate-link, affiliate-coupon and payout event families.
They are not financial-ledger writes in the first Rewardful adapter version.

## Safe normalization decisions

| Provider event | KAPAY handling | Reason / gate |
|---|---|---|
| `referral.created` | attribution candidate only; quarantine/review until first-party click binding is verified | Referral object has a UUID `id`; do not accept tenant or click lineage from webhook |
| `referral.lead` | update referral lifecycle only after schema contract exists | Lead is not a paid conversion |
| `referral.converted` | candidate conversion signal; not a sale or commission by itself | Event marks paying customer conversion, but commission/sale records are distinct |
| `sale.created` | candidate normalized sale | Need actual merchant sample to establish exact sale object fields and cents semantics |
| `sale.updated` | lifecycle reconciliation only | Do not rewrite immutable financial basis |
| `sale.refunded` | quarantine/reconcile; do not treat refund snapshot as incremental adjustment | Commission object exposes nested sale `refund_amount_cents` as a cumulative field; exact sale webhook schema and partial-refund semantics need sample |
| `sale.deleted` | tombstone/reconciliation, never physical ledger deletion | Preserve financial audit history |
| `commission.created` | candidate commission record | Commission REST object documents UUID `id`, integer `amount` in cents, ISO currency and state |
| `commission.updated` | mutable lifecycle update only | Commission amount/currency/provider identity remain immutable after first accepted basis |
| `commission.paid` | lifecycle event; does not alone authorize KAPAY payable eligibility | Provider `paid_at` is a provider fact, not internal finance approval |
| `commission.voided` | lifecycle event; map provider state to voided only after monotonic ordering checks | Keep provider state separate from internal payable state |
| `commission.deleted` | tombstone/reconciliation | No deletion of ledger history |

## Monetary semantics established from official object docs

The commission object documents:
- `id`: unique UUID;
- `amount`: integer monetary value in cents;
- `currency`: ISO currency;
- `state`: `pending`, `due`, `paid`, or `voided`;
- `paid_at` and `voided_at`;
- nested `sale` with `charge_amount_cents`, `refund_amount_cents`, and `sale_amount_cents`.

For USD commission amounts, a candidate conversion is integer amount with scale 2. Do not assume all currencies use two decimals. The adapter must use a currency exponent table or explicitly verified provider contract; never infer scale from a JS floating-point number.

## Explicit blockers before enabling a production adapter

1. Rewardful docs do not expose a standalone Sale object page in the current event catalog. Obtain actual merchant sample deliveries for `sale.created`, `sale.updated`, and partial/full `sale.refunded`.
2. Confirm whether `sale.refunded` is a cumulative snapshot, event delta, or contains a stable refund object/ID. The nested commission sale example exposes a cumulative `refund_amount_cents`; never create adjustment identity from amount alone.
3. Confirm relationship between the JavaScript `Rewardful.referral` UUID and webhook `object.referral.id` / `object.id` for each event family using a merchant test delivery.
4. Confirm currencies and minor-unit scales. Commission docs call amount cents; the adapter must not assume two decimals for every currency.
5. Obtain actual `commission.created/updated/paid/voided` and `referral.created/converted` payloads with PII redacted but identifiers/shape preserved.
6. Test delivery order/retries and stale `object.updated_at` handling. Rewardful docs describe retries but do not document an ordering guarantee.
7. Keep payout events outside this first adapter until a separate payout reconciliation and recovery model is approved.

## Implementation contract

- HMAC verification against raw bytes first.
- Parse only bounded JSON after signature success.
- Validate exact envelope and event-specific object shape.
- `event.id` = idempotency identity; `request.id` = diagnostics only.
- Provider identity is derived from route, never caller input.
- Do not trust browser-provided `click_ref`, workspace, direction, campaign, offer or tenant IDs.
- One atomic RPC call; no REST write fallback.
- 200 only after durable processed/duplicate/quarantine receipt. Transient DB failure returns non-200 for Rewardful retry.
- No raw webhook body, signature, secret, or PII persisted.

## Official references

- Event types: https://developers.rewardful.com/webhooks/event-types
- Request envelope and retry semantics: https://developers.rewardful.com/webhooks/requests
- Signed webhook HMAC: https://developers.rewardful.com/webhooks/signed-webhooks
- Commission object: https://developers.rewardful.com/rest-api/commissions/object
- Referral object: https://developers.rewardful.com/rest-api/referrals/object

This mapping is not a claim that the current RPC can yet consume raw Rewardful payloads.
The RPC vocabulary remains an internal normalized contract until merchant samples validate the adapter.

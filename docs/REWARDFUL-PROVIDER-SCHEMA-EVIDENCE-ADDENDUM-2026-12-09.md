# Rewardful provider schema evidence addendum — 2026-12-09

Status: public documentation review. This addendum narrows the event mapping contract; it does not authorize ingestion or Production changes.

## Officially documented facts

### Commission object

The Rewardful Developer Center's Commission object reference documents:
- `id` as a UUID;
- `created_at` and `updated_at`;
- integer `amount` in cents and ISO currency code;
- `state` allowlist: `pending`, `due`, `paid`, `voided`;
- `due_at`, `paid_at`, and `voided_at`;
- a nested `sale` object.

The List Commissions reference independently lists the same four commission states. Therefore these four values are supported by public provider documentation. The merchant delivery still needs to confirm exact webhook payloads and transitions for the specific account.

### Nested Sale object

The public Commission object example shows a nested Sale with:
- `id`;
- `created_at` and `updated_at`;
- `currency`;
- `charge_amount_cents`, `refund_amount_cents`, `tax_amount_cents`, and `sale_amount_cents`;
- nested `referral`.

This supports the existence of a Sale `updated_at` in the documented nested object example and an aggregate refund amount field. It does not establish a standalone Sale state vocabulary, nor does it define whether a `sale.refunded` webhook represents a cumulative snapshot, a per-refund delta, or a correction. It also does not establish a stable refund object ID.

### Webhook events

The official event catalogue lists:
- `sale.created`, `sale.updated`, `sale.refunded`, `sale.deleted`;
- `commission.created`, `commission.updated`, `commission.paid`, `commission.voided`, `commission.deleted`.

The webhook request documentation says the `object` is the resource record that triggered the event and follows the structure returned by the corresponding REST API object. The envelope also carries `event` and `request` metadata.

## Corrections to the implementation assumptions

1. Commission state allowlist `pending/due/paid/voided` is supported by provider documentation. Continue enforcing it in the SQL boundary.
2. Sale `updated_at` is evidenced in the nested Sale example. Use it as a candidate ordering watermark only after the real webhook payload confirms it is present and authoritative for the merchant's event stream.
3. No Sale state allowlist is established by the reviewed public references. Do not treat synthetic fixture values such as `completed` as Rewardful states. Do not add a guessed Sale state CHECK constraint or normalize a Sale state until provider evidence exists.
4. The aggregate `refund_amount_cents` field does not provide a stable per-refund identity or delta semantics. Keep automatic refund ledger insertion disabled.
5. Event names are documented, but that alone does not establish a safe mapping from each event to a KAPAY financial operation. In particular, `sale.refunded` remains quarantined until the merchant payload contract is established.

## Required tests and implementation gates

- Add explicit tests proving unsupported or unknown Commission states are rejected.
- Keep Commission `paid` dependent on a non-null `paid_at`; keep non-paid states from carrying a paid timestamp, subject to validation against real webhook samples.
- Do not validate Sale state against invented values. Until a Sale state model is confirmed, the adapter must not require or write a Sale state.
- Require redacted webhook samples for Sale create/update/refund/delete and Commission create/update/paid/voided/delete.
- For refund tests, require multiple partial refunds, repeated delivery, full refund, and any correction/reversal example, preserving event/object IDs, amounts, currency, and timestamps.

## References

- Rewardful event catalogue: https://developers.rewardful.com/webhooks/event-types
- Rewardful webhook request envelope: https://developers.rewardful.com/webhooks/requests
- Rewardful Commission object: https://developers.rewardful.com/rest-api/commissions/object
- Rewardful List Commissions: https://developers.rewardful.com/rest-api/commissions/list

No code, migration, database, secret, webhook endpoint, or deployment was changed as part of this review.

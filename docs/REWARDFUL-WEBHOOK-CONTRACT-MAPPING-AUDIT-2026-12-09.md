# Rewardful webhook contract and KAPAY mapping audit — 2026-12-09

**Status: official protocol researched; adapter mapping remains design-only. No webhook endpoint, provider account, secret, database or Production resource was changed.**

## Official Rewardful request contract

Sources:
- Signed webhooks: https://developers.rewardful.com/webhooks/signed-webhooks
- Webhook requests: https://developers.rewardful.com/webhooks/requests
- Event types: https://developers.rewardful.com/webhooks/event-types
- Commission object: https://developers.rewardful.com/rest-api/commissions/object
- Referral object: https://developers.rewardful.com/rest-api/referrals/object

Confirmed from Rewardful's official Developer Center:

1. Rewardful sends webhooks as JSON in an HTTP **POST** request.
2. The JSON body has three root keys: `object`, `event`, and `request`.
3. The event object includes `event.id`, `event.type`, `event.created_at`, and `event.api_version`; the request object has its own `request.id`.
4. The signature header is `X-Rewardful-Signature`.
5. Signature algorithm is HMAC-SHA256 over the **exact raw request body**, keyed by the endpoint Signing Secret. Rewardful's examples compare a hex-encoded HMAC digest to the header.
6. Rewardful recommends signature verification. The endpoint Signing Secret is available in the Rewardful dashboard's Webhooks page.
7. A successful endpoint response must be HTTP 200. Any non-200 is treated as failure; Rewardful retries failures with exponential backoff over the following three days.

The existing helper `supabase/functions/_shared/affiliate-postback-verification.ts` implements HMAC-SHA256 over raw bytes and expects a 64-character hex signature. Its algorithm/header contract matches the official Rewardful documentation. The helper is still **not imported or invoked** by `supabase/functions/affiliate-postback/index.ts`, which remains the legacy GET/shared-token handler.

## Event and identity mapping

Rewardful documents these relevant event families:

- `referral.created`, `referral.lead`, `referral.converted`, `referral.deleted`;
- `sale.created`, `sale.updated`, `sale.refunded`, `sale.deleted`;
- `commission.created`, `commission.updated`, `commission.paid`, `commission.voided`, `commission.deleted`.

The documented commission object includes:
- `id`: commission UUID;
- `amount`: integer in cents;
- `currency`: ISO currency code;
- `state`: `pending`, `due`, `paid`, or `voided`;
- nested `sale`, including `sale.id`, `sale_amount_cents`, `refund_amount_cents`, and nested `referral.id`.

The referral object has its own UUID and a `conversion_state` of visitor, lead, or conversion. A Rewardful referral ID is not automatically the same identifier as KAPAY's internal `affiliate_clicks.click_ref`.

## Blocking mapping gaps

The protocol is known, but the current internal atomic RPC is not yet a correct Rewardful adapter:

1. **Click attribution join:** the RPC accepts KAPAY `click_ref`. Rewardful commission payloads expose nested `sale.referral.id`, not KAPAY's internal click_ref. No verified persisted mapping from Rewardful referral UUID to KAPAY click exists in the live schema inventory. Do not assume the values are interchangeable.
2. **Event identity:** use `event.id` as the candidate provider event identity; `request.id` identifies a delivery request and should not be substituted without a documented idempotency decision. Preserve both in bounded, non-sensitive audit metadata only if needed.
3. **Money units:** Rewardful commission `amount` is integer cents. The internal draft expects decimal numeric amounts. Conversion must be explicit and tested using exact decimal arithmetic; never pass cents as major currency units.
4. **Status vocabulary:** Rewardful commission states (`pending`, `due`, `paid`, `voided`) differ from internal conversion states (`pending`, `approved`, `rejected`, `refunded`) and internal commission states. Do not silently map `due` to `approved` or `voided` to `refunded/reversed` without a reviewed business-state mapping.
5. **Refund semantics:** Rewardful sale payloads expose refund amount and sale amount in cents. The current internal draft treats conversion and commission amount/currency as immutable and models refund as a status transition. Partial refunds and recalculated commissions therefore need an explicit ledger/adjustment design, not an amount overwrite.
6. **Deletion and payout events:** deleted/paid/voided events need deliberate handling. They must not be converted into generic conversion rejection or silently ignored if they affect a previously recorded commission or payout.
7. **Acknowledgement semantics:** Rewardful expects HTTP 200 only after durable processing. Invalid signatures must be rejected before JSON parsing or database writes; transient database/lock/unique failures must return non-200 so Rewardful retries. A duplicate with the same event ID and digest may return 200 only after the stored receipt is known to be processed.

## Recommended adapter sequence

1. Accept only POST on a versioned provider-specific route; derive provider identity from the route, never from a body field.
2. Enforce a bounded body size, read raw bytes once, require `X-Rewardful-Signature`, and verify HMAC-SHA256 with the endpoint Signing Secret using constant-time comparison.
3. Only after successful signature verification, parse JSON and validate the expected top-level envelope and event API version.
4. Use `event.id` for durable event idempotency; retain `request.id` separately for delivery diagnostics.
5. Support only an explicit allowlist of relevant event types. Unknown event types should be safely acknowledged only if they are intentionally ignored by a documented policy; unsupported financial transitions should fail closed.
6. Resolve `sale.referral.id` through a verified attribution mapping to the KAPAY click and derive workspace/direction/campaign/offer from trusted stored rows.
7. Normalize cents to exact decimal units and apply a reviewed state/refund mapping.
8. Call one atomic RPC. Do not fall back to sequential PostgREST writes.
9. Return HTTP 200 only for accepted or durably recognized duplicate events. Return non-200 for retryable database failures and never acknowledge a failed transaction.
10. Add handler tests for raw-body signature validity, tampering, missing signature, malformed JSON, unsupported event type, oversized body, repeated event delivery, mapping misses, exact cents conversion, status/refund transitions, RPC failure and response-code behavior.

## Release gate

Rewardful's cryptographic signature protocol is now verified against official documentation, and the existing helper matches that protocol. This resolves only the signature-spec uncertainty.

The handler remains unwired, the current Production schema lacks workspace ownership and the provider receipt ledger, and the referral-to-click mapping plus commission/refund state mapping are unresolved. Therefore **NO-GO** remains for enabling Rewardful webhook delivery or Production postback cutover.

No Rewardful account settings or webhook endpoints were accessed. No signing secret was created, read, stored, rotated or deployed. No Production or Cloudflare changes were made.

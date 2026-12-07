# Affiliate enrollment attribution and postback v2

**Status: implementation contract. Depends on the catalogue/enrollment ADR in PR #16. Review-only; no live handlers or database objects changed.**

## Purpose

Replace the current legacy `affiliate_offers` tenant assumption with the workspace enrollment model. The attribution chain becomes:

`provider callback → verified provider event → global click_ref → affiliate_click → tracking_link → campaign → workspace_offer enrollment → conversion → commission ledger`

The callback must never choose its own tenant, direction, campaign, offer, commission owner, or payout profile. Those facts are derived from a previously recorded click and the campaign's workspace enrollment.

## Required schema contract

- `affiliate_campaigns.workspace_offer_id` is the canonical campaign binding introduced by the catalogue/enrollment draft.
- `affiliate_tracking_links.workspace_offer_id` is derived from the campaign and is immutable after link creation.
- `affiliate_clicks.workspace_offer_id` is derived from the active tracking link; client-supplied workspace/direction/campaign/enrollment values are ignored.
- `affiliate_conversions.workspace_offer_id` is derived from the click.
- `affiliate_commissions.workspace_offer_id` is derived from the conversion.
- Composite foreign keys include `workspace_id`, `direction_id`, and `workspace_offer_id` wherever the relationship crosses a workspace boundary.
- Legacy `offer_id` columns remain for historical reads until a separate, evidenced migration maps them. New attribution does not use legacy `affiliate_offers` as an ownership boundary.
- `click_ref` remains globally unique because provider callbacks do not contain trusted workspace context.

The target schema must fail preflight if the enrollment table, campaign binding, membership helpers, or required composite keys are absent. It must not silently fall back to legacy offer ownership.

## Provider callback protocol

1. Accept **POST only**. Reject GET, query-string secrets, unknown content types, oversized bodies, malformed JSON and unsupported encodings.
2. Resolve provider identity from a configured endpoint/route, not a user-controlled field alone.
3. Verify the provider's documented signature over the exact raw request body. For providers that support timestamped HMAC, sign `timestamp + "." + raw_body`; validate timestamp against a short replay window and compare signatures in constant time. Do not invent one generic signature format for all providers.
4. Store provider signing secrets only in the server-side secret store. Never return, log, or persist the secret; never put it in a URL, browser bundle, database row or error message.
5. Require a stable provider event ID and external conversion ID. Validate both against strict length and character bounds.
6. Hash the exact raw body with SHA-256. Persist the digest and receipt metadata, not the raw callback body.
7. Claim the unique receipt `(provider_id, provider_event_id)` inside the same transaction as the conversion/commission write.
8. Resolve the global `click_ref` from the payload, then derive all tenant and attribution fields from the recorded click chain.
9. Commit receipt, conversion and commission changes atomically. A failed commission write must roll back the receipt and conversion too.
10. Return a deterministic acknowledgement only after commit. Exact duplicate + same digest returns duplicate-safe success; same provider event ID + different digest returns conflict and triggers an audit alert.

## Financial integrity

- Keep the external conversion identity unique on `(provider_id, external_conversion_id)`.
- Do not overwrite the click, campaign, workspace, direction, enrollment, conversion type, base amount or currency after first acceptance.
- Permit only explicitly documented status transitions. A status-only callback must update an existing commission status without requiring the amount again.
- Never silently replace a commission amount or currency. Provider corrections must be represented as a reversal/adjustment event with an audit trail, not an in-place financial rewrite.
- Keep commission accrual, payout, reversal and reconciliation as separate states. A commission is not paid merely because a provider says it is approved.
- Do not store bank/card data, tax residence or payout credentials in the provider receipt or workspace enrollment tables.

## Provider adapter boundary

Each provider adapter must declare:
- signature algorithm and canonical signing input;
- timestamp header and accepted clock skew;
- event ID source and idempotency semantics;
- external conversion ID source;
- status mapping and supported transitions;
- amount/currency semantics;
- whether commission amount may be omitted on status updates;
- documented correction/refund event semantics;
- provider sandbox/test mode and callback retry behavior.

Initial adapters remain disabled. Add one provider at a time only after official docs and a real sandbox callback are verified. The existing allowlist must not be enabled by this PR.

## Test matrix required before staging

| Scenario | Expected result |
|---|---|
| Missing signature / wrong signature | Reject; no rows written |
| Expired timestamp / replay outside window | Reject; no rows written |
| Unknown or disabled provider | Reject; no rows written |
| Valid first callback | Receipt + conversion + commission commit atomically |
| Same event ID and same digest | Duplicate-safe success; no second financial row |
| Same event ID and different digest | Conflict; no mutation |
| Same external conversion ID via a different event | Resolve existing conversion only if immutable identity matches |
| Unknown click_ref | Reject; no tenant is inferred |
| Test click_ref | Reject for financial attribution |
| Click/campaign/enrollment workspace mismatch | Reject |
| Direction mismatch | Reject |
| Callback includes forged workspace/campaign/offer fields | Ignore them; use server-derived chain |
| Status-only approved/refund callback | Update status only when transition is valid |
| Invalid reverse transition | Reject and preserve prior state |
| Commission insert/update failure | Entire transaction rolls back |
| Browser role invokes RPC or reads receipt ledger | Denied |
| Provider disabled after enrollment | New callbacks rejected; historical records remain readable |

## Rollout sequence

1. Merge/approve the catalogue and enrollment model only after its tests pass.
2. Build a disposable staging schema from the workspace identity, affiliate campaign, tracking and enrollment drafts.
3. Implement the enrollment-aware click handler and verify redirect safety, bot/rate limits and click-ref uniqueness.
4. Implement one provider adapter with documented HMAC and a sandbox callback.
5. Run the complete matrix above, including replay, rollback and cross-workspace cases.
6. Compare staging attribution totals against provider reports before enabling any real programme.
7. Obtain explicit owner approval for production migrations, secret creation, provider activation and handler deployment.

## Live compatibility warning

The currently active `affiliate-postback` Edge Function v2 is not this contract: it accepts GET, accepts a bearer token or query token, has no provider-specific HMAC, and persists conversion and commission in separate REST requests. The current click function is also legacy-schema-bound. Do not route real provider callbacks through either handler as a financial-grade integration. The new contract is not a reason to disable or replace the live handlers until staging parity is proven and an owner approves the cutover.

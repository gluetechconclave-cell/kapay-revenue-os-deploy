# Affiliate postback — provider verification contract

**Status: implementation draft and isolated verifier tests only. The live Supabase function is unchanged.**

## Provider inventory

The linked Supabase project contains seven affiliate_networks configuration rows. The read-only inventory returned names and statuses only; all seven rows are marked research. No credentials, contact fields, account IDs or payout settings were inspected.

| Provider | Official material reviewed | What is established | Runtime status |
|---|---|---|---|
| Rewardful | [Signed webhooks](https://developers.rewardful.com/webhooks/signed-webhooks) | HMAC-SHA256 over exact raw body; hex signature in X-Rewardful-Signature; endpoint signing secret | Verifier implemented and unit-tested; not connected to live handler |
| PartnerStack | [Webhooks](https://docs.partnerstack.com/docs/partnerstack-webhooks), [API authentication](https://docs.partnerstack.com/v1.0/docs/authentication) | Webhook deliveries use POST; API Basic Auth authenticates API calls. Reviewed webhook guide does not establish a signed-delivery header/algorithm | Disabled pending official inbound-authentication contract |
| FirstPromoter | [Webhook setup](https://help.firstpromoter.com/en/articles/16003941-how-to-set-up-webhooks-in-firstpromoter) | Setup supports custom headers; reviewed guide does not establish provider-generated signature algorithm | Disabled pending official signing specification |
| Awin | [Conversion API](https://help.awin.com/apidocs/conversion-api), [Direct S2S](https://help.awin.com/developers/docs/direct-s2s) | Reviewed material describes authenticated advertiser-to-Awin conversion submission; not evidence of an inbound Awin webhook signature | Disabled; direction/use case needs confirmation |
| CJ Affiliate | [Authentication overview](https://developers.cj.com/authentication/overview) | Personal access tokens authenticate API requests; reviewed page does not define signed inbound conversion callbacks | Disabled pending official callback specification |
| Impact | No definitive official callback-signature specification confirmed in this research pass | No safe algorithm or canonicalization can be asserted | Disabled |
| Rakuten Advertising | No definitive official callback-signature specification confirmed in this research pass | No safe algorithm or canonicalization can be asserted | Disabled |

“Not established in reviewed material” does not mean a provider has no signing feature. It means this implementation will not invent one.

## Implemented in this branch

- Shared module supabase/functions/_shared/affiliate-postback-verification.ts.
- Rewardful verifier reads exact raw request body and checks HMAC-SHA256 against X-Rewardful-Signature.
- Rejects missing secrets/signatures, malformed signatures, empty bodies and bodies above 256 KiB.
- Compares fixed-length hex signatures without early exit.
- Provider registry explicitly fails closed for the other six providers.
- Provider-scoped event key helper rejects unsafe or oversized identifiers.
- Isolated Deno tests cover valid signatures, body tampering, wrong secret, missing/malformed signature, size bounds and provider allowlist.

## Important limitations — not yet production-ready

1. Rewardful's documented signature format does not include a signed timestamp in the reviewed guide. HMAC alone does not stop replay. A production handler must persist a unique provider event/request identifier with a database uniqueness constraint and reject duplicates before any financial mutation.
2. The event-key helper is not durable idempotency. It only constructs a candidate key; transactionally enforced uniqueness in the database is still required.
3. Provider-specific payload mapping is not implemented. A valid signature is necessary but not sufficient to create a conversion.
4. The current live affiliate-postback handler still accepts GET and query-token authentication. This branch does not alter or replace it.
5. The live schema and tenant ownership contracts need reconciliation before any write path can be enabled.
6. Conversion and commission writes must be atomic through one database transaction/RPC; the current live handler performs separate REST writes and can partially succeed.
7. Status transitions, amount/currency validation, immutable click attribution, tenant derivation from captured click and redacted audit events remain required release gates.

## Required production architecture

1. Route each provider to a fixed server-side adapter. Never accept arbitrary caller-supplied provider names as trust.
2. Enforce POST and read raw bytes once, with a strict body-size limit.
3. Verify exact provider signature before parsing or trusting payload fields.
4. Apply provider-specific timestamp tolerance when documented; otherwise rely on a durable unique event ID and retain the dedupe record for the full retry/replay horizon.
5. Resolve provider click reference server-side. Derive workspace, direction, campaign and offer from the click row only.
6. Normalize the event into a narrow internal schema; reject unknown status transitions and conflicting identity changes.
7. Persist event receipt, conversion and commission atomically. Store provider-scoped idempotency key under a unique constraint.
8. Emit a redacted workspace audit event in the same transaction.
9. Test invalid signature, body tampering, duplicate/replayed event, conflicting duplicate, cross-workspace click, invalid amounts/currency, invalid transitions and transaction rollback.
10. Deploy to isolated staging first. Replace live function only after owner approval.

## Explicitly not done

- No Edge Function deployment or replacement.
- No secrets read, created or rotated.
- No database DDL/DML, migrations, backfill or financial writes.
- No provider accounts or webhook subscriptions created.
- No Cloudflare routes or public traffic changed.

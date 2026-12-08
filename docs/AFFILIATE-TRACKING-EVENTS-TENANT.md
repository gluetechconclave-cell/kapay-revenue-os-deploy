# Affiliate tracking links and event ingestion tenant contract

**Status:** review-only. No Production schema, credentials, edge function or deployment changes.

## Live read-only evidence

- `affiliate_tracking_links`: 0 rows.
- `affiliate_clicks`: 0 rows.
- `affiliate_conversions`: 0 rows.
- The 5 existing campaign→offer references all resolve; the read-only audit found 0 orphan offers and 0 direction mismatches.
- Tracking links already reference campaigns, but `campaign_id` is nullable and current RLS is direction-based.
- Clicks and conversions also reference campaigns; conversions optionally reference clicks.
- `click_ref` is unique. `(offer_id, external_conversion_id)` is unique, but NULL values do not provide reliable idempotency.
- Clicks/conversions currently have permissive direction CRUD policies. Those are insufficient for trusted event ingestion.
- Existing click schema stores normalized country/device/referrer host/landing path, not a raw IP field. Do not add raw IP or full user-agent storage.

## Ownership contract

1. A workspace-mode tracking link must reference a workspace-owned campaign.
2. The tracking-link trigger derives `workspace_id`, `direction_id`, and campaign-bound offer from that campaign. If an optional offer is supplied, its direction must match the campaign. Client-provided tenant/direction values are not authoritative.
3. Every new tracking link requires a campaign. Existing unmapped rows, if any, must be explicitly mapped before cutover; the current live audit found zero tracking-link rows.
4. A click must reference an active tracking link. Its workspace, direction, campaign, offer and UTM attribution fields are derived server-side from the link.
5. A conversion must reference an existing click and a nonblank server-generated idempotency key. Its workspace/direction/campaign/offer are derived from the click.
6. Composite foreign keys prevent cross-workspace link/click/conversion chains.
7. Clicks and conversions are append-only from the browser perspective. Authenticated browser INSERT/UPDATE/DELETE are explicitly denied by restrictive RLS policies.
8. Existing direction policies remain an additional gate; workspace membership is not a replacement for direction permissions.
9. Tracking-link CRUD remains role-gated by `private.can_write_workspace`; read is available to active workspace members.

## Ingestion boundary — not yet deployed

Use a server-side endpoint (Cloudflare Worker or Supabase Edge Function) with a server-only Supabase secret:
- Never ship the service-role/secret key to React or any public environment variable.
- Validate tracking_id against an active link; reject unknown/paused links.
- Generate opaque `click_ref` server-side; accept only bounded metadata fields.
- Normalize country code/device type/referrer host/landing path; discard raw IP, full query strings, email, phone and other PII.
- Apply rate limits, bot filtering, payload size limits and origin/referrer policy.
- Use idempotency keys for conversion callbacks, scoped by provider/network and external conversion ID; the database unique key is scoped to workspace.
- Verify partner callback signatures before creating conversions. Do not accept browser-supplied amount, currency, status, offer or campaign as trusted financial facts.
- Use service credentials only in the server runtime; rotate if exposed.
- Log redacted operational outcomes, never secrets or raw personal data.

The draft Supabase Edge Function now exists at `supabase/functions/affiliate-click/index.ts`. It requires a timestamped HMAC-SHA256 signature from the gateway (`x-kapay-timestamp`, `x-kapay-signature`) with a 60-second acceptance window, in addition to validating active tracking links. The shared implementation is `supabase/functions/_shared/affiliate-gateway-auth.ts`; tests cover valid signatures, altered IDs, wrong secrets, malformed signatures and stale timestamps. The database key remains server-side in `SUPABASE_SECRET_KEYS['default']`; the HMAC secret is a separate server-only secret named `AFFILIATE_GATEWAY_HMAC_SECRET`. Neither is present in the browser bundle.

A Cloudflare Worker draft now exists at `cloudflare/workers/affiliate-gateway/src/index.ts`, with `wrangler.toml` and an `AFFILIATE_RATE_LIMITER` binding (30 requests per 60 seconds per client address). It applies the rate limit before signing and forwarding the request to the Supabase function, strips the incoming Origin header, and does not persist the client IP. Cloudflare's rate-limit binding is approximate and location-scoped, not a strict global quota. The namespace ID in the Wrangler file must be confirmed unused in the target account before any deployment. The Worker and Edge Function are not deployed; no hosted secrets, bindings, routes, or settings have been changed. No rate limiting is effective until the Worker is deployed and the direct Supabase endpoint is protected by the HMAC check.

## Cutover gates

- [ ] Apply identity, campaign/content, and tracking/event drafts in disposable staging.
- [ ] Map any legacy links explicitly; the current live audit found zero tracking links, clicks and conversions.
- [ ] Validate link→campaign, click→link, conversion→click ownership and direction consistency.
- [ ] Make workspace-mode tracking links campaign-required in UI and API.
- [ ] Validate composite constraints, backfill explicit records, then set required workspace/event columns NOT NULL where appropriate.
- [x] Implement a review-only click endpoint and unit-test its click-link identity and metadata normalization.
- [x] Set the public-function gateway policy in repository config; no hosted function settings were changed.
- [ ] Confirm the deployed runtime's injected default secret key and live schema compatibility in an isolated environment before deployment.
- [x] Add a Cloudflare Worker draft with a rate-limit binding and fail-closed behavior when the binding is unavailable.
- [x] Require timestamped HMAC-SHA256 gateway authentication at the Supabase Edge Function.
- [ ] Confirm the rate-limit namespace ID is unused and configure both server-only secrets in isolated staging.
- [ ] Add operational monitoring and test rate-limit behavior under concurrent traffic.
- [ ] Implement partner-specific signed conversion callbacks, provider-specific replay protection and idempotent financial-event ingestion.
- [ ] Test retries, duplicate callbacks, paused links, cross-tenant IDs, malformed payloads and replay attempts.
- [ ] Obtain explicit approval before Production migration, secret setup or deployment.

## Files

- `docs/sql/AFFILIATE-TRACKING-EVENTS-TENANT-DRAFT.sql`
- `docs/sql/AFFILIATE-TRACKING-EVENTS-PREFLIGHT-READONLY.sql`
- `tests/affiliate-tracking-events-tenant-contract.sql`

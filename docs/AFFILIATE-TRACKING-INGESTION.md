# Affiliate click and conversion ingestion — implementation boundary

## Current state

- `affiliate_tracking_links` stores a destination URL, generated tracking URL, tracking ID, campaign/offer references, UTM fields, status and optional click-ID parameter.
- `affiliate_clicks` stores direction/campaign/offer IDs, unique `click_ref`, click timestamp, UTM/source fields, country/device/landing/referrer metadata and `is_test`.
- `affiliate_conversions` stores optional click/campaign/offer references, external conversion ID, type, amount/currency, status and source.
- `affiliate_commissions` is a financial ledger and must remain read-only in the initial ingestion rollout.
- Existing RLS policies grant click/conversion inserts only to authenticated users satisfying `private.can_edit_direction(direction_id)`. There is no anonymous insert policy. This is intentional and must not be weakened to make browser tracking work.
- `affiliate_clicks.click_ref` is unique. `affiliate_conversions(offer_id, external_conversion_id)` is unique where PostgreSQL uniqueness semantics apply.

## Safe architecture

1. Browser never receives a Supabase service-role key or any privileged credential.
2. External click traffic goes through a server-side Cloudflare Worker or Supabase Edge Function.
3. The server validates the tracking ID against an active tracking-link row and derives direction/campaign/offer references from that row; it never trusts client-supplied direction IDs or money fields.
4. Bot/abuse controls must be enabled before public launch: Turnstile or equivalent challenge, origin allowlist as a CORS control (not as sole authentication), rate limiting, request-size limits and structured error handling.
5. The server writes only click metadata to `affiliate_clicks`, sets `is_test=false`, generates a unique `click_ref`, and redirects to the stored destination URL. If configured, it appends the generated click reference using the link's validated `click_id_parameter`.
6. Conversion imports use provider-specific adapters, signature verification, idempotency keyed by provider event ID, strict amount/currency validation and direction/offer mapping. Unknown or duplicate events are rejected or quarantined; they never create commissions automatically.
7. Commission and payout lifecycle stays read-only until separate accounting, permissions, reconciliation and approval rules are defined.

## Required deployment configuration

The server-side runtime needs the existing Supabase project URL and a privileged key stored only as a Cloudflare Worker secret (or an equivalently protected server-side secret). It also needs a Turnstile secret and a configured rate-limit control. These secrets must never be committed to GitHub, exposed as Pages environment variables available to the browser, or placed in React code.

## Rollout gates

- Build and unit tests in the isolated migration branch.
- Verify the Worker with synthetic test links in a non-production environment.
- Verify no raw IP address, email, phone, or unnecessary personal data is stored.
- Verify deduplication, bot controls, redirects, error handling and RLS boundaries.
- Validate provider signatures and replay protection for each conversion adapter.
- Only after user approval, configure the protected server-side secrets and test on a dedicated non-production domain.
- No Production deployment, schema/RLS changes, payout creation or payment action is implied by this document.

## Current limitation

The present React app can create UTM destination URLs and report on rows already present in Supabase. It does not yet collect external clicks or ingest partner conversions. The public ingestion endpoint is deliberately not enabled until its server-side secrets and abuse controls are configured.

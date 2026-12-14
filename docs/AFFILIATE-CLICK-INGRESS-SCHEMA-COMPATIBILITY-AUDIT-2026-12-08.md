# Affiliate click-ingress schema and attribution compatibility audit — 2026-12-08

**Status: read-only Production inspection + source review. No live resource changed. Public ingress remains disabled.**

## Decision

Do not deploy or activate the current branch affiliate-click handler or Cloudflare ingress. The mismatch is broader than the missing tracking_link_id column. The branch handler's insert payload does not supply the required affiliate_clicks.direction_id, and no trigger exists on affiliate_clicks or affiliate_tracking_links to derive it. The live schema also has no workspace tenant key on these rows. Adding only one column would therefore not make the event contract correct or tenant-safe.

The preferred long-term design is a single server-side database operation that resolves the active tracking link and its parent campaign/offer, derives direction and workspace from trusted relationships, creates the click row, and returns only the validated redirect destination and click reference. The Edge Function should not make a client-controlled multi-step lookup/insert sequence the source of attribution integrity.

## Confirmed Production schema

Read-only information_schema.columns and pg_indexes inspection of project oliyosohbvroweyywzhf confirmed:

### public.affiliate_tracking_links
- Has id, direction_id NOT NULL, nullable campaign_id, nullable offer_id, tracking_id NOT NULL, destination_url NOT NULL, nullable tracking_url, status NOT NULL, nullable click_id_parameter.
- Has unique index affiliate_tracking_links_tracking_id_key on tracking_id.
- Has supporting indexes for (campaign_id,status), offer_id, direction_id.

### public.affiliate_clicks
- Has id, direction_id NOT NULL, nullable campaign_id, nullable offer_id, click_ref NOT NULL, timestamps and minimized metadata fields.
- Does not have tracking_link_id.
- Does not have workspace_id.
- Has unique index affiliate_clicks_click_ref_key on click_ref.

### Trigger inspection
A read-only query of non-internal triggers on public.affiliate_clicks and public.affiliate_tracking_links returned no rows. There is no existing trigger that fills the missing direction_id or tracking_link_id on click insert.

## Branch implementation incompatibility

Current branch source supabase/functions/affiliate-click/index.ts:
1. Looks up active link by unique tracking_id.
2. Creates a UUID click reference.
3. Builds a validated redirect URL using the stored destination and configured click-ID parameter.
4. Inserts only tracking_link_id, click_ref, country_code, device_type, referrer_host, landing_path into affiliate_clicks.
5. Does not supply required direction_id; does not derive campaign_id or offer_id from the link.

Consequences:
- With current Production schema, the insert references a nonexistent column (tracking_link_id).
- Even after adding that column, the insert still omits required direction_id and fails unless a reviewed database-side derivation is added.
- A naïve client/function-side insert of direction/campaign/offer copied from the lookup is not sufficient for the future tenant model; workspace and same-parent consistency must be checked in the database transaction.

The branch Worker and function do agree on GET /r?tid=..., private x-kapay-ingress-token, and manual redirect handling. That protocol agreement does not cure the database incompatibility.

## Recommended target design

Use a private, narrowly scoped database function, invoked only by the service role from the authenticated Edge Function:
- Input: opaque tracking_id, bounded click metadata, and an internal event timestamp if needed. Never accept destination URL, workspace, direction, campaign, offer or click row ID from the visitor.
- Resolve exactly one active tracking link by its unique tracking_id.
- Resolve and validate its campaign/offer parent relationships and workspace entitlement; reject inconsistent or inactive parents.
- Derive direction_id, campaign_id, offer_id, workspace_id and tracking_link_id from the trusted database rows.
- Generate click_ref server-side; enforce uniqueness.
- Insert the click row and return only click_ref plus the stored, validated destination/redirect URL needed by the Edge Function.
- Make the function atomic: either the click row is persisted with a valid attribution graph or no click is recorded.
- Keep raw IP and full Referer query/fragment out of persistent click metadata. Rate limiting remains at the Worker edge; the database function should not trust forwarded IP headers as identity.
- Preserve the current strict HTTPS destination validation and provider-specific click-ID rules.

This function must be designed against the reconciled workspace-aware schema, not bolted onto the incomplete current Production schema.

## Staging contract tests required
- Active tracking link produces one click with correct link/campaign/offer/direction/workspace lineage.
- Inactive or unknown tracking ID produces no click and no redirect.
- Link with campaign/offer parent mismatch is rejected.
- Workspace does not own/enable the direction is rejected.
- Missing or cross-workspace parent is rejected.
- Visitor-supplied workspace/direction/campaign/offer/destination values are ignored or rejected.
- Duplicate/retried invocation does not create unintended duplicate click events; define whether a request nonce is needed before implementing dedupe.
- Insert failure returns no redirect.
- Destination URL is HTTPS and provider-specific click ID is appended only to supported URL formats.
- Rate-limit binding failure fails closed.
- Ingress disabled or wrong internal token fails closed.
- No secret, raw IP, full Referer query, or untrusted redirect URL is logged.

## Release blockers and next actions
1. Recover the missing Production migration source files and establish an auditable canonical schema baseline. The current Supabase development branch is MIGRATIONS_FAILED; do not attempt schema rollout there.
2. Build a disposable PostgreSQL fixture representing the reconciled workspace-aware affiliate schema.
3. Implement and test the atomic click-creation database function in that disposable environment.
4. Update the Edge Function to call the single RPC and add negative tests for lineage mismatches.
5. Reconcile the Edge Function contract with the existing live function before requesting a controlled staging deployment.
6. Only after staging passes, provision/verify Cloudflare Rate Limiting bindings and configure the dedicated Worker deployment. No route or public traffic before explicit owner approval.

## Explicitly not done

No Production DDL, trigger, policy, data, function, secret, Cloudflare Worker, Rate Limiting namespace, DNS route, build configuration, or deployment was changed. This document records a release blocker and a target design only.
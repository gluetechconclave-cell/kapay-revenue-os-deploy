# Affiliate tracking links and event ingestion tenant contract

**Status:** review-only. No Production schema, credentials, edge function or deployment changes.

## Live read-only evidence

- `affiliate_tracking_links`: 0 rows.
- `affiliate_clicks`: 0 rows.
- `affiliate_conversions`: 0 rows.
- The 5 existing campaign→offer references all resolve; the read-only audit found 0 orphan offers and 0 direction mismatches.
- Tracking links already reference campaigns, but `campaign_id` is nullable and current RLS is direction-based.
- Clicks and conversions also reference campaigns; conversions optionally reference clicks.
- `click_ref` must remain globally unique across workspaces because provider callbacks carry no trusted workspace context. `(source, external_conversion_id)` is the provider-scoped global conversion key; nullable legacy identifiers alone are not reliable idempotency.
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
- Persist a provider-scoped receipt keyed by `(provider_id, provider_event_id)` plus a SHA-256 digest. Do not scope callback identity only by workspace: the provider callback has no trusted workspace context.
- Verify partner callback signatures before creating conversions. Do not accept browser-supplied amount, currency, status, offer or campaign as trusted financial facts.
- Use service credentials only in the server runtime; rotate if exposed.
- Log redacted operational outcomes, never secrets or raw personal data.

The Worker/Edge Function and secrets are intentionally not created in this stage: the tenant-mapping branch does not contain the existing lead-capture Edge Function, and no server runtime binding/secret configuration for event ingestion has been approved or verified. The existing lead-capture work is in a separate draft PR and has not been merged into this branch.

## Cutover gates

- [ ] Apply identity, campaign/content, and tracking/event drafts in disposable staging.
- [ ] Map any legacy links explicitly; the current live audit found zero tracking links, clicks and conversions.
- [ ] Validate link→campaign, click→link, conversion→click ownership and direction consistency.
- [ ] Make workspace-mode tracking links campaign-required in UI and API.
- [ ] Validate composite constraints, backfill explicit records, then set required workspace/event columns NOT NULL where appropriate.
- [ ] Implement server endpoint, rate limits, provider signature verification and observability.
- [ ] Test retries, duplicate callbacks, paused links, cross-tenant IDs, malformed payloads and replay attempts.
- [ ] Obtain explicit approval before Production migration, secret setup or deployment.

## Files

- `docs/sql/AFFILIATE-TRACKING-EVENTS-TENANT-DRAFT.sql`
- `docs/sql/AFFILIATE-TRACKING-EVENTS-PREFLIGHT-READONLY.sql`
- `tests/affiliate-tracking-events-tenant-contract.sql`

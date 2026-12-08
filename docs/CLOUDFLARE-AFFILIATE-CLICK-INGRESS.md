# Cloudflare affiliate click ingress

**Status: implementation and tests prepared in GitHub; not deployed or activated.**

## Existing Cloudflare resources — read-only inventory

- Account already has Worker script `kapay-revenue-os`: no bindings, workers.dev disabled, last deployed from dashboard template.
- Account already has Worker script `kapay-revenue-os-deploy`: no bindings, workers.dev enabled, static assets present; appears connected to the existing app deployment path and must not be repurposed for click traffic.
- Existing Pages project `kapay-revenue-os` is GitHub-connected; its production branch is `main`.
- Existing React preview Pages project now allows this feature branch and is isolated from Production deployments.
- No new Worker resource or Pages project was created.

The unused `kapay-revenue-os` Worker is a possible reuse candidate for ingress after owner approval and a code-level review. It was not modified.

A fresh Cloudflare API inspection on 2026-12-08 confirmed:
- `kapay-revenue-os` is a module Worker with no bindings and its workers.dev subdomain is disabled.
- `kapay-revenue-os-deploy` currently has static assets, no modules and no bindings; workers.dev and previews are enabled. It must not be repurposed as the click-ingress Worker.
- The repository has no `wrangler.toml/json/jsonc` under `cloudflare/affiliate-click-ingress/`; only the separate Admitad scheduler has a Wrangler config.
- No live Cloudflare Rate Limiting binding has been attached to either existing Worker. The IDs `81260701` and `81260702` shown below are proposed identifiers in the draft, not verified provisioned resources.

Consequently the click-ingress code is not yet deployable as a standalone Worker configuration. The correct next implementation step is to provision/verify two Rate Limiting namespaces and define a dedicated config/entrypoint only after the target Worker and its deployment ownership are explicitly selected. Do not guess namespace IDs or bind the ingress to the existing static-assets deployment.

## Live Supabase function discrepancy — release blocker

A read-only check of the connected Supabase project found an already active `affiliate-click` Edge Function (version 1, `verify_jwt=false`). Its deployed handler currently:
- extracts the tracking ID from the URL path rather than the `tid` query parameter;
- does not require the new private ingress token;
- accepts UTM values from the incoming request and trusts the `cf-ipcountry` request header;
- is directly callable without a user JWT.

A read-only catalog query also confirmed that the live `affiliate_clicks` table does not yet contain `tracking_link_id`; the review-only SQL draft adds it. Therefore the proposed branch handler would fail its event insert until that schema draft is safely applied and verified in staging. This is not the hardened handler in this branch. The proposed Cloudflare Worker intentionally calls the hardened query-string contract and will not work correctly with the currently deployed version. No deployed function was replaced or disabled during this stage because that would change live behavior. Before any Worker route is enabled, the owner must approve replacement of the existing `affiliate-click` function with the reviewed branch version, then run staging and negative security tests. Do not point public traffic at the current handler as if it were protected by the Worker.

## Request flow

1. Visitor requests `GET /r?tid=<opaque-tracking-id>` on the future ingress Worker URL.
2. Worker accepts only GET on `/r`, exactly one bounded `tid` parameter, and rejects duplicate or unexpected query parameters.
3. Worker requires `INGRESS_ENABLED=true` and a server-only `INGRESS_TOKEN`; default configuration is disabled.
4. Cloudflare Rate Limiting bindings apply:
   - per-client HMAC-SHA-256 pseudonymous key derived from the client IP and the ingress token: 120 requests / 60 seconds;
   - per-tracking-link: 1,200 requests / 60 seconds.
5. Worker forwards only the tracking ID, private ingress token, bounded User-Agent and a sanitized Referer to the fixed Supabase function URL. Referer is reduced to `origin + pathname`; query strings, fragments and URL credentials are discarded. Malformed or non-HTTP(S) referrers are omitted.
6. It never forwards Authorization, X-Forwarded-For, arbitrary query parameters, client workspace, direction, campaign, offer or destination URL.
7. Upstream fetch uses `redirect: manual`. Worker validates that a returned Location exists and uses HTTPS before relaying the 302.
8. Upstream errors are mapped to generic responses; internal error bodies are not passed to visitors.

## Rate-limit semantics

Cloudflare's Workers Rate Limiting binding is approximate and location-local, with background counter synchronization. It is an abuse throttle, not a strict global quota or a guarantee against distributed attacks. A strict global limit would require a Durable Object or another coordinated store; that is intentionally not introduced in this free-tier stage.

Cloudflare Workers Free currently documents 100,000 requests/day and 10 ms CPU per invocation. Actual account entitlement and current usage must be checked before enabling public traffic.

## Supabase gateway authentication

The Supabase function requires an application-level ingress token. Its gateway JWT check must be disabled for this service-to-service request, otherwise a Worker request without a user JWT would be rejected before the handler executes.

The repository now contains `supabase/config.toml` with `verify_jwt = false` for only `affiliate-click`. This is a deployment configuration draft, not a live project setting. The function itself remains disabled unless `AFFILIATE_CLICK_INGESTION_ENABLED=true` and the ingress token matches.

## Bindings to configure at approved deployment

- `INGRESS_ENABLED`: plain text `false` initially.
- `INGRESS_TOKEN`: secret; same high-entropy random value as Supabase `AFFILIATE_CLICK_INGRESS_TOKEN`.
- `CLIENT_RATE_LIMITER`: rate limit binding, namespace ID `81260701`, 120 requests per 60 seconds.
- `LINK_RATE_LIMITER`: rate limit binding, namespace ID `81260702`, 1,200 requests per 60 seconds.
- Fixed upstream function URL is in Worker source and is not a secret.

Namespace IDs are proposed configuration identifiers only; no rate-limit bindings have been created.

## Release checklist

- [ ] Review the function schema draft and verify the live `affiliate_tracking_links` and `affiliate_clicks` fields in staging.
- [ ] Confirm the Supabase project supports the deployed function configuration and that `verify_jwt=false` is applied only to `affiliate-click`.
- [ ] Generate one high-entropy ingress token and store it as a secret in both Supabase Edge Function secrets and the Cloudflare Worker secret binding. Never commit it.
- [ ] Reuse the existing inactive `kapay-revenue-os` Worker only after approval; do not change the Pages app Worker or production routes.
- [ ] Configure rate-limit bindings and deploy a disabled version.
- [ ] Test disabled mode, invalid IDs, rate limiting, unknown links, database insert failure, successful click persistence and redirect.
- [ ] Enable Supabase ingestion and Worker routing only after all staging checks pass and the owner explicitly approves.

## Explicitly not done

No Worker source was uploaded to Cloudflare, no Worker binding/secret/subdomain/route was created or changed, no Pages setting was changed, no Supabase function was replaced or disabled, no Supabase config was deployed, no DB migration was applied, and no public traffic was enabled.


The Worker privacy contract has regression tests for query/fragment stripping, URL-credential stripping, and omission of malformed or non-HTTP(S) referrers. This is an implementation-only hardening change; it does not alter deployed Worker resources or public routing.
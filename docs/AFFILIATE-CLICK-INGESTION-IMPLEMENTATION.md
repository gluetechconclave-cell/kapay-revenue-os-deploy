# Affiliate click ingestion — implementation checkpoint

**Status: code prepared, intentionally disabled; not deployed.**

## Reuse of existing infrastructure

- Uses the repository's existing Supabase Edge Functions runtime and the hosted Supabase secret-key convention already used by `supabase/functions/lead-capture/index.ts`.
- The lead-capture function remains separate and is not modified.
- The Supabase secret is server-only and sent in the `apikey` header, never exposed to React or public environment variables.
- New code lives in `supabase/functions/affiliate-click/`; shared pure logic lives in `supabase/functions/_shared/`.

## Request and data flow

1. A future trusted Cloudflare ingress Worker forwards `GET ?tid=<tracking_id>` and adds a private `x-kapay-ingress-token` header.
2. The Edge Function rejects requests unless `AFFILIATE_CLICK_INGESTION_ENABLED=true` and the ingress token matches.
3. The function resolves an active link by its opaque `tracking_id`; destination URL is read only from the database. No client-supplied redirect URL is accepted.
4. The server generates an opaque UUID `click_ref`.
5. Only normalized device type, referrer host and a privacy-screened path are stored. Raw IP, full user-agent, referrer query string and fragment are discarded. Country is left null until a trusted proxy provides verified country metadata.
6. The click event is inserted into `affiliate_clicks`; the database trigger in the review draft derives workspace, direction, campaign, offer and UTM fields from the tracking link.
7. If lookup or event insertion fails, the function returns an error and does not issue a success redirect.
8. On success, the response redirects to the stored destination and appends `click_ref` only when the link's configured `click_id_parameter` is valid.

## Abuse and privacy controls

- The Edge Function is not intended for direct public use. A Cloudflare Worker ingress layer is required to enforce rate limits and bot controls before forwarding.
- The private ingress token is required; browser clients must never receive it.
- No in-memory rate limiter is represented as production-grade protection.
- No IP or raw user-agent is persisted.
- Unknown and paused tracking IDs return the same not-found response.
- The endpoint is disabled by default; no function config, secret, Worker route or deployment has been created.

## Test coverage

- Tracking ID format and length.
- No client-controlled redirect destination.
- HTTPS-only redirect targets; rejects invalid protocols, private/local IPv4 hosts and embedded credentials.
- Click ID parameter validation and append behavior.
- Metadata minimization and query/fragment removal.
- Constant-time comparison for equal-length ingress tokens.
- Type-check and Deno tests run through the dedicated GitHub Actions workflow.

## Remaining release gates

- [ ] Validate the click table's additive columns against staging after applying the review-only tracking/event SQL draft.
- [ ] Add and test a Cloudflare Worker ingress proxy with a supported rate-limiting mechanism and private token injection.
- [ ] Confirm Worker→Supabase forwarding preserves only required headers and never logs the token.
- [ ] Configure the Supabase function's `verify_jwt` policy only after ingress architecture is approved.
- [ ] Add secrets through Supabase dashboard only after explicit owner approval.
- [ ] Run anonymous negative tests and end-to-end redirect + event insert tests in disposable staging.
- [ ] Obtain explicit approval before applying any database draft, creating secrets, routing public traffic or deploying.

## Explicitly not done

No Supabase migration, live DDL/DML, grant, RLS, secret, Auth setting, Cloudflare Worker, route, production deployment or paid service has been changed or created.

# Affiliate gateway — staging configuration checklist

**Status:** code and CI draft only. No Worker, Supabase Function, secrets, routes or DNS changes have been deployed.

## Request flow

1. Visitor opens `https://<gateway-host>/<tracking_id>`.
2. Cloudflare Worker validates the ID and applies the `AFFILIATE_RATE_LIMITER` binding.
3. Worker creates a timestamped HMAC-SHA256 signature over `timestamp\nGET\ntracking_id`.
4. Worker forwards only bounded country, user-agent and referrer metadata to the Supabase Edge Function.
5. Edge Function checks the signature and 60-second timestamp window before reading the active link and writing the click.
6. Edge Function returns a 302; Worker forwards only the validated redirect destination.

The Supabase function rejects unsigned direct requests. The HMAC secret is independent of the Supabase database secret and must be identical in the two server environments.

## Repository configuration

- Worker entrypoint: `cloudflare/workers/affiliate-gateway/src/index.ts`
- Wrangler config: `cloudflare/workers/affiliate-gateway/wrangler.toml`
- Rate limit: 30 requests / 60 seconds per transient client-address key.
- Supabase function: `supabase/functions/affiliate-click/index.ts`
- Shared HMAC helper and tests: `supabase/functions/_shared/affiliate-gateway-auth.ts`, `affiliate-gateway-auth.test.ts`

The rate-limit binding is approximate and location-scoped; it is a first abuse-control layer, not a global strict quota. The Worker does not persist client IP addresses. Cloudflare may process network metadata to provide the rate-limit feature.

## Required staging steps (manual, not executed)

1. Confirm the Wrangler `namespace_id` is unused in the target Cloudflare account. Change it before deployment if it is already assigned.
2. Generate one cryptographically random secret of at least 32 bytes in a trusted local secret manager. Do not paste it into chat, source files, GitHub issues, CI logs or command history.
3. Configure that same value as Cloudflare Worker secret `AFFILIATE_GATEWAY_HMAC_SECRET` and Supabase Edge Function secret `AFFILIATE_GATEWAY_HMAC_SECRET`. Keep `SUPABASE_SECRET_KEYS` separate and server-only.
4. Apply the approved schema drafts to an isolated Supabase project first. The current production schema has not been migrated to the new tenant event contract.
5. Deploy the Edge Function to isolated staging, then deploy the Worker to a temporary workers.dev endpoint.
6. Verify that unsigned direct Edge Function requests return 401, valid gateway requests redirect, stale/tampered signatures fail, paused links fail closed, and rate-limited requests return 429.
7. Test origin traffic from multiple Cloudflare locations; remember the limiter is approximate and location-scoped.
8. Only after all tests pass, request explicit approval for any Production migration, secret configuration, route, or deployment.

## Rollback

- Disable the Worker route or remove the staging Worker deployment.
- Keep the Edge Function HMAC requirement enabled while the public Worker route is disabled; this prevents direct unauthenticated ingestion.
- Rotate both copies of the HMAC secret together if exposure is suspected.
- Do not disable HMAC verification as a routine rollback step.

## Explicit non-goals for this stage

- No Production changes.
- No secret creation or transmission by the assistant.
- No paid Cloudflare features or services.
- No conversion webhook or financial ledger writes.
- No IP address or full user-agent persistence.

# KAPAY Admitad sync scheduler

A minimal Cloudflare Worker Cron Trigger that invokes the Supabase `admitad-sync` Edge Function every 15 minutes.

## Safety defaults

- `SYNC_ENABLED=false` in `wrangler.toml`; scheduled runs are no-ops by default.
- No public HTTP endpoint is exposed (`workers_dev=false`; fetch returns 404).
- Endpoint is restricted to HTTPS Supabase project URLs and the exact `/functions/v1/admitad-sync` path.
- The sync token is sent only in the `x-kapay-sync-token` header, never in a URL.
- No provider credentials are stored in this repository.

## Required server-side configuration before enabling

Set these as Worker secrets/vars only after the Supabase Edge Function is deployed and the staging test is approved:

- `SYNC_ENDPOINT`: `https://<project-ref>.supabase.co/functions/v1/admitad-sync`
- `SYNC_TOKEN`: same high-entropy random value as Supabase `ADMITAD_SYNC_TOKEN`
- `SYNC_ENABLED=true`: only after Admitad credentials, statistics scope, timezone and a known SubID4 test click are verified.

The Supabase function separately requires `ADMITAD_SYNC_ENABLED=true`, `ADMITAD_CLIENT_ID`, `ADMITAD_CLIENT_SECRET`, `ADMITAD_TIME_ZONE`, `SUPABASE_URL`, and the service-role key. Keep all of them in the server-side secret store.

## Schedule and free-tier fit

The proposed cadence is every 15 minutes. Cloudflare's published Workers Free limits list up to five Cron Triggers per account, 100,000 requests/day and 10 ms CPU per Cron invocation. This scheduler makes one outbound request per run and should fit comfortably for low-volume polling; verify current account limits before deploying.

## Deploy

From this directory, after explicit staging approval and configuration:

```sh
npx wrangler deploy
```

Do not deploy or set `SYNC_ENABLED=true` as part of an unreviewed database migration. The code is prepared but intentionally not deployed by this change.

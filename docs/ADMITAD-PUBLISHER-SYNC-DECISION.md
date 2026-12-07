# Provider integration decision: Admitad Publisher API sync

**Status:** architecture decision / implementation contract. Provider remains disabled. No credentials, account authorization, API calls, production rows, or external subscriptions have been created.

## Decision

Use **Admitad Publisher API polling** as the first candidate integration for Russian-speaking affiliate operations. Do not use Admitad's legacy inbound GET postback as the default ingestion path.

Reasons:
- Admitad documents OAuth 2.0 client authorization with `client_credentials` and an access token.
- The Publisher API exposes `GET /statistics/actions/` with action-level data including `action_id`, `status`, `status_updated`, `payment`, `cart`, `currency`, `action_type`, `order_id`, `subid4`, `paid`, and `processed`.
- The report supports `status_updated_start` / `status_updated_end` filters and offset/limit pagination, which supports incremental polling and replay-safe reconciliation.
- Admitad returns `subid4` in the actions report. Its help center documents two distinct URL formats: standard Admitad tracking links can carry `subid` through `subid4` as query parameters; direct advertiser links encode SubIDs inside a program-specific tracking parameter (often `admitad_uid`, but sometimes `dp` or `click_id`) using double-underscore separators. The format must be selected explicitly per program; KAPAY must not treat the two formats as interchangeable.
- A server-to-server pull avoids an unauthenticated inbound callback endpoint and avoids exposing provider secrets in query strings.

## Official documentation

- OAuth 2.0 and client credentials: https://developers.mitgo.com/hc/en-us/articles/34481290690834-Introduction and https://developers.mitgo.com/hc/en-us/articles/34481345606546-Client-authorization
- Publisher action reports and fields: https://developers.mitgo.com/hc/en-us/articles/34481279018130-Publisher-reports
- SubID / click_id / transaction_id rules: https://support.admitad.ru/article/ru/77.html
- Deeplink API with SubID fields: https://support.admitad.ru/article/ru/321

## Required account permissions and secrets

The publisher account must create/authorize an API application and grant the `statistics` scope. Credentials must be stored only as server-side secrets:
- `ADMITAD_CLIENT_ID`
- `ADMITAD_CLIENT_SECRET`
- `ADMITAD_TIME_ZONE` — explicit IANA timezone for the publisher account/report timestamps
- `ADMITAD_SYNC_ENABLED` — default false

Never store OAuth client secrets or bearer tokens in a database table, browser bundle, GitHub file, logs, or URL. Do not request broad `private_data` permissions; the sync needs statistics only.

## Attribution contract

1. Generate an opaque KAPAY `click_ref` at click time.
2. For a standard Admitad tracking URL, set the `subid4` query parameter with a URL parser (maximum 120 characters). For a direct advertiser URL, embed the value in the program's configured tracking parameter using the documented double-underscore SubID format. Do not guess the format. Do not use a user-supplied workspace ID or campaign ID as the SubID.
3. Admitad returns `subid4` in the action report. Resolve it only as a lookup key into the already-recorded click ledger.
4. Resolve workspace, direction, campaign and workspace enrollment from the KAPAY click chain. Never trust provider-returned tenant identifiers.
5. If `subid4` is missing, malformed, unknown, or belongs to a test click, quarantine/skip the action; never infer a workspace.
6. `action_id` is the external conversion identity. A status revision key is `admitad-${action_id}-${sha256(status_updated)[0:16]}`. The payload digest is computed from canonical normalized action fields. Same revision + same digest is a duplicate; same revision + changed digest is a conflict.
7. Poll with an overlapping time window and idempotent revision keys; persist a cursor only after the entire page/window has been processed successfully.

## Field mapping

| Admitad field | KAPAY mapping | Rule |
|---|---|---|
| `action_id` | `external_conversion_id` | Decimal/string ID; immutable |
| `action_id` + `status_updated` | `provider_event_id` | Revision-specific, sanitized, deterministic |
| `subid4` | `click_ref` | Must resolve to a non-test click |
| `action_type` | `conversion_type` | `lead` or `sale` |
| `status` | `conversion_status` | Explicit map below; unknown values quarantine |
| `cart` | `amount` | Order value; may be null for a lead, never fabricated |
| `payment` | `commission_amount` | Provider's publisher reward |
| `currency` | both currency fields | Validate ISO 4217 three-letter code |
| `action_date` | `occurred_at` | Parse only with configured `ADMITAD_TIME_ZONE`; reject DST gaps/ambiguous times |
| `status_updated` | revision identity | Preserve raw provider value in digest/event key; do not guess timezone |
| `paid` | payout reconciliation input | Not equivalent to conversion approval; do not mark commission paid in the ingestion RPC |
| `processed` | reconciliation diagnostic | Do not interpret as publisher payout |

### Status mapping

| Admitad status | KAPAY conversion status |
|---|---|
| `pending` | `pending` |
| `approved`, `confirmed`, `confirmed_but_delayed` | `approved` |
| `approved_but_stalled` | `pending` |
| `declined` | `rejected` |
| Unknown | Quarantine; no financial write |

A later decline after an already approved action must not be silently forced through an invalid state transition. It is a reconciliation exception until an explicit reversal rule is approved. Provider `paid=1` is a separate settlement fact and must not be inferred from `approved`.

## Time handling

The API examples document `action_date` and `status_updated` as wall-clock strings without an explicit UTC offset. Therefore the poller must require `ADMITAD_TIME_ZONE` (IANA name), convert local time deterministically, and reject nonexistent/ambiguous daylight-saving times. Do not assume UTC or Moscow time without the account's configured timezone.

## Polling and reliability

- Proposed cadence: every 15 minutes, with a 48-hour overlap to capture delayed status changes.
- Request only the minimum `statistics` scope.
- Use `status_updated_start` and `status_updated_end` filters plus bounded pagination.
- Honor HTTP 429 and Retry-After; use exponential backoff and a maximum page count per run.
- Do not advance the durable cursor until all pages are processed.
- Each action revision calls the postgres-owned `private.ingest_affiliate_conversion_v2` RPC; the RPC performs receipt dedupe, digest conflict detection and atomic conversion/commission writes.
- The `admitad` provider allowlist entry is inserted disabled by default. Enabling it requires successful staging OAuth, a known test action with a real SubID4, and reconciliation against the provider report.

## Non-goals / blockers

- No Admitad account registration or API application creation is performed here; it requires the user's own account identity and acceptance of provider terms.
- No OAuth credentials or tokens are available in this repository.
- No real program, tracking link, click, conversion or commission is created.
- No production migration, provider activation, scheduled job deployment or payout action is performed.
- Some advertiser programs may not support deeplinks or dynamic SubID in the same way. Verify each program's tracking instructions before activation.

## Why not Rewardful as the first network adapter?

Rewardful documents signed HMAC-SHA256 webhooks, but it is a merchant-side SaaS referral platform. Its webhook event payload identifies Rewardful sales/referrals, not KAPAY's internal click_ref by default. It is useful later for KAPAY's own SaaS referral channel, after an explicit referral-ID mapping is designed. Admitad's Publisher API exposes a direct SubID4-to-action-report mapping that fits the current publisher attribution model more naturally.

## Scheduler runtime

The repository now includes a Cloudflare Workers Cron scheduler at `cloudflare/admitad-sync-scheduler/`. It has no public route, returns 404 for HTTP fetches, sends the sync token only in a header, and defaults to `SYNC_ENABLED=false`. It is prepared for a 15-minute Cron Trigger but is not deployed.

Cloudflare's published Workers Free limits list up to five Cron Triggers per account, 100,000 requests/day, 10 ms CPU per Cron invocation and a 15-minute wall-time limit. This scheduler makes one outbound request per run and is a suitable low-volume free-tier candidate; before deployment, verify the account's existing Cron Trigger usage and current plan limits:
- https://developers.cloudflare.com/workers/platform/limits/
- https://developers.cloudflare.com/workers/runtime-apis/handlers/scheduled/

The sync Edge Function is separately disabled unless `ADMITAD_SYNC_ENABLED=true`; the Worker also remains inert unless `SYNC_ENABLED=true`. Both gates must be deliberately configured after staging validation.

### SubID link-format safety

The official guide distinguishes two formats:
- Standard `ad.admitad.com/g/...` affiliate links support `subid`, `subid1`–`subid4` query parameters; SubID4 may be up to 120 characters, while the other SubIDs have a 50-character limit. See https://support.admitad.ru/article/ru/77.html.
- Direct advertiser links may encode SubIDs inside the provider tracking value (for example `admitad_uid`, `dp` or `click_id`) with double underscores, not as standalone query parameters. See https://support.admitad.ru/category/64?product=6hMRsL5sPqByqshc.

Therefore the current runtime only consumes `subid4` returned by the API. It does not rewrite partner URLs. A future link-template adapter must require an explicit `standard_tracking` or `direct_advertiser` format selected and verified per program, preserve existing query parameters, reject duplicate SubID4 values, and pass a real staging click test before enabling attribution.

### Current click-ingress behavior

The shared click redirect helper now accepts `click_id_parameter=subid4` only when the stored destination is a standard HTTPS `ad.admitad.com/g/...` or `/goto/...` tracking URL. It appends the opaque click reference as `subid4`, preserves other SubIDs, and rejects direct advertiser URLs in this mode. The active Supabase click function remains disabled by its environment gate; this code change is not a live deployment.

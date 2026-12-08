# G18 — Durable workspace membership API rate limiting

**Status:** implementation and disposable PostgreSQL contract draft in PR #11; not installed in Supabase and not deployed.
**Branch:** `feature/tenant-data-mapping`.

## Design

The membership Edge Function now calls `public.consume_workspace_api_rate_limit(action, workspace_id)` after JWT verification and strict request parsing, before dispatching the requested operation.

The database contract uses a private PostgreSQL table and atomic `INSERT ... ON CONFLICT DO UPDATE` fixed-window counters. A single workspace bucket row serializes concurrent requests from different members; a separate per-user bucket prevents bypass by switching workspace IDs.

Workspace quotas are consumed only after `private.can_manage_workspace(workspace_id)` confirms an active owner/admin membership. An unauthorised caller cannot poison another workspace's quota by submitting its UUID. Invitation acceptance has no workspace ID until the token is redeemed, so it uses the authenticated user bucket only.

## Current quotas

| Action | Window | Per-user | Per-workspace |
|---|---:|---:|---:|
| invite | 1 hour | 5 | 5 |
| accept | 1 minute | 10 | — |
| list | 1 minute | 60 | 60 |
| list_invitations | 1 minute | 60 | 60 |
| revoke | 1 minute | 20 | 20 |
| member_update | 1 minute | 20 | 20 |

These are conservative initial defaults, not measured production capacity. Tune only from staging evidence.

## Security properties

- Authenticated identity comes only from `auth.uid()`; no client-supplied user ID.
- Workspace authorization is checked inside the limiter before the workspace bucket is incremented.
- Atomic upsert serializes concurrent counter changes for the same bucket.
- Private table has RLS enabled and no browser-role table grants.
- RPC is executable by `authenticated` only; `anon` and `public` execution is revoked.
- Unknown actions, missing identity, invalid scope shape and unauthorised workspace calls fail closed.
- If the rate-limit RPC is missing or unavailable, the Edge Function returns 503 and does not execute the membership action.
- Over-quota/unauthorised workspace requests return a generic 429; response includes a conservative `Retry-After`.
- No IP address, raw invitation token, email or bearer token is persisted by the limiter.
- Stale buckets older than seven days are cleaned during RPC execution; no paid scheduler is required.

## Tests

`tests/workspace-api-rate-limit-g18-contract.sql` is included by the existing G15 disposable PostgreSQL harness. It verifies:

- grants and private table isolation;
- five invite requests allowed and the sixth blocked;
- workspace quota shared between two active administrators;
- action buckets are independent;
- non-members cannot consume another workspace's bucket;
- missing identity and unknown action fail closed;
- expired windows reset.

The PostgreSQL harness runs only in GitHub Actions against disposable PostgreSQL 17.

## Known limitations / further hardening

- This is an authenticated user/workspace limiter, not an IP-level edge firewall. It does not replace Cloudflare rate limiting for public routes, signup abuse controls, or bot protection.
- Invitation acceptance is limited per authenticated account because the workspace cannot be trusted/resolved until token validation. A verified Cloudflare binding can add a separate IP/device layer later.
- Fixed windows can permit a short burst at a boundary. Consider token bucket/sliding window only if staging telemetry justifies the extra complexity.
- The function is intentionally fail-closed; an unavailable limiter blocks membership operations.
- Cleanup is opportunistic; if the API becomes high-volume, replace global stale-row cleanup with a reviewed scheduled maintenance path.

## Release gates

1. Apply G15/G16/G17/G18 SQL only in an approved isolated staging database after reviewing dependency order.
2. Deploy the Edge Function only to staging with verified `APP_BASE_URL` and existing Supabase Auth configuration.
3. Run multi-session concurrency and two-user tests against staging.
4. Validate 429/503 behavior, role changes, invitation revocation, and immediate RLS enforcement.
5. Keep `VITE_ENABLE_WORKSPACE_MEMBERSHIP_UI` disabled until staging acceptance.
6. No Production migration, Edge Function deployment, secrets, Cloudflare bindings, DNS, or paid services are included in this stage.

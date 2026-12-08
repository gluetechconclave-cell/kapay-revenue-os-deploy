# G16 — Authenticated workspace membership API

**Status:** implementation draft in GitHub; not deployed.  
**Branch:** `feature/tenant-data-mapping` · PR #11 remains Draft.

## Components

- `supabase/functions/workspace-membership/index.ts` — POST-only Edge Function.
- `supabase/functions/_shared/workspace-membership-api.ts` — strict action parser, 256-bit URL-safe token generator, SHA-256 helper and HTTPS invitation URL builder.
- `supabase/functions/_shared/workspace-membership-api.test.ts` — Deno unit tests.
- `docs/sql/WORKSPACE-MEMBERSHIP-READ-API-G16-DRAFT.sql` — owner/admin-only member directory RPC draft.
- `tests/workspace-membership-lifecycle-g15-contract.sql` — owner/admin versus operator directory access tests.
- `supabase/config.toml` — `verify_jwt = true` for the new function.
- `.github/workflows/affiliate-click-function-check.yml` — Deno type-check and helper tests.

## Request contract

All actions use authenticated POST with JSON, max body size 8 KiB:

- `invite`: workspace UUID, email and non-owner role.
- `accept`: one-time invitation token.
- `revoke`: workspace UUID, invitation UUID and reason code.
- `member_update`: workspace UUID, target user UUID, non-owner role, active/suspended state and reason code.
- `list`: workspace UUID; returns member IDs, email, role and status only to active owners/admins.

The endpoint verifies the caller token against Supabase Auth, then forwards the same caller JWT and anon key to PostgREST RPC. It does not use a service-role key or elevate caller privileges. SQL SECURITY DEFINER functions remain the authorization boundary.

## Invitation behavior

- The Edge Function creates a 256-bit random token using Web Crypto.
- Only its SHA-256 digest is sent to `create_workspace_invitation`.
- The raw token is returned once as an HTTPS URL to the authorized inviter. It is never logged or stored by this function.
- `delivery: manual` is explicit: no email is sent. The owner/admin must share the link through an approved channel.
- The URL targets `/workspace-invite`; the React acceptance route is a later stage and is not yet wired.
- Expiry is set server-side to seven days, within the SQL maximum of fourteen days.

## Security controls present

- Supabase JWT verification is enabled in config and repeated via Auth `/user` verification.
- Strict POST/JSON contract; body limit; UUID, role, email, reason and token length validation.
- CORS origin must match configured HTTPS `APP_BASE_URL`.
- No `service_role`, no client-selected RPC names, no client-supplied token digest, no SQL details returned to clients.
- Member directory is a narrow SQL RPC protected by `private.can_manage_workspace`; ordinary members cannot enumerate workspace members.
- Generic upstream failure response; no request payload or bearer token logging.
- `Cache-Control: no-store`, `Referrer-Policy: no-referrer`, `X-Content-Type-Options: nosniff`.

## Explicit release blockers

1. G18 adds a durable per-user/workspace PostgreSQL rate limiter draft and Edge Function enforcement. It is not installed in Supabase or deployed; staging verification and a separate edge/IP abuse layer remain release gates.
2. The React `/workspace-invite` route and safe token handling were added in G17; they remain feature-flagged pending staging validation.
3. No email delivery provider is configured or selected. Manual link delivery is the only current behavior; do not claim email automation.
4. The G15 SQL contract remains under `docs/sql/` and has not been installed in Supabase. Calls will fail until the database contract is separately reviewed and staged.
5. Verify deployed Supabase Edge Function CORS and configured `APP_BASE_URL` in isolated staging.
6. Add abuse telemetry without storing raw tokens, invitation URLs or unnecessary email data.
7. Verify membership cache invalidation and immediate RLS revocation after role/status changes.

## Deployment boundary

No Edge Function deployment, Supabase SQL change, secret, SMTP configuration, Cloudflare binding, DNS change or Production operation was performed. The function source is staged for review and CI only.

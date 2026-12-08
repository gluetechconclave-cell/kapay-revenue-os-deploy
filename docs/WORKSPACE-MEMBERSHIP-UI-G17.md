# G17 — Workspace member management UI and invitation acceptance

**Status:** implementation in PR #11; UI remains feature-flagged and is not live.
**Branch:** `feature/tenant-data-mapping`.

## Delivered

- Owner/admin member settings route at `/settings/members`.
- Member directory uses the authenticated `workspace-membership` Edge Function; no direct browser table access.
- Invite creation supports non-owner roles. Admin role invitations are shown only to workspace owners; server-side G15 rules remain authoritative.
- Invitation URL is shown once and copied only on explicit user action. Email delivery is not configured; delivery remains manual.
- Member role/status changes call the server API, invalidate member/workspace membership queries and prevent self-service changes or owner mutation in the UI.
- Invite acceptance route at `/workspace-invite`.
- Invitation token is captured in memory and removed from the address bar before the authentication gate, then cleared after success/failure. No local storage, session storage, logging or analytics persistence is used.
- Pending invitation list and revoke action are supported by a narrow G17 owner/admin RPC draft.
- Unknown roles, non-managers and disabled feature flags fail closed.

## New files

- `react-app/src/features/workspaces/WorkspaceMembersPanel.tsx`
- `react-app/src/features/workspaces/WorkspaceInvitePage.tsx`
- `react-app/src/features/workspaces/WorkspaceInviteTokenProvider.tsx`
- `react-app/src/features/workspaces/workspaceMembershipApi.ts`
- Related Vitest tests for API validation, UI access gates and URL token scrubbing.
- `docs/sql/WORKSPACE-INVITATION-LIST-G17-DRAFT.sql`

## API extension

The Edge Function accepts `list_invitations` and calls only `list_workspace_invitations`. The SQL draft returns invitation ID, email, role and lifecycle timestamps; it never returns token hashes or raw bearer tokens. Only active owners/admins can list; expired/revoked/accepted invitations are excluded. Revoke continues through the existing server RPC.

## Release blockers

1. G15/G16 SQL drafts and G17 invitation-list RPC have not been installed in Supabase.
2. Edge Function is not deployed; no `APP_BASE_URL`, secrets or CORS settings were changed.
3. `VITE_ENABLE_WORKSPACE_MEMBERSHIP_UI` must remain unset/false until isolated staging validates the database contracts and Edge Function.
4. No email provider or delivery automation is configured.
5. Durable per-user/workspace rate limiting and abuse telemetry remain required before public use.
6. Need staging tests for two-user invitation acceptance, email mismatch, expiry, replay, revocation, concurrent role changes and immediate RLS revocation.
7. The invitation list RPC draft needs a disposable PostgreSQL contract test before staging apply.
8. No Production SQL, auth settings, secret, Cloudflare Worker binding, DNS or deployment changes were made.

## Validation boundary

GitHub Actions runs React typecheck, ESLint, Vitest, production build, browser tests, Deno contracts and PostgreSQL tenant contracts. CI success validates code and disposable contracts only; it does not establish that the Supabase live database or deployed Edge Function supports this workflow.

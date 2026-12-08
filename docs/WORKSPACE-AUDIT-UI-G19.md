# G19 — Read-only workspace audit interface

**Status:** React interface and permission tests implemented in PR #11. Feature remains disabled; no audit migration or event producers are deployed.
**Branch:** `feature/tenant-data-mapping`.

## Delivered

- New `/audit` route and navigation entry, shown only when `VITE_ENABLE_WORKSPACE_AUDIT_UI=true` and the active role has at least one audit permission.
- Read-only event feed for operations, finance and security domains.
- UI requests only domains permitted by the current role:
  - owner/admin: operations, finance, security;
  - manager/analyst: operations;
  - finance_viewer: finance;
  - operator and suspended/invited memberships: no audit feed.
- Workspace ID is part of the query scope and cache key. RLS remains the actual authorization boundary; the client role filter is only a usability layer.
- 100-event pages, newest-first deterministic ordering by `created_at` and `id`, refresh and domain filter.
- UI shows a redacted summary: event label, domain, entity table/reference suffix, status delta, and amount delta only for finance events.
- It does not display actor/subject IDs, email, phone, free-form notes, raw metadata, request IDs, tokens or payment details.
- No export, mutation or deletion controls.

## Files

- `react-app/src/features/workspaces/workspaceAuditApi.ts`
- `react-app/src/features/workspaces/WorkspaceAuditPanel.tsx`
- `react-app/src/features/workspaces/workspaceAuditApi.test.ts`
- `react-app/src/features/workspaces/WorkspaceAuditPanel.test.tsx`
- `docs/sql/WORKSPACE-AUDIT-EVENTS-DRAFT.sql` — existing read model and RLS draft, not applied.
- `docs/WORKSPACE-AUDIT-EVENT-CATALOG.md` — event producer policy and readiness matrix.

## Important data readiness boundary

The current schema draft defines the read model and role policy, but source-table ownership migrations and trusted event producers are not complete. In particular, workspace identity is not live in Supabase, source tables have not all been assigned to workspaces, and membership lifecycle audit events are still recorded in the private membership audit ledger draft rather than the workspace feed.

Therefore the UI is intentionally feature-flagged and must remain disabled. Turning the flag on before the table, RLS and event producers are installed would result in failed queries or an empty feed; it must not be represented as an operational audit trail yet.

## Security and tests

- The browser uses SELECT only against the read model; no client-side insert/update/delete.
- RLS policy `private.can_read_workspace_audit(workspace_id,event_domain)` must be installed and verified in staging before enabling the route.
- The UI never trusts a client-supplied role to authorize server reads.
- Component tests confirm the disabled rollout and no-permission states do not query the table.
- API unit tests confirm the role-to-domain matrix.
- Existing PostgreSQL `tests/workspace-audit-access-contract.sql` validates role isolation, cross-workspace separation, suspended membership, and absence of browser write grants in disposable PostgreSQL.

## Release gates

1. Install workspace identity and workspace audit read-model SQL in isolated staging only.
2. Add trusted event producers one source group at a time after each source table has tenant ownership and composite relationship constraints.
3. Ensure every producer derives workspace ID from the persisted source record and writes within the same transaction.
4. Verify no-op updates, rollback, sensitive-field exclusion and cross-workspace event spoofing.
5. Test immediate RLS revocation and each role against the deployed Supabase staging database.
6. Only then enable `VITE_ENABLE_WORKSPACE_AUDIT_UI` in the isolated Preview environment.
7. Production enablement remains separately approval-gated.

No Supabase SQL, Edge Function, Cloudflare setting, secret, DNS, Production deployment or paid service was changed in G19.

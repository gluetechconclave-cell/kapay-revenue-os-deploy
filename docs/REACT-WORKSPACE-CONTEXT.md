# React workspace context and application compatibility

**Status:** opt-in preview integration on `feature/tenant-data-mapping`. Not enabled in Production. The current Production Supabase schema has no workspace identity tables or business-table `workspace_id` columns.

## Runtime boundary

- `WorkspaceProvider` discovers the signed-in user's active memberships through `get_my_workspace_memberships()`; the RPC takes no caller-supplied user ID.
- The selected workspace is a client-side scope hint only. It is not an authorization claim. Supabase RLS and SQL privileges remain authoritative.
- Workspace query keys include both user ID and workspace ID. Switching workspaces cancels outstanding queries and removes cached non-membership queries.
- Missing membership, membership lookup failure, or missing active workspace fails closed.
- Keep `VITE_ENABLE_WORKSPACES`, `VITE_ENABLE_TENANT_DATA`, and `VITE_ENABLE_SIGNUP` false against Production until the database cutover and staging validation are complete.

## Application data-access inventory

| Module / resource | Read scope in workspace mode | Browser writes | Readiness |
|---|---|---|---|
| Accounts, contacts | `workspace_id` + user/workspace query key | Create/update scoped by workspace | Code prepared; requires matching CRM columns, composite FKs and tested RLS |
| Leads, opportunities | `direction_id` + `workspace_id` | Create/update scoped by workspace | Code prepared; requires matching schema/RLS |
| Tasks, activities, delivery projects | `direction_id` + `workspace_id` | Create/update scoped by workspace | Code prepared; requires matching schema/RLS |
| Directions | Shared active catalogue; user-keyed query | None in current hook | Intentionally global catalogue, not a tenant boundary |
| Affiliate campaigns, content, tracking links | Workspace allowlist and workspace-aware query keys | Browser writes only for these three tables | Draft tenant contract exists; staging validation still required |
| Affiliate clicks and conversions | Workspace allowlist | Browser writes denied; server ingestion only | Event schema and server endpoints remain review-only/not deployed |
| Advertisers, offers, programs, networks, applications | Restricted legacy data; not workspace-readable | Blocked in workspace mode | Explicit ownership and rights review required |
| Commissions, payouts, expenses and finance analytics | Not workspace-readable | No browser financial writes | Finance ownership, immutable terms and tenant-safe ledger contract remain incomplete |
| Personal payout/tax/payment profiles | User-owned, not workspace-owned | Separate owner-only workflow | Must remain isolated from workspace member roles |

## G13 compatibility findings

1. CRM/sales/operations hooks already attach workspace scope to reads, include it in query keys, add it to inserts, and add it to update predicates. Query invalidation uses resource/user prefixes and therefore invalidates the active workspace's matching cache entries.
2. `useDirections` deliberately reads the shared direction catalogue without a workspace predicate.
3. Affiliate campaign/content/tracking/event access uses `assertAffiliateWorkspaceScope`; the helper rejects tables outside the allowlist and rejects browser writes to click/conversion events.
4. The advertiser/offer registry previously issued direct `workspace_id` queries despite lacking an approved ownership contract. G13 now hides that registry in workspace mode instead of relying on a missing column or permissive legacy policy.
5. The combined affiliate performance report includes commissions, payouts and expenses. Those tables do not yet have approved workspace ownership. G13 now blocks the report before any reads when workspace mode is enabled.
6. The generic commission/payout list query now passes through the same fail-closed allowlist, so those finance tables are not queried in workspace mode.
7. The React test suite verifies query scoping for CRM/sales/operations hooks and allowlist denial for unowned affiliate/finance tables. These are application contract tests, not proof of live Supabase RLS.

## Important limits

- A workspace predicate in the browser is defense-in-depth and cache hygiene; a malicious client can omit or alter it. RLS, grants, composite foreign keys and server-side ownership derivation must independently enforce isolation.
- The `VITE_ENABLE_TENANT_DATA` flag is a coarse rollout gate, not a per-table schema capability negotiation. Do not enable it until every module rendered by the application is safe. G13 keeps unowned affiliate registries and finance panels fail-closed even after the flag is enabled.
- Workspace role visibility is not yet a complete UI authorization matrix. Hiding buttons by role must follow server-enforced operation-specific policies, not replace them.
- The demo workspace snapshot and user-owned financial profile remain separate ownership models and must not be silently folded into workspace rows.
- No Production schema, Auth setting, secret, deployment, or user data was changed by G13.

## Release gates before enabling tenant data

1. Apply identity and tenant migrations only in a disposable/approved staging database; verify signup provisioning and membership revocation.
2. Complete explicit row-level legacy ownership mapping and rights approval. No ownership may be inferred from email, direction, or current global-admin status.
3. Validate composite tenant foreign keys and RLS for every table used by the enabled UI, including linked entities and nested selects.
4. Add two-user/two-workspace integration tests for reads, inserts, updates, relation traversal, role changes, membership revocation and query-cache switching.
5. Complete affiliate finance ownership, terms versioning and atomic finalization before exposing financial summaries.
6. Run React quality, PostgreSQL contract and browser smoke suites against the release commit.
7. Only then consider enabling flags in a non-production environment. Production rollout requires separate explicit approval.

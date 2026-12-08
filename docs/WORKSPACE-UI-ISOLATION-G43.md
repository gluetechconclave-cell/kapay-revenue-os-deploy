# G43 — React workspace switch and cache-isolation tests

**Status:** frontend unit-test contract only. No hosted database or Production changes.

## Implemented

- Expanded `WorkspaceProvider.test.tsx` with a real React Query cache and a context probe.
- Switching from the user's personal workspace (owner) to a second organization workspace (analyst) removes all non-membership cached queries before activating the new workspace.
- The authenticated membership cache is preserved across workspace switches.
- Attempting to select a workspace for which the user has no membership cannot activate that workspace; the provider resolves only from the membership list.
- Expanded `workspaceDataContract.test.ts` to verify that all 17 product categories receive distinct cache keys for the same user across two workspaces.
- Existing role tests continue to verify closed roles, manager/operator boundaries, analyst read-only behavior, finance_viewer summary-only access and absence of ordinary-role financial approval/payout/delete permissions.

## Verified behavior

The UI treats the active workspace as a client-side data scope, not as proof of authorization. Memberships are fetched for the authenticated user. Query caches are cleared on switch to prevent previously rendered tenant data from remaining visible. Every resource cache partition includes user and workspace identity.

## Limits

- These are mocked frontend tests; they do not prove actual Supabase Auth, PostgREST or hosted RLS behavior.
- The synthetic 51-entity graph remains a fixture and is not seeded into Supabase.
- Existing module-specific query hooks are not all exercised against the same end-to-end fixture. Dedicated integration tests for every module and assignment-level operator scope remain future work.
- No schema, migration, Edge Function, Cloudflare configuration, secrets, Production data or financial records were changed.

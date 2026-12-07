# React workspace context integration

**Status:** implemented behind opt-in environment flags; not enabled in Production.

## What is included

- `WorkspaceProvider` queries `public.get_my_workspace_memberships()` for the signed-in user.
- The SQL function returns only active memberships belonging to `auth.uid()`; it does not accept a caller-supplied user ID.
- The underlying membership table remains in the non-exposed `private` schema. Browser roles cannot select it directly.
- The application shell displays a workspace selector when the workspace feature flag is enabled.
- Switching workspaces cancels active React Query requests and removes cached non-membership queries before changing the active workspace.
- Membership lookup errors and missing active memberships fail closed.
- Business modules remain blocked while workspace identity exists but business-table tenant scoping is not yet verified.

## Feature flags

| Variable | Default | Meaning |
|---|---|---|
| `VITE_ENABLE_WORKSPACES` | `false` | Enable the membership discovery API and workspace selector |
| `VITE_ENABLE_TENANT_DATA` | `false` | Allow business modules only after every relevant business table and RLS policy has completed tenant cutover |
| `VITE_ENABLE_SIGNUP` | `false` | Keep public registration disabled until signup provisioning and tenant access are verified |

Do not enable `VITE_ENABLE_TENANT_DATA` merely because the workspace identity tables exist. Before setting it to true, the CRM, sales, operations, affiliate and analytics queries/mutations must be workspace-aware, their table-level RLS policies must be tested, and the legacy backfill must be validated.

## Current limitation

The current business hooks still query the legacy tables and do not yet submit or filter by `workspace_id`. The current Supabase Production schema does not contain the workspace identity tables or business-table `workspace_id` columns. Therefore:

- Keep all three flags false in Production.
- Do not set `VITE_ENABLE_TENANT_DATA=true` in any environment connected to the current Production schema.
- The React workspace selector is a preview foundation, not evidence of active data isolation.
- Do not use the preview against Production data until a separate non-production Supabase rehearsal is available.

## Verification

The React provider tests cover:
1. Legacy mode when workspace support is disabled.
2. Membership discovery and blocked business modules before data isolation.
3. Business-module rendering only when both workspace and tenant-data flags are enabled.
4. Fail-closed behavior when the membership API fails.

The SQL contract verifies that authenticated users can discover only their own active memberships and that anonymous users cannot call the membership API.

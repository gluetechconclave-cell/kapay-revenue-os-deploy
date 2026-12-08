# G62 — React application standardization and identity cache isolation

Status: implemented on `feature/tenant-data-mapping`  
Scope: safe frontend-only change; no production deployment or database mutation.

## Purpose

Continue the G61 product-domain and user-behavior baseline with a concrete React application safety improvement. The goal is to prevent cached data from one authenticated identity being retained after sign-in, sign-out, or account switching.

## Repository observations

- The React application is under `react-app/`; its entry point wraps the application in one TanStack Query `QueryClientProvider` and then `AuthProvider`.
- `AuthProvider` owns the Supabase auth-state subscription and exposes the current session/user.
- Query keys in existing modules are not yet guaranteed to carry the complete user/workspace/direction scope. Therefore per-query key partitioning alone cannot protect legacy or future unscoped queries.
- `WorkspaceProvider` already clears non-membership queries when the active workspace changes and preserves the membership query. Existing `WorkspaceProvider.test.tsx` covers this behavior.
- Workspace rollout remains gated: tenant business modules are blocked while the workspace data/RLS migration readiness flag is false.
- Workspace permission checks in React are UI capability hints only; Supabase RLS and trusted server-side operations remain authoritative.

## Change delivered

### Auth identity cache reset

Updated `react-app/src/features/auth/AuthProvider.tsx`:

- Uses the app's existing TanStack Query client.
- Clears the query and mutation cache when `session?.user.id` changes.
- Does not clear the cache on ordinary token refreshes for the same user because the dependency is the stable user ID, not the session object or auth event.
- Applies on sign-in, sign-out, and switching between accounts.
- No credentials, tokens, or personal data are written to logs or storage by this change.

### Regression tests added

Added `react-app/src/features/auth/AuthProvider.test.tsx` with three scenarios:

1. A previously unscoped cached query is cleared when an unauthenticated session signs in.
2. A previously unscoped cached query is cleared when the authenticated account changes.
3. A token refresh for the same user preserves that user's cached query data.

These tests complement the existing workspace-switch cache tests in `WorkspaceProvider.test.tsx`.

## Safety and scope boundaries

- No Supabase schema, migration, RLS policy, Auth setting, or production data was changed.
- No Cloudflare configuration, DNS, secret, deployment, paid resource, or external communication was changed.
- No merge to `main` or production release was performed.
- UI permission checks are not treated as authorization; backend enforcement remains mandatory.
- The change does not resolve the previously documented CRM account/contact ownership model or add missing `workspace_id` columns.

## Validation status

- Both changed source/test files were re-fetched from the target branch after commit and their content SHAs confirmed.
- The new Vitest tests were added but were **not executed in this environment**.
- GitHub Actions lookup for the current PR head returned no workflow runs. Therefore no CI pass, typecheck pass, build pass, or test pass is claimed.
- Local execution remains required: `cd react-app && npm ci && npm run test:run && npm run typecheck && npm run build`.

## Next stage

G63 should standardize shared query/error handling and audit module query keys and mutation paths. Prioritize modules that can expose CRM, sales, operations, affiliate, or finance data; preserve explicit column projections and keep finance/payout actions behind server-side authorization and human approval. Do not enable tenant-data rollout until schema migrations, verified RLS, and two-user negative API tests pass.

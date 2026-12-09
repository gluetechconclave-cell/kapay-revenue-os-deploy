# React CRM data-access and rollout-gate audit — 2026-12-08

## Scope

Read-only source inspection of `feature/affiliate-workspace-ui-v1` at branch head `bff04ac6ec6230c7a20ddbfa720cc4b8fe058929`. Files reviewed: Accounts, Contacts, Leads, Opportunities, Activities, Tasks, Delivery Projects data hooks; WorkspaceProvider; workspace data contract; generated Supabase types; React rollout environment file; CRM panel tests; existing CRM tenant migration/RLS drafts.

No application code, Production configuration, data, schema, Auth, RLS, or Cloudflare resources were changed in this audit.

## Executive conclusion

The repository already contains a substantial review-only workspace/tenant migration design and isolated PostgreSQL contracts for CRM. This is more mature and more directly aligned with the existing hybrid workspace direction than the earlier suggestion to introduce separate `crm_account_directions` / `crm_contact_directions` tables.

**Architecture correction:** retain the existing tenant migration design as the primary isolation model. Reuse existing direction authorization as an additional restriction where it exists. Do not create a parallel CRM ownership model unless product requirements explicitly call for cross-workspace shared companies or per-direction contact grants that the current workspace design cannot express.

The remaining gap is the React rollout behavior and the final ownership/sharing semantics, not absence of a tenant schema proposal.

## Existing migration and test assets discovered

The branch already contains:

- `docs/sql/WORKSPACE-IDENTITY-CORE-DRAFT.sql`
- `docs/sql/CRM-TENANT-ADDITIVE-DRAFT.sql`
- `docs/sql/CRM-TENANT-RLS-DRAFT.sql`
- `docs/sql/CRM-TENANT-POST-MIGRATION-PREFLIGHT-READONLY.sql`
- `docs/CRM-TENANT-MIGRATION-REVIEW.md`
- `docs/CRM-TENANT-RLS-CUTOVER-READINESS.md`
- `tests/crm-tenant-relational-contract.sql`
- `tests/crm-tenant-rls-contract.sql`
- `tests/crm-tenant-migration-integration-contract.sql`

The existing draft covers `accounts`, `contacts`, `leads`, `opportunities`, `tasks`, `activities`, and `delivery_projects`. It deliberately leaves workspace IDs nullable until an explicit legacy mapping is approved and makes clear that nullable composite foreign keys are not tenant isolation.

The existing cutover review correctly notes that:
- Workspace policies must be restrictive so they intersect with existing permissive direction policies.
- Accounts/contacts retain their existing platform-admin-only DELETE policy unless deliberately redesigned.
- The `delivery_projects.offer_id → offers.id` relationship is not yet included in the CRM tenant ownership cut and remains a blocker for enabling the full delivery-project module.
- Touchpoints need their own ownership migration and test coverage.
- No Production SQL has been applied.

The integration contract is designed for ephemeral PostgreSQL 17 and is not evidence of a live Supabase Preview run.

## Follow-up verification — fail-closed CRM hooks (2026-12-08)

The earlier legacy-mode risk statement below is superseded by the current branch implementation and tests. A follow-up source inspection at commit `ff3d55c550ecc13f822ade1c2742d10c5d1eaa24` confirms:

- `useAccounts` and `useContacts` enable their React Query reads only when an authenticated user exists, `VITE_ENABLE_WORKSPACES=true`, and `VITE_ENABLE_TENANT_DATA=true`. Both queries require a validated active workspace and include `workspace_id` in the Supabase predicate.
- Account/contact save mutations call `requireCrmTenantScope` before obtaining the Supabase client. If either rollout flag is unavailable, writes reject with the closed-gate message before any Supabase call.
- `workspaceDataContract.ts` documents this as a client-side release guard, not an authorization boundary.
- `crmWorkspaceHooks.test.tsx` and `crmTenantGate.test.tsx` assert idle/no-call behavior for reads and rejection/no-call behavior for writes when tenant rollout is disabled.
- `ContactsPanel` currently renders full name, email, phone and job title from the contact row. This is acceptable only after the database contact-PII policy is deployed and tested; the UI's workspace filter is not sufficient protection.

Accordingly, the earlier statement that the current React hooks issue unscoped legacy CRM reads when workspace mode is disabled is stale and should not be used as the current implementation description. With the checked-in production environment flags absent, CRM reads are idle and CRM writes are blocked by the hook-level guard.

- The Contacts panel now adds a presentation-layer gate: it shows no contact fields or create/edit controls until both tenant flags are ready and the active workspace role is owner/admin/manager/operator. Analysts and finance_viewers receive an access-restricted state. Regression tests cover disabled tenant readiness and analyst access. This is UX defense in depth only; database RLS remains mandatory.

**Remaining Preview caution:** `react-app/.env.production` still points to the existing Production Supabase URL and publishable key. No sign-in, signup, password reset, or CRM request was performed in this audit. Keep Preview QA away from real Production identities and CRM workflows until an isolated Supabase staging project with synthetic identities is available. The public publishable key is not a service-role secret, but it does not make Production Auth a safe test environment.

## React data-access findings

### Accounts and contacts

Current hooks:
- `react-app/src/features/accounts/useAccounts.ts`
- `react-app/src/features/contacts/useContacts.ts`

When workspace mode is active, the hooks include `workspace_id` in the query predicate and query key. Inserts attach the active workspace ID; updates add a workspace predicate. This is defense in depth only; RLS remains the authorization boundary.

When workspace mode is disabled:
- SELECT requests are unscoped by workspace.
- Account/contact updates filter only by record ID.
- Inserts attach `created_by` but no workspace ID.
- This falls back to the live legacy RLS policies, which currently allow every authenticated user to read all accounts and contacts.

The production React environment file has no workspace/tenant flags set, so the current build defaults to legacy mode. The React Preview Pages project is connected to the existing Production Supabase URL and publishable key; therefore an authenticated session in that Preview can reach Production Auth and, with current live policies, unscoped CRM rows. This audit did not sign in or perform any data read through the browser. This is a release/security concern, not a tested exploit.

### Direction-scoped operational modules

Leads, opportunities, activities, tasks and delivery projects filter by `direction_id`. When workspace mode is active they additionally filter by `workspace_id`. Their write hooks attach creator/owner fields and rely on RLS for authorization.

These records can reference accounts and contacts by UUID. A foreign key proves existence, not that the actor is allowed to see the parent PII or that the parent belongs to the same workspace/direction. The tenant composite-FK draft addresses same-workspace consistency for several edges; it does not replace direction membership checks.

### Workspace provider

`WorkspaceProvider` has a protective gate when workspace mode is enabled:
- membership lookup loading/error/no-membership states block business modules;
- when tenant data is not marked ready, business modules remain blocked;
- switching workspaces cancels queries and removes non-membership cache entries.

However, when `VITE_ENABLE_WORKSPACES` is false, the provider deliberately preserves legacy mode and renders business modules. This means the gate does not protect the current Preview build while the production environment flags are absent.

### Query cancellation and cache isolation

The inspected React Query functions do not accept and forward TanStack Query's `AbortSignal` to Supabase. The workspace switcher calls `cancelQueries()` before clearing cache. Without signal consumption, in-flight requests may not be aborted at the network layer, and a late result can undermine the intended cache-clearing boundary. Add signal forwarding to all workspace-scoped CRM and operational reads and a regression test with a deliberately delayed request that resolves after workspace switch.

### Type drift

The generated `react-app/src/integrations/supabase/database.types.ts` on this branch does not include `workspace_id` in the current `accounts` and `contacts` row/insert types, while the hooks bypass type validation by casting the client to generic `SupabaseClient`. The generated schema must be refreshed from the approved staging schema before enabling tenant queries; do not hand-wave this mismatch with broad casts.

## Required React remediation before Preview access is considered safe

1. Make the React Preview use a dedicated Supabase Preview/staging project and test identities. Do not use Production Auth for untrusted preview testing.
2. Until isolated staging exists, fail closed for accounts/contacts in React Preview rather than falling back to unscoped legacy reads or writes. A deliberate legacy compatibility mode must never be enabled against the current broad Production RLS policies.
3. Keep `VITE_ENABLE_WORKSPACES` and `VITE_ENABLE_TENANT_DATA` disabled until identity core, CRM ownership, backfill, restrictive RLS and all relational gates pass in staging.
4. Forward AbortSignal from every React Query queryFn into Supabase requests, including accounts, contacts and direction-scoped operational resources.
5. Refresh generated database types from the exact staging migration state; remove generic client casts used only to bypass missing tenant columns.
6. Add hook-level tests that verify:
   - no CRM query or mutation runs without a verified tenant scope;
   - workspace A query keys cannot be reused in workspace B;
   - an account/contact UUID from another workspace cannot be updated;
   - account/contact references on operational writes are rejected when they do not belong to the selected workspace and direction;
   - an in-flight response from workspace A cannot repopulate visible cache after switching to workspace B.
7. Extend the ownership cut to `offers` and `touchpoints` before enabling delivery projects or timeline flows.
8. Run actual migration integration and RLS tests on an isolated Supabase Preview project with distinct Auth JWTs. Disposable PostgreSQL CI is necessary but not sufficient.

## Release decision

**NO-GO for React Preview CRM access using Production Supabase Auth.** The current flags default to legacy mode, and the legacy Production policies are broad for accounts/contacts. Do not enable Preview sign-in or use Production credentials for QA until the Preview is isolated or CRM reads/writes are explicitly gated.

**NO-GO for tenant feature flags** until the approved migration and RLS contract is applied and verified in isolated staging. No Production changes are authorized or performed by this audit.

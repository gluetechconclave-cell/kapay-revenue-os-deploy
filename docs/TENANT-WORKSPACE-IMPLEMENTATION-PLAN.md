# KAPAY Revenue OS — tenant/workspace implementation blueprint

Status: implementation design prepared; no live schema changes.
Date: 2026-12-07

## Objective

Move from a direction-managed shared operating database to a self-service multi-tenant SaaS model without breaking existing records, RLS, integrations or reporting.

A tenant is a workspace. A workspace can belong to one person or an organization and can later contain multiple members. Direction/category modules are capabilities inside a workspace, not security boundaries between customers.

## Target entities

### workspaces
- id UUID primary key
- name
- slug (optional, unique where present)
- kind: personal | organization
- owner_user_id
- status: active | suspended | archived
- created_at, updated_at

### workspace_memberships
- id UUID primary key
- workspace_id
- user_id
- role: owner | admin | manager | operator | analyst | finance_viewer
- status: invited | active | suspended
- invited_by, accepted_at, created_at
- unique(workspace_id,user_id)
- indexes on (user_id,status) and (workspace_id,status,role)

### workspace_direction_access
- workspace_id
- direction_id
- enabled
- config JSONB for module-specific options only (never authorization claims)
- unique(workspace_id,direction_id)

### workspace_audit_events
- workspace_id
- actor_user_id
- event_type
- entity_type, entity_id
- before/after JSONB with sensitive fields redacted
- request_id, created_at
- append-only to browser roles

## Authorization rules

- The workspace owner has full workspace administration.
- Admin manages members, settings and modules, but sensitive finance permissions remain separately configurable.
- Manager manages CRM/sales/operations/monetization within assigned module scope.
- Operator creates and updates operational records but cannot change members, security settings or payout approvals.
- Analyst is read-only for assigned business modules.
- Finance viewer reads finance summaries and ledger status; cannot approve or execute payouts.
- Payout preparation and payout execution are distinct permissions; execution remains disabled until a separately approved, audited payment integration exists.
- A user can belong to several workspaces; the active workspace is selected explicitly and is never trusted as an authorization claim.
- No authorization decisions use user-editable auth.user_metadata.

## Data ownership and migration

Add workspace_id to every tenant-owned operational entity only after mapping all tables, foreign keys, views, RPCs, triggers and jobs. Expected groups:
- CRM: accounts, contacts.
- Sales: leads, opportunities, pipeline events.
- Operations: projects, tasks, activities.
- Monetization: advertisers, offers, campaigns, tracking links, partner applications, affiliate content.
- Analytics: click/conversion attribution records and reporting aggregates.
- Finance: commissions, adjustments, payout batches and payout records.

Reference/catalog data (for example, direction definitions and system dictionaries) remains shared and read-only unless there is a clear customer-owned use case.

Do not infer workspace ownership from an email address, browser field, user_metadata or the first member who happens to access a row. Existing shared records require an explicit, reviewed ownership mapping. Ambiguous records stay in a restricted legacy workspace until an owner is confirmed.

Every relationship between two customer-owned records must be tenant-safe. Prefer composite foreign keys such as (workspace_id, related_record_id) where feasible; otherwise enforce the same invariant in a database constraint/trigger. A record in workspace A must never reference a record in workspace B.

## RLS design

- Enable RLS on every exposed tenant table.
- Policies must check workspace membership and the requested operation, not merely TO authenticated.
- Keep membership and role checks in private-schema helper functions with a fixed search_path and strict auth.uid() validation. Grant EXECUTE only to required roles.
- Avoid recursive membership RLS by using narrowly scoped private helpers, and review their SECURITY DEFINER ownership and grants.
- UPDATE policies need both USING and WITH CHECK to prevent workspace_id reassignment.
- No service_role or secret key in browser code.
- Views must use security_invoker where supported or be inaccessible to browser roles.
- RPCs that write tenant records must derive workspace identity from verified membership and validate every related entity belongs to that workspace.

## Signup and onboarding

1. Auth creates a user.
2. An idempotent database trigger provisions one personal workspace and owner membership.
3. Demo assignment is attached separately by the versioned snapshot mechanism; it does not create operational records.
4. User sees onboarding to name the workspace, choose modules and optionally invite members.
5. Operational CRUD becomes available only after workspace membership and RLS checks pass.
6. Organization conversion/ownership transfer is an explicit audited action.

The demo trigger is best-effort and must not block Auth signup. Workspace provisioning is a core authorization invariant; if it fails, either roll back the user creation safely or put the account into a recoverable onboarding state that grants no operational access. Never silently grant broad access.

## Phased implementation

### T0 — schema inventory (blocking prerequisite)
- Refresh table, column, FK, index, RLS, policy, trigger, view, RPC and Edge Function inventories.
- Map every current direction permission and role to the target workspace roles.
- Identify global/shared rows and ambiguous legacy ownership.
- Save a baseline snapshot and rollback plan.

### T1 — additive identity schema
- Create workspaces, workspace_memberships, workspace_direction_access and audit structures.
- Add strict helper functions and tests.
- Create personal workspace + owner membership on signup, idempotently.
- Do not yet replace current operational policies.

### T2 — tenant columns and backfill
- Add nullable workspace_id columns and indexes to operational tables.
- Backfill only verified records to a restricted legacy workspace or known owner workspace.
- Add tenant-safe composite relationships.
- Keep old reads working while validating new ownership mapping.

### T3 — dual authorization
- Add workspace-aware policies and compare access outcomes against current direction policies.
- Run owner/admin/manager/operator/analyst/finance-viewer and cross-workspace negative tests.
- Verify exports, analytics, joins, views, RPCs and automation jobs.

### T4 — application integration
- Add workspace switcher, onboarding, membership management, invitations and role-aware navigation.
- Pass workspace_id to data creation only as a hint; database verifies membership and derives authority.
- Add audit trail and clear permission errors.

### T5 — controlled rollout
- Apply to a dedicated non-production Supabase environment.
- Run RLS/advisor checks, signup, CRUD, cross-tenant penetration tests and backup/restore.
- Migrate a small pilot workspace, compare results, then request explicit production approval.
- Keep a reversible fallback until all dependent workflows are verified.

## Performance principles

- Index tenant tables by workspace_id plus their primary filter/order columns.
- Avoid N+1 calls; fetch related module summaries via bounded RPCs or joins.
- Use keyset pagination for large event tables and never load all events into a dashboard.
- Partition only after measured volume justifies operational complexity.
- Keep demo templates shared and versioned; target one assignment row per workspace, shared by all its members.
- Cache immutable reference/demo snapshots where useful; do not cache across authorization boundaries without a workspace-aware cache key.
- Use EXPLAIN (ANALYZE, BUFFERS) on representative queries after the live schema is reachable.
- Set retention/archival rules for raw click telemetry and audit logs before event volume grows.

## Current blockers and safety boundary

**T0 + ownership mapping refreshed: 2026-12-07.** See also `docs/WORKSPACE-IDENTITY-ARCHITECTURE.md` for the target identity, signup and demo alignment contract. Read-only inventory and aggregate data checks are documented in:
- `docs/SCHEMA-INVENTORY-2026-12-07.md`
- `docs/TENANT-DATA-OWNERSHIP-MAP.md`
- `docs/TENANT-FOREIGN-KEY-MAP.md` (all 87 public FK edges)
- `docs/WORKSPACE-IDENTITY-ARCHITECTURE.md`
- `docs/sql/TENANT-BACKFILL-PREFLIGHT.sql` (read-only preflight for backfill and graph validation; executed successfully against live Supabase in READ ONLY transaction on 2026-12-07)

Confirmed baseline:
- 30 public base tables; RLS enabled on all 30; no FORCE RLS.
- 101 public RLS policies, 87 public foreign keys, 123 public indexes, 9 public triggers, 0 public views.
- 1 Auth user, 1 profile, 1 global admin role, 5 direction memberships across 5 of 6 active directions.
- All 3 CRM accounts and all 3 contacts have the same single creator; all contact→account references resolve; creator mismatches = 0.
- Leads (3), opportunities (3), tasks (8), activities (3) and projects (3) have one distinct owner/creator where applicable. Their operational rows use DIR-01, DIR-02 and DIR-04.
- DIR-06 has 88 affiliate records, 0 ordinary direction memberships, and null creator/owner fields where present. Affiliate applications include business/contact/audience data. Treat the whole legacy set as restricted until provenance and publication rights are reviewed; do not make it a global catalogue.
- Existing profile signup trigger `on_auth_user_created` calls `public.handle_new_user()`; it only creates the profile. Do not replace it casually.
- Current private helpers are SECURITY DEFINER, owned by postgres, use an empty search_path, and check auth.uid(). `is_admin()` is a global bypass; `can_edit_any_direction()` allows any direction_manager/specialist to edit CRM rows without a row-level direction boundary.
- `accounts` and `contacts` are readable by all authenticated users. Their INSERT/UPDATE policies also use `can_edit_any_direction()`. This is a confirmed cross-tenant and cross-direction risk before unrelated customer registration.
- User financial profile/instrument/tax and payout-profile tables are currently empty; keep their future visibility user-scoped and confidential by default.
- Security advisor: leaked-password protection disabled (WARN). Performance: two unindexed FKs on payout profiles, multiple permissive SELECT policies on payout routes, 84 unused-index notices. Do not drop indexes based only on unused notices.

**Migration decision:** prepare one restricted legacy workspace for the sole existing Auth user. CRM and direction-owned operational records can be mapped to that workspace after the owner ID is verified in the isolated migration test. Assign unowned DIR-06 rows to the same restricted legacy workspace, not a public/shared catalogue. Keep direction definitions as shared module references. Do not infer that all six directions should be enabled merely because the current global admin can see them.

**Do not perform automatic hardening on Production.** Keep existing policies until a tested additive workspace layer is ready. No `FORCE ROW LEVEL SECURITY`, policy replacement, global-role conversion, or trigger replacement without non-production validation and explicit production approval.

### G1 — ownership map and isolated RLS contract (prepared)
- Verified row counts and owner/creator aggregates without exporting personal content.
- Classified all 30 public tables into CRM/sales/operations, shared directions, affiliate legacy data, personal finance, profile and audit.
- Documented the DIR-06 quarantine and cross-tenant FK requirements.
- Added a disposable PostgreSQL 17 CI contract test for workspace membership RLS, owner/admin/manager/operator writes, analyst/finance_viewer read-only access, invited/suspended membership denial, personal finance privacy, membership revocation, workspace reassignment denial and composite-FK tenant integrity.
- Added a separate signup contract: the existing profile trigger and an additive workspace trigger coexist; each new user gets one personal workspace and owner membership; repeated provisioning is idempotent; different signups remain isolated; privileged provisioning helpers are not directly executable by browser roles.
- Minimal RLS contract passed (run 47792710318). Expanded RLS role matrix + signup provisioning/idempotency contracts both passed on commit `a36ff7712e90d1145bca78fa5c7569debb6363ba` in GitHub Actions push run [47793549060](https://github.com/gluetechconclave-cell/kapay-revenue-os-deploy/actions/runs/47793549060) and PR run [47793559753](https://github.com/gluetechconclave-cell/kapay-revenue-os-deploy/actions/runs/47793559753).
- Workflow: `.github/workflows/tenant-rls-contract.yml`; SQL: `tests/tenant-workspace-rls-contract.sql` and `tests/tenant-signup-provisioning-contract.sql`.


### Non-production environment decision
- The only Supabase development branch currently listed is named `main`; its migration status is `MIGRATIONS_FAILED`. It is not a trustworthy validation target and was not reset or modified.
- Supabase quoted a new development branch at **$0.01344/hour** for the current organization.
- Because the project constraint is free-tier/no paid actions without approval, no new Supabase branch was created. The GitHub Actions PostgreSQL 17 contract remains the zero-additional-Supabase-cost validation layer.
- Actual migration validation remains blocked until a free isolated database is available or the owner explicitly authorizes the quoted branch cost. No paid resource was started.

### Next implementation steps
1. Run and pass the isolated PostgreSQL contract workflow.
2. Extend the test harness to cover signup provisioning idempotency and all six workspace roles.
3. Draft additive identity schema for `workspaces`, `workspace_memberships`, `workspace_direction_access` and append-only audit events; preserve the current profile trigger.
4. Complete: generated the full 87-FK relationship matrix. Next, classify each FK as same-workspace composite, shared catalogue, Auth identity or user-owned finance, then turn that map into migration SQL and backfill validation queries.
5. Only after a non-production Supabase environment is available, validate actual migrations and two-user RLS behavior.
6. Request explicit approval before Production migration or policy cutover.

No live migration, policy, trigger, grant, Auth setting, secret or Production deployment was changed.
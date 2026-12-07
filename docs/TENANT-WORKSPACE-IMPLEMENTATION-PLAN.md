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
- Keep demo templates shared and versioned; one assignment row per account.
- Cache immutable reference/demo snapshots where useful; do not cache across authorization boundaries without a workspace-aware cache key.
- Use EXPLAIN (ANALYZE, BUFFERS) on representative queries after the live schema is reachable.
- Set retention/archival rules for raw click telemetry and audit logs before event volume grows.

## Current blockers and safety boundary

The previous metadata audit found 28 public base tables with RLS enabled, a direction-membership authorization model, no general workspace membership layer, and globally readable CRM accounts/contacts under existing policies. A full relationship inventory must be refreshed before changing these rules.

During this implementation session, the Supabase connection returned ECONNREFUSED for read-only SQL and advisor requests. Therefore:
- no live migration was applied;
- no live policies were altered;
- no assumptions were made about the current state after the last successful audit;
- T0 must be rerun when the Supabase connection is restored.

Production main and existing operational data remain untouched.

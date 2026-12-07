# Tenant and workspace ownership readiness audit

Audit date: 2026-12-07
Scope: metadata and RLS policy inspection of the connected Supabase project. No schema or policy changes were made.

## Current verified state

- All 28 public base tables returned by the metadata query have Row Level Security enabled.
- Most operational tables use direction-scoped policies through private.has_direction_access(direction_id) for reads and private.can_edit_direction(direction_id) for writes.
- The private authorization model is based on private.user_roles and private.direction_memberships. Edit permissions require admin, direction_manager or specialist; direction membership alone grants read access.
- The existing auth.users trigger creates public.profiles only. It does not create a tenant/workspace, assign a role or grant direction memberships.
- public.directions currently contains six active product directions.
- public.accounts and public.contacts are not tenant-scoped: their read policies allow authenticated users to read rows, and their edit policies use the global can_edit_any_direction() check.
- Several finance profile tables are user-scoped through user_id, but most CRM, sales, operations and affiliate records have direction_id rather than a tenant/workspace owner.
- No general-purpose organization/workspace membership model was found in the public schema.

## Product consequence

The current database is suitable for a direction-managed internal operating model, but it is not yet a complete self-service multi-tenant SaaS model. A newly registered user receives a profile but does not automatically receive a role or editable directions. Do not promise a new customer that all operational CRUD is available immediately after signup until tenant provisioning and authorization are implemented.

## Recommended target model

1. organizations/workspaces: one personal workspace created on signup; later support multiple workspaces per user.
2. workspace_memberships: user_id, workspace_id, role, status, invited_by, created_at; unique user/workspace membership.
3. workspace-scoped records: add workspace_id to each operational table, including CRM, sales, operations, affiliate, tracking, analytics and finance.
4. directions become workspace capabilities or templates; existing direction IDs remain dimensions inside a workspace, not tenant boundaries.
5. RLS helper functions in a non-exposed private schema check active workspace membership and role. Policies must check both workspace ownership and record-level direction permissions where needed.
6. onboarding provisions a workspace and owner membership through a protected database trigger. Never trust user-editable auth user_metadata for authorization.
7. audit_log records sensitive changes, membership changes, status transitions, commission decisions and payout preparation.
8. test fixtures and sample scenarios remain in a dedicated per-workspace demo data model and never enter production ledgers.

## Migration strategy

### Phase A — inventory and mapping
- Enumerate every table, foreign key, RLS policy, view, RPC, trigger, Edge Function and scheduled job that reads or writes tenant data.
- Map current records to a legacy workspace without inferring ownership from untrusted client data.
- Identify shared reference data (for example, direction catalog) separately from customer-owned records.

### Phase B — additive schema
- Create workspace and membership tables with RLS.
- Add nullable workspace_id columns and supporting indexes to operational tables.
- Backfill only records with a verified owner mapping; isolate ambiguous rows in a controlled legacy workspace.
- Add dual-read/dual-write compatibility only where necessary and covered by tests.

### Phase C — policy transition
- Add workspace-aware policies and private helper functions.
- Test owner, manager, specialist, read-only member, invited-but-not-accepted user and cross-tenant denial.
- Verify joins and foreign keys cannot connect records across workspaces.
- Replace direction-only policies only after the new policies are proven in a non-production environment.

### Phase D — self-service onboarding
- Create personal workspace + owner membership for each new user.
- Provide workspace setup and invite flow.
- Preserve the separate demo workspace; let the owner keep, delete or restore it.
- Validate that a normal new signup can create CRM, sales, campaigns and tracking records only inside their own workspace.

### Phase E — rollout
- Apply migrations in a dedicated non-production environment first.
- Run cross-tenant penetration tests, RLS advisors and end-to-end signup/CRUD tests.
- Plan a reversible rollout and explicit backup/restore point.
- Only then request approval for production migration.

## Non-goals until approved

- No production RLS changes.
- No automatic promotion of every signup to admin, direction_manager or specialist.
- No sharing or copying existing customer data into new workspaces without an ownership map.
- No service-role key in the browser.
- No payment, payout or external publication automation.

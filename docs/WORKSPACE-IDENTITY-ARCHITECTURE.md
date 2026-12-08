# ADR — Workspace identity and tenant isolation

**Status:** proposed, validated as a minimal contract; not applied to live Supabase  
**Date:** 2026-12-07  
**Branch:** feature/tenant-data-mapping

## Decision

KAPAY will evolve from direction-scoped authorization to a workspace-first SaaS model.

- A workspace is the customer data boundary.
- A direction is a functional module/capability enabled inside a workspace.
- A user can belong to multiple workspaces.
- Workspace selection in the UI is context only; database membership and RLS are authoritative.
- Existing direction memberships remain in place during a dual-authorization transition and are retired only after verification.
- Platform support/admin authority is separate from ordinary workspace roles and is never silently granted to every workspace.

## Proposed identity schema

### public.workspaces

| Field | Type / rule | Purpose |
|---|---|---|
| id | uuid PK | Stable workspace identity |
| name | text NOT NULL | Display name |
| slug | text nullable, unique when set | Optional URL identifier |
| kind | personal / organization | Workspace type |
| owner_user_id | uuid FK auth.users | Initial accountable owner |
| status | active / suspended / archived | Lifecycle state |
| created_at, updated_at | timestamptz | Audit metadata |

Unique partial index: one personal workspace per owner. An owner may participate in additional organization workspaces.

### private.workspace_memberships

| Field | Type / rule | Purpose |
|---|---|---|
| workspace_id | FK workspaces | Tenant |
| user_id | FK auth.users | Member |
| role | owner/admin/manager/operator/analyst/finance_viewer | Workspace role |
| status | invited/active/suspended | Membership lifecycle |
| invited_by | nullable user FK | Invitation provenance |
| accepted_at | nullable timestamptz | Acceptance evidence |
| created_at | timestamptz | Audit metadata |

Primary/unique key: (workspace_id,user_id). Indexes: (user_id,status) and (workspace_id,status,role). RLS enabled, but no direct browser table access; narrow private helpers expose only membership decisions.

### public.workspace_direction_access

- workspace_id FK
- direction_id FK to shared directions catalogue
- enabled boolean
- config jsonb for non-security module preferences only
- updated_at
- unique(workspace_id,direction_id)

Direction definitions remain shared reference data. Module configuration is workspace-owned. Config JSON must never be used as an authorization claim.

### workspace audit

Use an append-only workspace audit stream with workspace_id, actor_user_id, event type, entity reference, request/correlation ID and redacted before/after metadata. Browser roles cannot update or delete events. Membership, role, market-profile and data-export changes must be recorded.

## Role and permission matrix

| Capability | Owner | Admin | Manager | Operator | Analyst | Finance viewer |
|---|---:|---:|---:|---:|---:|---:|
| Read enabled business modules | ✓ | ✓ | ✓ | ✓ | ✓ | Limited summaries |
| Create/update CRM and sales | ✓ | ✓ | ✓ | Scoped | — | — |
| Create/update operations | ✓ | ✓ | ✓ | ✓ | — | — |
| Manage workspace members | ✓ | ✓ | — | — | — | — |
| Configure module access | ✓ | ✓ | — | — | — | — |
| Read audit events | ✓ | ✓ | Scoped | — | Scoped | Finance audit summary |
| Read personal tax/payment instrument data of another user | — by default | — by default | — | — | — | — |
| Approve commissions/payouts | Separately gated | Separately gated | — | — | — | — |
| Execute payments/payouts | Disabled pending separate approval | Disabled pending separate approval | — | — | — | — |

The matrix is intentionally conservative. Finance summary visibility does not imply access to a member's legal name, tax residence, financial instrument, payout credentials or KYC evidence.

Platform support is a separate global role with time-bound, reason-coded, audited access; it is not a workspace role and does not automatically grant data access.

## RLS and database integrity contract

1. Tenant-owned tables have workspace_id and RLS enabled.
2. SELECT checks active membership for that workspace.
3. INSERT checks active membership plus an allowed write role.
4. UPDATE has both USING and WITH CHECK; workspace_id reassignment is denied.
5. DELETE is separately restricted by entity and role; default is no delete for operational/financial records.
6. Membership status is checked from the database on every request, not copied into stale JWT custom claims.
7. Private helper functions use fully qualified names, fixed empty search_path, strict auth.uid() validation and minimal return values. SECURITY DEFINER ownership and EXECUTE grants are reviewed explicitly; PUBLIC/anon execute is revoked.
8. No user_metadata field is used for authorization.
9. Each tenant-owned referenced table has a unique (workspace_id,id) key. Relationships between tenant-owned tables use composite FKs (workspace_id, referenced_id). Shared catalog and auth references keep their normal FK.
10. RPCs, exports, analytics, storage object paths and background jobs enforce the same workspace boundary.
11. All workspace-scoped queries include an explicit workspace_id filter for predictable query plans; RLS remains the security boundary.

The disposable PostgreSQL contract tests already exercise workspace-scoped reads, role writes, analyst/finance_viewer read-only behavior, invited/suspended denial, membership revocation, workspace_id reassignment denial and composite-FK isolation.

## Signup transaction

The existing profile trigger `on_auth_user_created → public.handle_new_user()` is preserved.

Add a separate trigger after the Auth user insert:
1. Create one personal workspace for NEW.id.
2. Insert owner/active membership.
3. Enforce one personal workspace per user with a unique partial index.
4. Make provisioning idempotent with ON CONFLICT + deterministic lookup.
5. If core workspace provisioning fails, fail the Auth transaction; do not leave an account with broad or partial access.
6. Do not read user_metadata for role, ownership or permission. It may be used for a display label only after validation.

Demo provisioning is a separate best-effort concern: a failure to attach a demo must not block signup, but core workspace membership must exist before any operational CRUD.

## Demo workspace alignment

The prepared PR #9 demo model currently assigns one demo snapshot per user. Before applying its migration, align it with the workspace model:

- One demo assignment per workspace, not per member.
- A personal workspace receives one assignment at signup.
- Additional members of an organization share the same workspace demo snapshot; do not duplicate the 17 template rows or create a separate demo assignment per member.
- Deleting demo assignment removes only that workspace's attachment, never the shared template.
- Restore attaches the current template version to that workspace.
- A later organization conversion keeps the same workspace/demo assignment.
- No operational customer records are copied into the template.

This adjustment should happen before the first live application of PR #9's migration, because it has not yet been applied to the current Supabase database.

## Existing data mapping

- Current single Auth user → one restricted legacy personal workspace.
- CRM accounts/contacts and owned sales/operations rows → that legacy workspace after owner verification.
- DIR-01 through DIR-05 memberships → candidate module access for the legacy workspace.
- DIR-06's 88 unowned affiliate records → restricted legacy content, not a global catalogue. Do not enable the module or expose those records to new workspaces until provenance and disclosure rights are reviewed.
- directions → shared module catalogue.
- offers → tenant-owned until the sharing model is confirmed.
- profiles and financial/tax/payout-profile data → user-scoped.
- audit_log → preserve legacy rows; new audit events include workspace_id.

## Migration order and rollback

### T1 — additive identity layer
Create workspaces, memberships, direction access and audit tables; helper functions; signup provisioning; indexes. Do not change existing business table policies yet.

### T2 — workspace columns
Add nullable workspace_id to tenant-owned tables; backfill verified legacy rows; add composite unique keys and same-workspace FKs. Validate all 87 existing FK edges and null/optional relationship semantics.

### T3 — dual authorization
Add workspace-aware RLS while retaining direction policies. Compare allowed row sets and run negative tests using two real Auth users in non-production.

### T4 — application
Add workspace switcher, onboarding, membership management and module settings. Add workspace_id to typed data access and invalidate query caches on workspace change. Do not rely on the client value as authority.

### T5 — cutover
Only after complete tests: replace old broad CRM policies, retire legacy direction-only authorization where appropriate, and migrate demo assignment to workspace scope. Production cutover requires explicit approval and a verified rollback/backup plan.

Rollback before cutover: disable new provisioning trigger, remove only additive identity objects if no data depends on them, restore previous code path. After data backfill, rollback requires retaining workspace_id and mapping records back to legacy direction rules; do not drop columns automatically.

## Release gates

- Two independent Auth users in separate workspaces.
- All six roles and invited/suspended states.
- Negative cross-tenant SELECT/INSERT/UPDATE/DELETE and FK tests.
- Signup failure/rollback and idempotency.
- Demo sharing across multiple workspace members without duplication.
- Existing profile trigger unaffected.
- No access to personal financial/tax data by other workspace members by default.
- Advisors, query plans, backup/restore and audit review.
- Production approval is separate from code review and CI success.

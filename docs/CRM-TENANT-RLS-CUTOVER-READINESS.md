# CRM tenant RLS cutover readiness

**Status:** review draft only; no production SQL applied.  
**Branch:** `feature/tenant-data-mapping`  
**Scope:** accounts, contacts, leads, opportunities, tasks, activities, delivery_projects.

## Verified identity contract

The current Workspace Identity Core draft defines:

- `private.is_workspace_member(uuid)`: active membership required for read access.
- `private.can_write_workspace(uuid)`: active membership with role `owner`, `admin`, `manager`, or `operator`.
- `private.can_manage_workspace(uuid)`: active `owner` or `admin`.
- Membership states: `invited`, `active`, `suspended`.
- Roles: `owner`, `admin`, `manager`, `operator`, `analyst`, `finance_viewer`.

For CRM tables, the proposed matrix is:
| Role | Read | Insert | Update | Delete |
|---|---:|---:|---:|---:|
| owner | yes | yes | yes | yes |
| admin | yes | yes | yes | yes |
| manager | yes | yes | yes | subject to existing legacy policy |
| operator | yes | yes | yes | subject to existing legacy policy |
| analyst | yes | no | no | no |
| finance_viewer | yes | no | no | no |

**Important exception from the live policy audit:** `accounts` and `contacts` currently have a separate permissive DELETE policy using `private.is_admin()`. The restrictive workspace policy cannot grant DELETE to a workspace manager/operator if that legacy policy rejects it. Until the legacy admin policy is deliberately redesigned and tested, deletion of these two tables remains platform-admin-gated. The other five tables retain direction-based DELETE policies. This is intentional least-privilege behavior, not a missing workspace check.

This follows the existing `can_write_workspace` helper exactly. It does not infer role permissions beyond that helper. Product-owner review is still required before production activation.

## Why restrictive policies

Live schema audit found existing direction-based RLS policies on the business tables. PostgreSQL permissive policies combine with OR; a new permissive workspace policy alone could therefore broaden access. The proposed policies are `AS RESTRICTIVE`, so workspace membership and write-role checks are ANDed with the existing permissive direction policies. Existing direction authorization remains a second gate.

Before applying:
1. Inventory every existing policy, command, role, and permissive/restrictive mode for all seven tables.
2. Confirm each command has a suitable existing permissive policy for the intended role. If not, design a narrow replacement that preserves direction/module authorization; never add `USING (true)` in Production.
3. Confirm SQL table privileges separately from RLS. This draft intentionally grants no table privileges.
4. Confirm helper functions exist with fixed empty search_path and execute grants only to authenticated.
5. Verify no service-role/BYPASSRLS credentials are used by browser clients.

## Live policy audit — read-only

A fresh read-only query of `pg_policies` and `pg_class` on the existing Supabase project returned:

- All seven tables already have RLS enabled, but `FORCE ROW LEVEL SECURITY = false`.
- `accounts` and `contacts`: SELECT is available to every authenticated user; INSERT/UPDATE use `private.can_edit_any_direction()`; DELETE uses `private.is_admin()`. These policies have no workspace predicate.
- `leads`, `opportunities`, `tasks`, `activities`, and `delivery_projects`: SELECT uses `private.has_direction_access(direction_id)`; INSERT/UPDATE/DELETE use `private.can_edit_direction(direction_id)`. These policies also have no workspace predicate.
- Authenticated has SELECT/INSERT/UPDATE/DELETE table privileges on all seven tables; row authorization is currently left to RLS.

Consequences:
1. Workspace policies must be restrictive and remain intersected with the existing permissive direction/admin policies.
2. A workspace role cannot broaden existing legacy direction rights. In particular, the accounts/contacts DELETE admin gate remains in force.
3. Enabling FORCE RLS is a separate cutover decision; it affects table owners but does not override superuser or BYPASSRLS roles.
4. No changes were made to live policies, grants or RLS flags during this audit.

## Files

- `docs/sql/CRM-TENANT-RLS-DRAFT.sql`: review-only restrictive RLS policy proposal.
- `tests/crm-tenant-rls-contract.sql`: isolated PostgreSQL test for all seven tables.
- `docs/sql/CRM-TENANT-POST-MIGRATION-PREFLIGHT-READONLY.sql`: SELECT-only validation for null workspace IDs, cross-workspace relationships and orphans.

## Test coverage

The isolated contract creates a non-BYPASSRLS `authenticated` role and uses `SET LOCAL ROLE authenticated`. It tests:

- Workspace A cannot read workspace B; active member reads only own workspace.
- Owner can create/update/delete within their workspace.
- Forged cross-workspace INSERT is rejected.
- Cross-workspace UPDATE/DELETE affect zero rows.
- Analyst can read but cannot write.
- Manager can write within workspace but cannot move a row across workspace boundary.
- Suspended membership loses access on the next statement.
- Restrictive policies remain intersected with an existing permissive policy, matching PostgreSQL policy composition.

The fixture is rolled back and contains no production data.

## Cutover gates — all required

- [ ] Apply identity + additive CRM schema only in a disposable Supabase project.
- [ ] Resolve explicit legacy owner-to-workspace mapping; do not infer ownership from one-user row counts.
- [ ] Run post-migration preflight; all null, orphan and cross-workspace mismatch counts must be zero.
- [ ] Make `workspace_id` NOT NULL on all seven tables.
- [ ] Validate every composite FK.
- [ ] Inventory and preserve direction policies; review restrictive policy composition.
- [ ] Run tenant RLS contract against actual migration output, not only isolated model.
- [ ] Verify all six roles and revoked/suspended/invited states.
- [ ] Verify user-scoped finance/tax/payment records remain private.
- [ ] Only after all above, request explicit approval for Production migration and feature flag changes.

## Rollback principles

- Do not drop workspace columns or constraints automatically as a rollback.
- First disable tenant feature flags and restore the previous application build if needed.
- Preserve workspace mapping data and audit evidence.
- Any policy rollback must be reviewed against current live policies; do not disable RLS or remove legacy direction controls.
- Production migration, backfill, RLS activation, and deploy remain approval-gated.


## Integration contract

`tests/crm-tenant-migration-integration-contract.sql` now applies the actual review drafts in dependency order inside an ephemeral PostgreSQL 17 transaction:

1. Creates minimal Supabase-compatible `auth.users`, `auth.uid()`, directions and verified legacy policy shapes.
2. Applies Workspace Identity Core, CRM additive constraints, CRM restrictive RLS, and touchpoints ownership draft.
3. Verifies signup provisioning, workspace A/B isolation while legacy direction policies remain permissive, composite FK denial, role access, trigger-derived touchpoint ownership, mixed-parent rejection, and membership suspension.
4. Rolls back all fixture objects and rows.

This is a schema-integration contract, not a full Supabase clone. Production remains untouched. The first run exposed and fixed a PL/pgSQL conditional syntax error. The corrected end-to-end contract passed in PostgreSQL 17 CI (push run 47829561565 and PR run 47829572443).

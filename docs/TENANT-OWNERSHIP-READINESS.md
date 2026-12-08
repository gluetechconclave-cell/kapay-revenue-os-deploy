# Tenant and workspace ownership readiness audit

**Audit date:** 2026-12-07  
**Mode:** read-only Supabase schema, policy and aggregate ownership inspection  
**Current stage:** G1 ownership map + isolated RLS contract prepared  
**No live schema or policy changes were made.**

## Verified live baseline

- 30 public base tables; RLS enabled on all 30; no FORCE RLS.
- 101 public RLS policies, 87 foreign keys, 123 indexes, 9 public triggers, 0 public views.
- 1 Auth user, 1 profile, 1 global admin, 5 direction memberships.
- Six active product directions; the current user has membership in five.
- Existing profile trigger `on_auth_user_created → public.handle_new_user()` creates the profile only.
- No workspace identity/membership model exists in the live schema.
- No account demo snapshot tables exist in the live schema; PR #9 migration remains unapplied.

## Verified data ownership

- CRM: 3 accounts and 3 contacts; all six rows have one common creator; all contact→account references resolve; creator mismatches = 0.
- Sales/operations: 3 leads, 3 opportunities, 8 tasks, 3 activities and 3 projects; where owner/creator fields exist, they resolve to one current user. Operational rows are in DIR-01, DIR-02 and DIR-04.
- DIR-06: 88 affiliate records, no ordinary direction memberships, null creator/owner fields where present. Three affiliate application records include business/contact/audience fields. Treat as confidential legacy data, not public catalogue.
- Personal finance/tax/payout-profile tables are empty. Keep their future visibility user-scoped and confidential by default.
- Directions are shared module definitions, not tenant boundaries.

Full map: [TENANT-DATA-OWNERSHIP-MAP.md](TENANT-DATA-OWNERSHIP-MAP.md)  
Full metadata baseline: [SCHEMA-INVENTORY-2026-12-07.md](SCHEMA-INVENTORY-2026-12-07.md)

## Confirmed RLS risk

`accounts` and `contacts`:
- SELECT allows every authenticated user.
- INSERT and UPDATE use `private.can_edit_any_direction()`.
- That helper grants edit if the user is global admin or has manager/specialist role in any direction; the CRM tables themselves have no direction_id to scope the row.
- DELETE is admin-only.

This is a cross-tenant/cross-direction risk for future non-admin users. Do not open self-service customer registration until a tested workspace authorization layer replaces this broad access path.

## Migration decision

Prepare one restricted legacy workspace for the sole existing Auth user:
- map CRM and owned sales/operations rows after verifying owner IDs inside the isolated test environment;
- map all unowned DIR-06 rows into the same restricted legacy workspace;
- keep direction definitions shared;
- preserve user-scoped finance and tax data;
- preserve the existing profile trigger and add idempotent workspace provisioning separately or via a carefully composed transaction.

Do not infer that a direction equals a tenant. New workspaces enable shared direction modules through `workspace_direction_access`; tenant-owned operational rows carry workspace_id. Cross-workspace references must be prevented by composite foreign keys or equivalent database-enforced constraints.

## G1 contract tests added

- `tests/tenant-workspace-rls-contract.sql`: disposable minimal PostgreSQL model.
- `.github/workflows/tenant-rls-contract.yml`: GitHub Actions workflow using ephemeral PostgreSQL 17.
- Covers: workspace-scoped SELECT, write permission by role, analyst read-only, cross-workspace INSERT denial, workspace reassignment denial, cross-workspace composite FK denial and immediate revocation after membership removal.

This is a design contract test, not a migration test against the live Supabase schema. It must pass before the tenant identity schema is drafted for non-production validation.

## Remaining gates

1. Confirm CI contract passes.
2. Extend tests to all workspace roles and idempotent signup provisioning.
3. Complete FK-by-FK ownership/relationship map.
4. Draft additive workspace identity schema and migration rollback plan.
5. Obtain isolated non-production Supabase environment and test two real users.
6. Only after explicit approval, schedule Production migration and RLS cutover.

No production policies, triggers, grants, Auth settings, secrets or deployment settings have been changed.

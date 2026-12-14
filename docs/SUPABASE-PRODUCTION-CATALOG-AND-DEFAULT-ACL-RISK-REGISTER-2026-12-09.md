# Production catalog snapshot and access-control risk register — 2026-12-09

## Scope

Read-only snapshot of the existing Supabase project `oliyosohbvroweyywzhf` (PostgreSQL 17.12, region `ap-southeast-1`, status `ACTIVE_HEALTHY`) and GitHub repository history.

No DDL, DML, migration, grant, policy, Auth, function, secret, branch, or deployment changes were made. No user data rows were selected or exported.

## Migration-source recovery search

The eight missing historical migration files were checked against:
- canonical repository `gluetechconclave-cell/kapay-revenue-os-deploy` default branch;
- its `migration/react-foundation` branch migration directory;
- GitHub path-specific commit history for each exact expected filename;
- connected starter repository `gluetechconclave-cell/kapay-revenue-os` default branch and available branches.

Results:
- `migration/react-foundation` contains the same 12 later migration files but none of the eight missing files.
- Exact path-history lookups returned no commits for all eight missing filenames in the canonical repository.
- Starter repository default branch contains `README.md` and `index.html`; it has no `supabase/migrations` directory.
- Starter repository's `audit/supabase-and-app-baseline` branch contains an audit document, not the missing migration SQL.
- No original SQL source was recovered from the connected GitHub repositories.

This does not prove no external backup exists. The original deployment workspace, operator machine, Supabase backup/export, and any other Git remotes still need owner-side inspection.

## Current database catalog

- 30 public application tables and 2 private authorization tables were present in the catalog inventory.
- All 32 application tables have RLS enabled.
- None of those tables has FORCE ROW LEVEL SECURITY enabled.
- The current public table-grant inventory reports 30 tables with SELECT/INSERT/UPDATE/DELETE granted to `authenticated` and `service_role`.
- No current direct table grants to `anon` were found in the inspected public application schema.
- The database contains six private/public authorization helper functions and nine application triggers in the inspected schemas; trigger set is the expected `updated_at` maintenance on selected CRM/delivery tables.
- No Production catalog modifications were made.

RLS being enabled is not, by itself, proof that access is appropriately scoped. The effective access decision also depends on policies, grants, function ownership/security mode, and the role used by each request.

## High-priority finding: broad default privileges for future objects

The current `pg_default_acl` entries for schema `public`, for object creators `postgres` and `supabase_admin`, grant broad default rights to `anon`, `authenticated`, and `service_role`:

- New tables: broad DML and ancillary privileges (including SELECT, INSERT, UPDATE, DELETE, TRUNCATE, REFERENCES, TRIGGER, and MAINTAIN where supported).
- New functions: EXECUTE.
- New sequences: SELECT, UPDATE, USAGE.

Important distinction: these are **default privileges for future objects**, not evidence that `anon` currently has access to the 30 existing application tables. The current table-grant inventory did not show current anon table grants.

Risk: a future migration creating a public table/function/sequence under either owner may inherit grants that are broader than intended. RLS can filter table rows but does not replace least-privilege grants, and it does not protect sequence operations or constrain a function's own security-definer behavior.

### Recommended remediation design (not applied)

1. Establish explicit default-privilege policy per object owner and schema.
2. Revoke broad default grants from `anon` for new public tables, sequences, and functions unless a specific public capability requires them.
3. Grant `authenticated` only the minimum required object privileges; retain row-level enforcement separately.
4. Grant `service_role` only required server-side privileges, with function execution restricted to intended roles.
5. Apply equivalent rules for both `postgres` and `supabase_admin` creators; otherwise future migrations may behave differently depending on execution owner.
6. Add a CI catalog contract that creates representative objects under each supported owner in an isolated database and asserts the resulting grants.
7. Do not change existing object ACLs as part of a default-privilege-only remediation unless a separate audited inventory and approval authorizes it.

## CRM policy finding reconfirmed

- `public.accounts` and `public.contacts` SELECT policies permit any authenticated identity (`auth.uid() IS NOT NULL`) to read all rows.
- Both tables lack `workspace_id` and `direction_id` columns.
- `contacts` contains personal contact data: email, phone, job title, and free-text notes.
- `accounts` contains free-text notes.
- Their INSERT/UPDATE policies use the broad `private.can_edit_any_direction()` helper rather than a workspace membership predicate.
- Delete is admin-only.

This is a real current authorization-scope gap relative to tenant-isolated CRM. Do not assume the frontend's active-workspace gate is a database security boundary. The previously drafted workspace ownership and separate contact-PII model remain necessary before multi-tenant onboarding.

## Current migration and branch state

- Production migration ledger: 20 entries.
- Canonical repository: 13 migration SQL files, 12 matching Production ledger entries, 8 missing applied sources, and one repository-only unapplied workspace migration.
- Supabase development branch `main`: `MIGRATIONS_FAILED`, `with_data=false`; preview project reports `ACTIVE_HEALTHY`.
- No reset, rebase, migration application, or branch operation was attempted.

## Release gates

NO-GO for:
- applying new tenant migrations;
- enabling public multi-tenant CRM onboarding;
- Rewardful provider onboarding and automatic refund processing;
- Production schema/policy/default-privilege changes.

Next safe actions:
1. Obtain/recover original migration sources or formally approve a new baseline/reconciliation strategy.
2. Prepare a reviewed default-privilege hardening migration and isolated grant contract.
3. Finish tenant CRM and PII RLS migration integration tests.
4. Reconcile the current CRM access model with the approved workspace membership model.
5. Execute all changes only in an approved isolated staging environment first, with cost and impact disclosed.

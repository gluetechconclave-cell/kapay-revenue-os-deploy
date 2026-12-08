# G12 — workspace migration package and staging release gates

**Status:** package prepared for isolated validation. No migration applied to Supabase.  
**Branch:** `feature/tenant-data-mapping` · **PR:** #11 (Draft, open, unmerged)

## What already existed and was reused

This stage does not duplicate the earlier identity work. It reuses:
- `docs/sql/WORKSPACE-IDENTITY-CORE-DRAFT.sql` — workspace, private membership, direction access, authorization helpers and additive signup trigger.
- `tests/workspace-identity-core-contract.sql` — exact draft tested in disposable PostgreSQL.
- `docs/sql/CRM-TENANT-ADDITIVE-DRAFT.sql`, `docs/sql/CRM-TENANT-RLS-DRAFT.sql` — CRM ownership and restrictive policy drafts.
- `docs/sql/WORKSPACE-AUDIT-EVENTS-DRAFT.sql` — redacted workspace audit read model.
- G10/G11 legacy mapping and governance contracts.

The current identity draft deliberately stays outside `supabase/migrations/`. It does not add tenant columns to business tables or replace existing operational policies.

## New G12 artifacts

1. `docs/sql/WORKSPACE-IDENTITY-PREFLIGHT-READONLY-G12.sql` — metadata-only baseline check. It confirms whether identity objects already exist, checks the existing Auth profile trigger/function, and counts existing public workspace columns. It does not inspect personal row contents or modify data.
2. `docs/sql/WORKSPACE-IDENTITY-ROLLBACK-DRAFT-G12.sql` — guarded rollback for an empty disposable staging environment only. It aborts if identity objects are partial/missing, if any workspace rows exist, or if downstream public tables already have workspace columns. It preserves `on_auth_user_created`, `public.handle_new_user()` and the existing `private` schema.
3. `tests/workspace-migration-release-g12-contract.sql` — executes the exact identity draft twice in disposable PostgreSQL, asserts stable table/policy/trigger counts, and verifies the original profile trigger and new workspace provisioning both work.

## Release sequence (do not reorder)

| Gate | Action | Pass condition |
|---|---|---|
| G12.1 | Run read-only preflight against target staging | Expected existing profile trigger; no partial identity objects |
| G12.2 | Apply identity core in disposable staging | Tables, helpers, RLS and additive signup trigger present |
| G12.3 | Re-run migration/replay check | No duplicate tables, policies or triggers |
| G12.4 | Two-user RLS tests | Member sees only assigned workspace; non-member/invited/suspended denied |
| G12.5 | CRM additive ownership | Every row mapped; no NULL workspace IDs; composite FKs validate |
| G12.6 | Dual-policy test | Existing direction policies remain an additional gate; no broader access |
| G12.7 | Signup/demo compatibility | Existing profile trigger remains; demo assignment is workspace-scoped and best-effort |
| G12.8 | Restore/rollback rehearsal | Empty staging rollback succeeds; populated staging rollback safely aborts |
| G12.9 | Security/performance advisors | No new critical/high issues; all warnings triaged |
| G12.10 | Owner review | Explicit approval before any Production DDL, backfill, RLS cutover or deploy |

## Required staging sequence

1. Take a staging snapshot and record the migration version.
2. Run the read-only preflight. If any identity table exists, stop and reconcile; do not assume a partial installation is safe.
3. Apply the identity core draft only in the isolated staging database.
4. Run identity, signup, relational, legacy governance and webhook contracts.
5. Apply CRM additive draft, backfill only explicitly approved mappings, then validate all composite FKs.
6. Apply restrictive tenant RLS only after the backfill is complete and tested. Keep legacy permissive policies as an additional gate until parity is proven.
7. Reconcile application CRUD, analytics, tracking and finance reads.
8. Run Supabase advisors and backup/restore rehearsal.
9. Request explicit owner approval before Production changes.

## Rollback boundaries

- The G12 rollback SQL is not a universal down migration. It is permitted only in a disposable database with empty identity tables and no dependent tenant columns.
- Once memberships, direction settings, tenant columns, audit records or application dependencies exist, rollback requires a separately designed forward-repair/data-preservation plan.
- Never drop or replace the existing profile trigger/function as part of workspace rollback.
- Do not remove legacy policies until an approved cutover plan proves the new policies preserve or narrow access.

## Current blockers

- Existing Supabase development branch is migration-failed and is not a valid staging target.
- A new Supabase development branch incurs cost; no new paid branch has been created.
- Production identity tables and workspace columns are not installed.
- No two-user real Supabase staging test has been run.
- The global-admin legacy bypass and broad CRM policies remain in Production; public self-service onboarding remains blocked until real tenant RLS cutover is validated.

## Security notes

- Workspace identity is derived from `auth.uid()` and private membership rows, never from client metadata or a client-selected workspace ID alone.
- Security-definer functions use an empty search path and schema-qualified references; browser execution is explicitly revoked from privileged provisioning helpers.
- Public membership discovery returns only the caller's active memberships; the private membership table is not directly granted to browser roles.
- RLS and SQL grants are separate controls. Each exposed table needs least-privilege grants plus operation-specific policies.
- Supabase's current guidance recommends separate policies per operation and tests for allow/deny cases. See the official [RLS guide](https://supabase.com/docs/guides/database/postgres/row-level-security) and [database functions guide](https://supabase.com/docs/guides/database/functions).

## Completion status

- Package and CI contract: prepared.
- Disposable PostgreSQL replay test: pending CI result.
- Real isolated Supabase staging: blocked by current environment/cost constraint.
- Production migration: not performed and not authorized.

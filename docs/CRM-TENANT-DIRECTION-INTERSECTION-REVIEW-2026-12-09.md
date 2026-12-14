# CRM workspace × direction intersection review — 2026-12-09

## Scope
Read-only review of the current Production catalog and policy definitions, plus review-only SQL and ephemeral PostgreSQL contract changes on PR #21. No Production schema, data, grants, RLS, Auth, function, or deployment changes were made.

## Production facts rechecked
- `public.accounts` currently has `id`, `created_by`, company attributes and free-text `notes`; it has no `workspace_id`.
- `public.contacts` currently has `account_id`, `created_by`, `email`, `phone`, `job_title`, and free-text `notes`; it has no `workspace_id`.
- `accounts_read_authenticated` and `contacts_read_authenticated` are permissive SELECT policies for authenticated users using only `auth.uid() IS NOT NULL`.
- Their legacy INSERT/UPDATE policies use `private.can_edit_any_direction()`, which accepts any direction_manager/specialist role without checking the row's `direction_id`.
- The existing direction helpers are row-specific: `private.has_direction_access(direction_id)` checks membership in that direction (or platform admin); `private.can_edit_direction(direction_id)` checks direction membership plus manager/specialist role (or platform admin).
- Direction-scoped tables such as `offers`, `touchpoints`, and `delivery_projects` already use row-specific direction helpers in their legacy policies.

## Material gap found
The earlier CRM tenant RLS review draft added restrictive workspace predicates, but for `accounts` and `contacts` it did not independently intersect direction membership. Because their live legacy SELECT policy is global authenticated access and their legacy writes use `can_edit_any_direction()`, retaining those permissive policies does not itself enforce direction membership.

That left a user who was an active workspace member but not assigned to the row's direction potentially able to see or mutate CRM rows within that workspace. Conversely, direction membership alone must not grant access without workspace membership.

## Draft correction on PR #21
`docs/sql/CRM-TENANT-RLS-DRAFT.sql` now adds restrictive, row-specific direction gates for `accounts` and `contacts`:
- SELECT: workspace membership AND contact-PII role (for contacts) AND `has_direction_access(direction_id)`.
- INSERT/UPDATE: workspace writer AND `can_edit_direction(direction_id)`.
- Existing legacy DELETE behavior remains an additional gate: accounts/contacts remain platform-admin-only for DELETE.
- Other CRM operational tables retain their existing direction policies, intersected with workspace gates.

## Regression test changes
`tests/crm-tenant-migration-integration-contract.sql` now adds two negative cases:
1. Workspace membership without direction membership does not grant CRM read/write.
2. Direction membership without workspace membership does not grant CRM read/write.

The existing owner-with-both-gates case remains. The test executes the review drafts in an ephemeral PostgreSQL 17 CI database only.

## Remaining blockers / release gates
1. Production still has no workspace columns on CRM tables and still has global authenticated SELECT policies. Multi-user CRM remains NO-GO until a separately approved migration is safely staged and verified.
2. `accounts.notes` remains in the general account row. The private-notes draft copies it non-destructively but intentionally does not clear the source column; the broad account SELECT surface therefore remains sensitive until a separately approved cutover removes that exposure (or a proven column/view access design is applied).
3. The Supabase development branch remains `MIGRATIONS_FAILED` due to migration provenance mismatch. No reset/rebase or migration replay is authorized.
4. The new CI run for the corrected HEAD must complete successfully before treating the direction-intersection contract as verified.

## Safety
All changes in this review are documentation and test/review-draft source changes on the existing Draft PR. No production operations were performed.

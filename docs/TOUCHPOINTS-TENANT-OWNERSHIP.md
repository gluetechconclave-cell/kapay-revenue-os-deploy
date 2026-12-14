# Touchpoints tenant ownership contract

**Status:** review draft only. No Production changes.  
**Live table:** `public.touchpoints`.

## Live schema facts (read-only audit)

- Columns: `id`, `direction_id`, `account_id`, `contact_id`, `channel`, `source`, `campaign`, `external_ref`, `occurred_at`, `created_at`.
- No `created_by` or `owner_id`; ownership cannot be inferred from a creator field.
- Foreign keys: `account_id -> accounts.id`, `contact_id -> contacts.id`, `direction_id -> directions.id`.
- Existing RLS policies: SELECT via `private.has_direction_access(direction_id)`; INSERT/UPDATE/DELETE via `private.can_edit_direction(direction_id)`.
- Aggregate-only audit: 3 rows; all 3 have account and contact parents; no parentless rows; no orphan account/contact links; all 3 contact.account_id values agree with touchpoints.account_id.
- Accounts and contacts have no `direction_id`; do not infer their workspace from direction membership.

## Ownership rule

Workspace is derived from the linked CRM parent(s), not from browser input or `direction_id`:
1. At least one of account_id/contact_id must be present.
2. Each referenced parent must already have a non-NULL workspace_id.
3. If both parents are present, they must belong to the same workspace.
4. A BEFORE INSERT/UPDATE trigger overwrites any browser-supplied workspace_id with the derived value.
5. The derived workspace must have an explicitly enabled row in `workspace_direction_access` for the touchpoint's supplied `direction_id`; a CRM parent does not itself grant access to that operational module.
6. Composite FKs enforce same-workspace parent references after migration; the preflight must pass before NOT NULL and FK validation.

The trigger reads only parent IDs and workspace IDs, exposes no parent data, and cannot be invoked directly by browser roles.

## Access model

- New restrictive workspace policies require active membership for SELECT and owner/admin/manager/operator for writes.
- The same policies also require an enabled `workspace_direction_access(workspace_id, direction_id)` association. This is a module entitlement, not a replacement for workspace membership.
- The trigger checks the association on insert and on changes to parent IDs, workspace_id or direction_id.
- Existing direction-based permissive policies remain in place and intersect with workspace policies. A workspace role cannot bypass direction-level authorization.
- FORCE RLS is included in the review draft; verify privileged server paths and trigger ownership in a Supabase-compatible staging environment first.
- No grants are added.

## Files

- `docs/sql/TOUCHPOINTS-TENANT-ADDITIVE-DRAFT.sql`
- `docs/sql/TOUCHPOINTS-TENANT-POST-MIGRATION-PREFLIGHT-READONLY.sql`
- `tests/touchpoints-tenant-ownership-contract.sql` exercises a disposable model of the trigger contract: parent-derived workspace, forged workspace_id override, mixed-parent rejection, disabled direction rejection, parentless rejection and direction-change revalidation.
- The test is a focused contract harness, not proof that the complete draft has been applied successfully to a Supabase-compatible schema. The full draft still requires isolated integration testing.

## Cutover gates

- [ ] Apply identity + CRM + touchpoints drafts only in disposable/staging.
- [ ] Explicitly map every existing touchpoint from verified parent workspace; do not use direction_id as owner.
- [ ] All null, parentless, orphan and parent-workspace mismatch counts must be zero.
- [ ] Validate composite FKs and CHECK constraint; set workspace_id NOT NULL.
- [ ] Verify FORCE RLS with the real authenticated role and privileged trigger owner.
- [ ] Confirm no client path inserts parentless touchpoints.
- [ ] Only then request approval for Production migration and feature flags.

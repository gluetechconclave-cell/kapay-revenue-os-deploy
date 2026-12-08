# G60 — CRM account/contact isolation design review

**Status:** read-only schema and source review completed; candidate access models and acceptance matrix documented. No live RLS policy or schema was changed. No two-user API test was possible because there is no verified isolated staging environment.

## Environment and release boundary

- Existing Supabase project `oliyosohbvroweyywzhf` is `ACTIVE_HEALTHY`, PostgreSQL 17.12.
- Its only development branch, `main`, remains `MIGRATIONS_FAILED`; its preview status is not accepted as proof of a controlled staging database.
- PR #11 remains Draft/open/unmerged. The current feature branch is `feature/tenant-data-mapping`.
- No production deploy, database DDL/DML, Auth setting, Cloudflare setting, secret, payment, external communication or paid resource was changed.

## Confirmed schema and relationship facts

- `accounts` has `id,name,website,industry,company_size,country,city,notes,status,created_by,created_at,updated_at`. It has neither `direction_id` nor `workspace_id`; `created_by` is nullable.
- `contacts` has `id,account_id,full_name,email,phone,job_title,notes,created_by,created_at,updated_at`. It also has neither `direction_id` nor `workspace_id`; `created_by` is nullable.
- `contacts.account_id` references `accounts.id`.
- Direction-scoped business records reference these shared entities: leads and opportunities reference accounts and contacts; activities and touchpoints reference accounts and contacts; tasks reference accounts; delivery projects require an account and direction.
- Direction-scoped records have their own `direction_id`. A single account/contact may therefore be referenced from records belonging to more than one direction. The current schema does not record an explicit mapping that proves which directions are entitled to see each account/contact.
- `accounts` and `contacts` have SELECT policies based only on `auth.uid() IS NOT NULL`. Their INSERT/UPDATE staff policies use broad direction-role helper `private.can_edit_any_direction()`; DELETE is admin-only. This is not a coherent per-record ownership or tenant boundary.
- `directions` contains only catalog-style fields: `id,code,name,description,is_active,sort_order,created_at,updated_at`. Its SELECT policy is `true` for authenticated users; insert/update/delete are admin-only. No sensitive per-user fields were found in this table definition.
- The React CRM hooks query accounts and contacts globally in the legacy mode. When workspace context is enabled they add `workspace_id = activeWorkspace` and attach workspace_id on inserts, but the live schema inspected here does not contain that column. WorkspaceProvider currently deliberately gates business modules while tenant data readiness is false. Do not turn on tenant-data feature flags against this schema.
- Account/contact forms do not let a user choose directions or workspace ownership. The UI's current design therefore does not define sharing semantics.

## Candidate policy models — decision required

### A. Owner-only
- Accounts visible/editable only by their creator; contacts visible/editable by their creator, with parent-account visibility checked as an additional condition.
- Advantages: simplest isolation boundary and easiest negative tests.
- Risks: nullable historical `created_by` rows need an explicit quarantine/backfill decision; legitimate cross-direction collaboration breaks; account and contact ownership can diverge unless enforced.
- Do not silently assign historical null owners to the current operator.

### B. Direction-shared
- Add explicit many-to-many access mappings for accounts and contacts to directions (or a single normalized entity-access relation with typed entity IDs, if integrity can be guaranteed).
- SELECT requires `private.has_direction_access(direction_id)` for at least one linked direction; writes require `private.can_edit_direction(direction_id)` for an explicitly selected direction.
- Contacts must not be exposed through an account link unless the caller is entitled to the contact itself; child lead/opportunity/activity/touchpoint direction references must be consistent with the entity-direction mapping.
- Advantages: aligns with current direction-scoped CRM model and supports intentional cross-direction reuse.
- Risks: mapping lifecycle, uniqueness, cleanup, and composite relationship integrity need design; current UI does not capture mappings.

### C. Workspace-shared
- Add `workspace_id` to accounts and contacts, require active workspace membership for all reads/writes, and enforce that contact.account_id points to an account in the same workspace.
- Child direction records must be linked only to an account/contact in the same workspace as the direction's owning workspace.
- Advantages: aligns with the intended hybrid client/workspace architecture and existing workspace UI contracts.
- Risks: workspace foundation is not present in the live schema; migrations and workspace membership must be verified first; cannot be safely enabled as a frontend-only filter.

**Recommendation for architecture, not an applied choice:** workspace-shared is the best long-term target for a multi-tenant product, while direction-sharing may be required as a within-workspace access layer. A likely mature model is workspace ownership plus explicit direction-level access. This is not approved as the final business rule and must not be migrated until the owner confirms the sharing semantics.

## Private helper review

- `private.is_admin()`, `has_direction_access(uuid)`, `can_edit_direction(uuid)`, and `can_edit_any_direction()` are SECURITY DEFINER, STABLE, use empty `search_path`, and qualify referenced objects.
- They derive the actor from `auth.uid()`; EXECUTE is available to authenticated but not anon.
- `private.direction_memberships` and `private.user_roles` have RLS enabled, FORCE RLS disabled, and no direct table privileges for anon/authenticated in the inspected grants. This matches the current helper-mediated access design.
- Because these helpers are SECURITY DEFINER, future edits must preserve strict owner, search_path, EXECUTE grants and identity checks; do not grant direct table access as a shortcut.

## Direction catalog exposure

The current `directions` table definition contains catalog metadata only, and the UI only needs `id,code,name`. G60 narrows the React query to those three fields. Authenticated read-all remains a documented product decision for the catalog, not a tenant-data authorization pattern.

## Required next gates

1. Owner selects A, B, or C (or explicitly approves a hybrid workspace + direction model).
2. Design a backfill/quarantine rule for nullable `created_by` and any unowned historical entities.
3. Produce one migration plan with integrity constraints and restrictive SELECT/INSERT/UPDATE/DELETE policies.
4. Add tests for same-owner, different-owner, same-direction member, other-direction member, same-workspace member, cross-workspace user, admin, anon, null owner, and cross-linked child rows.
5. Run tests with two real authenticated identities against a disposable Supabase-compatible staging project before enabling tenant feature flags.
6. Resolve the failed development branch migration state without resetting or reapplying migrations blindly.

## G60 change log

- Added this access-model assessment.
- Added a review-only SQL design sketch and an acceptance matrix.
- Narrowed the React directions query to `id,code,name`; no business authorization behavior changed.
- No live database, RLS policy, auth configuration, deployment or paid resource changed.

## Verification evidence

- Re-fetched all four changed files from the feature branch after commit; all are present and readable.
- Direction catalog query now selects only `id,code,name`; existing active filter and sort order are unchanged.
- GitHub Actions lookup for the latest G60 code commit (`8d74c1112e90da472245a736be088a9a50bda46d`) returned zero PR workflow runs. No automated test pass is claimed.
- PR #11 remains open and Draft, with head `8d74c1112e90da472245a736be088a9a50bda46d`, base `feature/global-compliance-controls`; it is not merged.

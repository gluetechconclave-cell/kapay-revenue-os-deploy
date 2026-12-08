# G59 — RLS / IDOR isolation assessment

**Status:** read-only Supabase catalog audit completed; regression audit SQL committed. Two-user authenticated API tests are blocked because no verified staging database with controlled test identities is available. No policies or data were changed.

## Environment

- Existing Supabase project: `kapay-revenue-os` (`oliyosohbvroweyywzhf`), region `ap-southeast-1`.
- Primary project status: `ACTIVE_HEALTHY`.
- Supabase development branch inventory: one branch named `main`, with `MIGRATIONS_FAILED`; preview project status is `ACTIVE_HEALTHY`. This is not accepted as a verified staging environment.
- Schema inventory reports zero rows for inspected public tables. This means there are no current records on which to prove cross-user row isolation.
- No second user/test credentials were provisioned or used.

## Confirmed findings

### High priority: broad CRM reads

Catalog policy inspection found:

- `public.accounts` policy `accounts_read_authenticated` for SELECT uses only `auth.uid() IS NOT NULL`.
- `public.contacts` policy `contacts_read_authenticated` for SELECT uses only `auth.uid() IS NOT NULL`.

**Impact:** any authenticated user can satisfy these SELECT predicates and read every row in those tables once records exist. This is not tenant isolation and is an IDOR/BOLA exposure risk. Current inspected table row counts are zero, so no existing business rows were exposed in this audit. The policy weakness itself is confirmed.

**Required remediation decision:** define the intended account/contact sharing model first. These tables have no `direction_id`; accounts and contacts are related to direction-scoped records through foreign keys and `created_by` is nullable. Do not blindly replace the policies with `created_by = auth.uid()`, because that may break legitimate cross-direction sharing. The owner must decide whether records are owner-only, direction-shared, or workspace-shared, then implement a policy consistent with that model. Keep this as a release blocker until corrected and tested.

### Direction-scoped CRM/operations tables

SELECT policies for `leads`, `opportunities`, `activities`, `tasks`, `delivery_projects`, and `touchpoints` call `private.has_direction_access(direction_id)`. Their write policies call `private.can_edit_direction(direction_id)`. UPDATE policies inspected include matching `USING` and `WITH CHECK` expressions.

This is a direction-level authorization model, not workspace/tenant isolation. It does not satisfy the hybrid multi-tenant architecture by itself.

### Personal financial tables

- `user_financial_profiles`: owner predicate `auth.uid() = user_id` for ALL, with matching WITH CHECK.
- `user_financial_instruments`: owner predicate plus parent profile ownership in WITH CHECK.
- `user_tax_scenarios`: owner predicate `auth.uid() = user_id` for ALL, with matching WITH CHECK.
- `user_affiliate_payout_profiles`: owner predicate plus linked financial instrument ownership in WITH CHECK.

These policy definitions are structurally owner-scoped. They are not yet proven by two-user API tests.

### Private helper functions

The four inspected helpers (`is_admin`, `has_direction_access`, `can_edit_direction`, `can_edit_any_direction`) are SECURITY DEFINER, use an empty search_path and schema-qualified references, and are executable by authenticated but not anon. Their bodies derive identity from `auth.uid()` and role/membership tables. No anon-executable helper was found in this set.

The `private.direction_memberships` and `private.user_roles` tables have RLS enabled but no direct policies. They are intended to be accessed through privileged helper functions; verify grants and function paths remain tightly scoped in subsequent review.

## Supabase security advisory

The security advisor reports **Leaked Password Protection Disabled**. Enabling it changes Auth security configuration and requires owner approval; it was not changed.

## Test assets

- `tests/rls-policy-audit-g59.sql`: read-only catalog checks for missing RLS, broad authenticated SELECT policies, UPDATE policies missing WITH CHECK, and anon-executable SECURITY DEFINER functions.
- This SQL checks policy metadata only. It does not simulate two authenticated users and does not read application rows.

## Acceptance matrix still required

| Scenario | Expected result | Status |
|---|---|---|
| User A reads own financial profile | Allowed | Not API-tested |
| User B reads User A financial profile by ID | Denied / zero rows | Not API-tested |
| User B updates User A profile by ID | Denied / zero rows | Not API-tested |
| User B inserts instrument referencing User A profile | Rejected | Not API-tested |
| User B reads User A payout profile | Denied / zero rows | Not API-tested |
| Authenticated non-member reads direction-scoped lead/task | Denied / zero rows | Not API-tested |
| Authenticated user reads accounts/contacts | Current policy permits any authenticated user | Confirmed policy weakness |
| Anonymous caller executes private authorization helpers | Denied | Catalog grant check passed for inspected helpers |

## Next steps

1. Resolve account/contact access semantics and prepare a policy migration for review; do not apply it to the live database without explicit approval.
2. Obtain a healthy, isolated staging environment and two disposable authenticated test users.
3. Run direct PostgREST SELECT/UPDATE/INSERT tests with User A and User B, including foreign-key ID substitution.
4. Repeat the same tests for each of the five configured directions once their actual names and memberships are known.
5. Resolve the leaked-password-protection advisory with explicit owner approval.
6. Only after passing tests, revisit tenant/workspace migration and release gates.

## Change boundary

Read-only catalog queries only. No DDL/DML, Auth settings, secrets, Cloudflare, deployment, Production policy, or paid resource changes. Existing PR remains Draft and unmerged.

# CRM dependency and authorization topology audit — 2026-12-08

## Scope and safety

Read-only inspection of existing Supabase Production project `oliyosohbvroweyywzhf` and its schema metadata. No data, schema, policies, functions, Auth settings, secrets or Cloudflare resources were changed.

This report supplements:
- `docs/PRODUCTION-DATA-ACCESS-AND-AFFILIATE-INGRESS-AUDIT-2026-12-08.md`
- `docs/CRM-ACCESS-MATRIX-AND-RLS-REMEDIATION-DESIGN-2026-12-08.md`

## Executive finding

The live Production schema does **not** contain a public workspace/tenant table or public workspace membership table. The existing authorization model is direction-based:

- `public.directions` contains 6 direction rows.
- `private.direction_memberships` contains 5 membership rows and keys users to directions.
- `private.user_roles` contains 1 role row.
- `private.has_direction_access(direction_id)` grants access to an admin or a user with a matching direction membership.
- `private.can_edit_direction(direction_id)` grants edit access to an admin or a direction member whose role is `direction_manager` or `specialist`.
- `private.can_edit_any_direction()` grants broad CRM insert/update permission to an admin or any user with one of those staff roles, without binding the check to a particular CRM row's direction.

This means the CRM remediation should **reuse the established direction membership and role model**, not introduce a second user-role system. A future workspace abstraction can be layered later, but the current Production schema does not establish a workspace boundary to reuse.

## Existing public schema inventory

The current public schema has 30 base tables:

`accounts`, `activities`, `affiliate_advertisers`, `affiliate_applications`, `affiliate_campaigns`, `affiliate_clicks`, `affiliate_commissions`, `affiliate_content`, `affiliate_conversions`, `affiliate_expenses`, `affiliate_networks`, `affiliate_offers`, `affiliate_payout_routes`, `affiliate_payouts`, `affiliate_programs`, `affiliate_tracking_links`, `audit_log`, `contacts`, `delivery_projects`, `directions`, `leads`, `offers`, `opportunities`, `profiles`, `tasks`, `touchpoints`, `user_affiliate_payout_profiles`, `user_financial_instruments`, `user_financial_profiles`, `user_tax_scenarios`.

No public table with a workspace/tenant naming pattern was present in the base-table inventory.

## CRM dependency graph

Existing foreign keys link CRM records into direction-scoped operational entities:

- `contacts.account_id → accounts.id`
- `leads.account_id → accounts.id`
- `leads.contact_id → contacts.id`
- `opportunities.account_id → accounts.id`
- `opportunities.contact_id → contacts.id`
- `activities.account_id → accounts.id`
- `activities.contact_id → contacts.id`
- `tasks.account_id → accounts.id`
- `touchpoints.account_id → accounts.id`
- `touchpoints.contact_id → contacts.id`
- `delivery_projects.account_id → accounts.id`

The operational tables `leads`, `opportunities`, `activities`, `tasks`, `touchpoints`, and `delivery_projects` carry non-null `direction_id` fields and have direction-scoped RLS policies. The parent `accounts` and `contacts` rows do not carry a direction identifier. Thus the parent CRM records currently lack the scope key used by their dependent records' authorization policies.

Read-only row-count snapshot:
- directions: 6
- accounts: 3
- contacts: 3 (all currently linked to an account)
- leads: 3
- opportunities: 3
- activities: 3
- touchpoints: 3
- delivery_projects: 3
- the account-to-direction operational reference query returned 3 distinct linked accounts across 3 directions (15 relationship rows across the selected CRM references).

Counts are only a snapshot and do not establish future cardinality or desired sharing semantics.

## Existing policy mismatch

- `accounts_read_authenticated` and `contacts_read_authenticated` both use only `auth.uid() IS NOT NULL`.
- `accounts_insert_staff`, `accounts_update_staff`, `contacts_insert_staff`, and `contacts_update_staff` use `private.can_edit_any_direction()`. This is broader than a row-specific direction check.
- CRM-dependent operational tables use direction-specific predicates such as `private.has_direction_access(row.direction_id)` for SELECT and `private.can_edit_direction(row.direction_id)` for writes.
- The four inspected private authorization helpers are not executable by `anon`; `authenticated` has EXECUTE. Their definitions are SECURITY DEFINER, STABLE and set an empty search_path.

## Revised architecture recommendation

Do not immediately add `workspace_id` to existing CRM tables: there is no corresponding production workspace registry or membership model. Do not duplicate `user_roles` or `direction_memberships`.

Preferred incremental design for the current single-organization, multi-direction deployment:

1. Preserve canonical company records in `accounts`.
2. Add an explicit direction association layer for CRM visibility, for example a reviewed `crm_account_directions(account_id, direction_id, created_by, created_at)` relation.
3. Add explicit contact-to-direction grants, for example `crm_contact_directions(contact_id, direction_id, created_by, created_at)`, unless product owners intentionally choose to make every contact visible whenever its parent account is shared with a direction.
4. Enforce SELECT through `private.has_direction_access(direction_id)` on the association rows. Enforce writes through `private.can_edit_direction(direction_id)`.
5. Do not use `can_edit_any_direction()` for row-specific updates once association rows exist.
6. Treat account company-directory fields and account internal notes/status as different data classes. If account notes/status are direction-specific, move them to a direction association table rather than exposing them with shared company metadata.
7. Treat contact email, phone and notes as protected PII. A contact may be explicitly shared across multiple directions, but each grant must be represented and audited.
8. Require all dependent record writes to validate that the selected account/contact is associated with the same direction as the dependent row. A foreign key alone does not prove authorization or same-direction consistency.
9. Add composite uniqueness and foreign-key constraints after checking all existing data and application write paths. Do not infer grants from every existing foreign key without an approved legacy-sharing rule.
10. If multi-tenant customer workspaces become a real product requirement, add a first-class workspace registry and workspace memberships as a separate future migration; direction membership alone is not a substitute for tenant isolation.

## Migration design gates

- [ ] Inspect all app reads/writes, server functions, SQL views/RPCs, exports and search paths consuming account/contact IDs.
- [ ] Inventory existing account/contact references by direction and identify any record linked from multiple directions.
- [ ] Decide whether contacts inherit account sharing or require explicit direction grants.
- [ ] Decide whether company metadata is globally shared inside the organization or explicitly granted per direction.
- [ ] Decide how account notes/status are scoped.
- [ ] Design backfill rules from existing dependent records. Ambiguous and cross-direction cases must be surfaced for review, not auto-granted.
- [ ] Build feature-only migration and rollback strategy.
- [ ] Add multi-user tests for direction A/B isolation, explicit cross-direction sharing, admin access, creator provenance, same-direction foreign references and attempted privilege escalation.
- [ ] Validate in disposable PostgreSQL CI and isolated Supabase Preview after the failed branch is diagnosed.
- [ ] Obtain explicit approval before any Production DDL or policy change.

## Release decision

**NO-GO for multi-user CRM PII access** until broad authenticated SELECT policies are replaced by explicit direction-aware access and the association/backfill contract passes multi-user tests. The next implementation step is the application dependency inventory and approved sharing semantics, not a blind schema migration.

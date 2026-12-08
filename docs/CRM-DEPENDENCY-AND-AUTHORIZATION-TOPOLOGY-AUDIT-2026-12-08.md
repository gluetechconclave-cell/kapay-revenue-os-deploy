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

The earlier direction-first-only proposal is superseded for the current product architecture. The repository already contains a workspace-first application access map and additive SQL review drafts. The live database still has no workspace registry, so these are target artifacts, not proof of deployed tenant isolation.

Use two complementary authorization dimensions:

1. **Workspace = tenant boundary.** `accounts`, `contacts`, sales, operations and tenant-owned monetization records belong to exactly one workspace. Workspace membership and role determine which tenant rows a user can see or modify.
2. **Direction = module/operational boundary.** Preserve `private.direction_memberships`, `private.user_roles`, `private.has_direction_access(direction_id)`, `private.can_edit_direction(direction_id)` and `private.is_admin()` as the existing authorization layer for direction-scoped operational rows during transition. Workspace and direction gates must intersect.
3. **Module enablement** is represented separately by `workspace_direction_access`; it determines whether a workspace has a module, not who can access a CRM row by itself.
4. Do not create `crm_account_directions` / `crm_contact_directions` as an alternative ownership system for the workspace-owned CRM model. Do not infer workspace from `direction_id`.
5. `touchpoints` has no creator/owner; derive workspace only from verified account/contact parents, reject mixed/missing parents, and overwrite client-supplied workspace IDs.
6. `offers` and `delivery_projects.offer_id` require a same-direction/workspace ownership contract. The current single-column offer FK proves only that the offer exists.
7. Contacts contain PII. Define a field/data-class role matrix before enabling broad workspace-member SELECT. Analysts should not automatically gain access to phone, email or notes solely from being workspace members.
8. Keep personal finance/tax/payment records user-scoped. Keep legacy affiliate data restricted until owner/provenance and copy semantics are reviewed.

The current React branch has workspace-aware CRM hooks, query keys and cache invalidation, but the live schema has no `workspace_id`. The UI must remain gated. Existing SQL drafts remain outside `supabase/migrations/` and must be validated only in a disposable environment before any Production approval.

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

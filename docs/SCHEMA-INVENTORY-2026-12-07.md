# Supabase schema inventory — 2026-12-07

**Project:** KAPAY Revenue OS existing Supabase project  
**Inspection mode:** read-only metadata, policy and aggregate row-count queries  
**Purpose:** baseline for tenant/workspace migration and privacy review  
**No personal record values or credentials are included.**

## 1. Inventory summary

| Metric | Observed |
|---|---:|
| Public base tables | 30 |
| Public base tables with RLS enabled | 30 |
| Public base tables with FORCE RLS | 0 |
| Public RLS policies | 101 |
| Public foreign keys | 87 |
| Public indexes | 123 |
| Public triggers | 9 |
| Public views/materialized views | 0 |
| Private tables | 2 |
| Demo-named public tables | 0 |

All 30 public base tables currently have RLS enabled. RLS enabled is not equivalent to tenant isolation: policy predicates still determine which rows each user can see and change.

## 2. Current data and authorization model

- Private authorization tables: `direction_memberships` and `user_roles`.
- Aggregate counts at inspection: 5 direction memberships, 1 profile, 1 user role.
- Most CRM, operations and affiliate tables use direction-based policies via private helper functions.
- The existing auth trigger `on_auth_user_created` calls `public.handle_new_user()`. That function inserts a profile using the new auth user ID and optional `raw_user_meta_data.full_name`; it does not provision a workspace.
- The private helper functions observed (`is_admin`, `has_direction_access`, `can_edit_direction`, `can_edit_any_direction`) are SECURITY DEFINER, use an empty search_path and check `auth.uid()` against private membership/role rows. Review grants and ownership as part of the tenant migration; do not replace them casually.
- Private `direction_memberships` and `user_roles` both have RLS enabled and no direct policies. The security advisor reports these as informational. They are currently accessed by private helper functions.

## 3. Ownership-column map (structural, not a verified owner map)

The current schema has no `workspace_id` column in the public tables.

| Ownership pattern | Tables / fields observed | Migration implication |
|---|---|---|
| Direction-scoped | Most operational and affiliate tables have a non-null `direction_id`; access is checked through direction memberships. | Candidate for mapping direction → workspace, but direction may be shared across multiple customers; do not assume one direction equals one tenant. |
| User-owned | `user_financial_profiles.user_id`, `user_financial_instruments.user_id`, `user_tax_scenarios.user_id`, `user_affiliate_payout_profiles.user_id`. | Preserve user ownership and add workspace scope only where a reviewed business requirement exists. |
| User/record owner hints | `leads.owner_id`, `opportunities.owner_id`, `delivery_projects.owner_id`, `affiliate_campaigns.owner_id`, plus nullable `created_by` fields. | Useful evidence for review, not sufficient by itself to assign tenant ownership. Nulls and shared records require explicit handling. |
| Shared CRM candidates | `accounts` has nullable `created_by`; `contacts` has nullable `created_by` and `account_id`, but no `direction_id` or `owner_id`. | Must resolve account/contact collaboration and linked-record ownership before narrowing access or adding workspace constraints. |
| Shared reference | `directions` and reference/lookup entities referenced by affiliate tables. | Keep shared/read-only unless there is a concrete tenant-owned configuration need. |
| Audit | `audit_log.actor_id`, optional `direction_id`. | Future audit model needs workspace association without losing legacy events. |

The CRM graph has cross-table references (accounts → contacts/leads/opportunities/tasks/activities/projects). Tenant-safe backfill must validate the entire graph; it cannot be done by independently filling each table's `created_by` or `owner_id`.

## 4. Confirmed privacy and tenant-isolation risk

The SELECT policies on `public.accounts` and `public.contacts` are named `accounts_read_authenticated` and `contacts_read_authenticated`. Their predicates are equivalent to:

```sql
(SELECT auth.uid()) IS NOT NULL
```

This means any authenticated user can read all rows in those two tables, rather than only records owned by or shared with that user's tenant. The inspection found 3 rows in each table.

**Severity:** high priority for a multi-tenant SaaS launch. This is a confirmed policy design fact, not proof that an unauthorised user has accessed data.

**Do not apply a guessed fix.** The records may be shared business accounts/contacts or legacy data. The `created_by` column alone is not a verified ownership map. First establish whether the intended model is per-user, per-direction, per-workspace or deliberately shared; map every related lead/opportunity/task/activity/project relationship; then prepare a tested transition.

## 5. Relevant aggregate row counts

| Table | Rows observed |
|---|---:|
| accounts | 3 |
| contacts | 3 |
| profiles | 1 |
| direction_memberships | 5 |
| user_roles | 1 |
| affiliate_clicks | 0 |
| affiliate_conversions | 0 |
| affiliate_commissions | 0 |
| affiliate_payouts | 0 |
| user_financial_profiles | 0 |
| user_financial_instruments | 0 |
| user_tax_scenarios | 0 |

These are aggregate counts only, not an export of record contents. Counts can change after the audit timestamp.

## 6. Advisor findings at inspection

### Security
- **WARN:** Supabase Auth leaked-password protection is disabled. Enabling it is a Production Auth configuration change and has not been performed.
- **INFO:** `private.direction_memberships` and `private.user_roles` have RLS enabled but no direct policies. Their current use through private SECURITY DEFINER helpers requires a deliberate security review, not an automatic policy addition.

### Performance
- **INFO:** Two foreign keys on `user_affiliate_payout_profiles` lack covering indexes: `direction_id` and `network_id`.
- **WARN:** `affiliate_payout_routes` has multiple permissive SELECT policies for authenticated users.
- **INFO:** 84 indexes were reported as unused. This is not a deletion instruction: the project has low observed activity, and indexes may be needed for future query paths, FK checks or workload patterns. Use query plans and workload evidence before changing indexes.

## 7. Tenant migration implications

1. Treat `directions` as shared reference/module definitions unless later evidence establishes workspace-owned variants.
2. Map each current direction membership and global role to the new workspace role model.
3. Map all 30 public tables and all 87 foreign keys; identify tenant-owned, user-owned, shared catalog, audit and financial entities.
4. Preserve composite tenant integrity: a lead in workspace A cannot reference a contact/account/opportunity in workspace B.
5. Resolve `accounts` and `contacts` visibility before opening registration to unrelated customers.
6. Keep personal finance profile/instrument/tax tables user-owned unless a reviewed business requirement changes that boundary.
7. Workspace provisioning must coexist with `handle_new_user()`; avoid replacing the existing profile trigger/function.
8. Keep current direction policies in place during additive migration; compare old and new authorization outcomes before cutover.

## 8. Rollout boundary

- This inventory was read-only.
- No SQL DDL, DML, grants, policies, triggers, functions, secrets, Auth settings or Cloudflare resources were changed.
- The account demo snapshot migration from PR #9 is not present in the live schema and remains unapplied.
- No tenant/workspace tables or columns have been added.
- Before any Production hardening, test on a dedicated non-production database with at least two independent accounts and explicit cross-tenant denial tests.
- The inventory is a point-in-time engineering baseline, not a penetration test, legal opinion or compliance certification.

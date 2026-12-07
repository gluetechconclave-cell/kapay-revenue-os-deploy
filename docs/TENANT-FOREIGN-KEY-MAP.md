# Tenant migration — complete public foreign-key map

**Audit date:** 2026-12-07  
**Live source:** Supabase read-only metadata query  
**Scope:** all 87 foreign keys declared in the public schema. Private-schema and Auth-internal relationships are tracked separately in the schema inventory.  
**No row values or identifiers are included.**

## Migration rule

A foreign key is not automatically a tenant boundary. During migration:
- `auth.users` references remain identity relationships; membership checks authorize them.
- `directions` remains a shared module catalogue; never equate direction_id with workspace_id.
- Relationships between two tenant-owned business entities must be constrained to the same workspace, preferably with a composite FK on (workspace_id, referenced_id).
- User-owned finance/tax entities remain user-scoped and need same-user integrity for profile/instrument references.
- Mixed workspace/user edges require explicit design; do not widen personal finance access to all workspace members.
- Existing FKs remain until backfill, duplicate checks and composite-FK validation pass in non-production.

## Current relationship inventory

| # | Source table | Source column(s) | Target table | Target classification | Target migration treatment |
|---:|---|---|---|---|---|
| 1 | `accounts` | `created_by` | `auth.users` | Auth identity | Keep identity FK; validate creator/owner/assignee membership for the row's workspace. |
| 2 | `activities` | `account_id` | `accounts` | Tenant-owned candidate | Use same-workspace composite FK (workspace_id, referenced_id) after verified backfill. |
| 3 | `activities` | `contact_id` | `contacts` | Tenant-owned candidate | Use same-workspace composite FK (workspace_id, referenced_id) after verified backfill. |
| 4 | `activities` | `created_by` | `auth.users` | Auth identity | Keep identity FK; validate creator/owner/assignee membership for the row's workspace. |
| 5 | `activities` | `direction_id` | `directions` | Shared module | Keep ordinary FK to shared catalogue; direction_id is not a tenant key. |
| 6 | `activities` | `opportunity_id` | `opportunities` | Tenant-owned candidate | Use same-workspace composite FK (workspace_id, referenced_id) after verified backfill. |
| 7 | `affiliate_advertisers` | `created_by` | `auth.users` | Auth identity | Keep identity FK; validate creator/owner/assignee membership for the row's workspace. |
| 8 | `affiliate_advertisers` | `direction_id` | `directions` | Shared module | Keep ordinary FK to shared catalogue; direction_id is not a tenant key. |
| 9 | `affiliate_applications` | `created_by` | `auth.users` | Auth identity | Keep identity FK; validate creator/owner/assignee membership for the row's workspace. |
| 10 | `affiliate_applications` | `direction_id` | `directions` | Shared module | Keep ordinary FK to shared catalogue; direction_id is not a tenant key. |
| 11 | `affiliate_applications` | `network_id` | `affiliate_networks` | Tenant-owned candidate | Use same-workspace composite FK (workspace_id, referenced_id) after verified backfill. |
| 12 | `affiliate_applications` | `program_id` | `affiliate_programs` | Tenant-owned candidate | Use same-workspace composite FK (workspace_id, referenced_id) after verified backfill. |
| 13 | `affiliate_campaigns` | `created_by` | `auth.users` | Auth identity | Keep identity FK; validate creator/owner/assignee membership for the row's workspace. |
| 14 | `affiliate_campaigns` | `direction_id` | `directions` | Shared module | Keep ordinary FK to shared catalogue; direction_id is not a tenant key. |
| 15 | `affiliate_campaigns` | `offer_id` | `affiliate_offers` | Tenant-owned candidate | Use same-workspace composite FK (workspace_id, referenced_id) after verified backfill. |
| 16 | `affiliate_campaigns` | `owner_id` | `auth.users` | Auth identity | Keep identity FK; validate creator/owner/assignee membership for the row's workspace. |
| 17 | `affiliate_clicks` | `campaign_id` | `affiliate_campaigns` | Tenant-owned candidate | Use same-workspace composite FK (workspace_id, referenced_id) after verified backfill. |
| 18 | `affiliate_clicks` | `direction_id` | `directions` | Shared module | Keep ordinary FK to shared catalogue; direction_id is not a tenant key. |
| 19 | `affiliate_clicks` | `offer_id` | `affiliate_offers` | Tenant-owned candidate | Use same-workspace composite FK (workspace_id, referenced_id) after verified backfill. |
| 20 | `affiliate_commissions` | `conversion_id` | `affiliate_conversions` | Tenant-owned candidate | Use same-workspace composite FK (workspace_id, referenced_id) after verified backfill. |
| 21 | `affiliate_commissions` | `direction_id` | `directions` | Shared module | Keep ordinary FK to shared catalogue; direction_id is not a tenant key. |
| 22 | `affiliate_commissions` | `offer_id` | `affiliate_offers` | Tenant-owned candidate | Use same-workspace composite FK (workspace_id, referenced_id) after verified backfill. |
| 23 | `affiliate_commissions` | `payout_id` | `affiliate_payouts` | Tenant-owned candidate | Use same-workspace composite FK (workspace_id, referenced_id) after verified backfill. |
| 24 | `affiliate_content` | `campaign_id` | `affiliate_campaigns` | Tenant-owned candidate | Use same-workspace composite FK (workspace_id, referenced_id) after verified backfill. |
| 25 | `affiliate_content` | `created_by` | `auth.users` | Auth identity | Keep identity FK; validate creator/owner/assignee membership for the row's workspace. |
| 26 | `affiliate_content` | `direction_id` | `directions` | Shared module | Keep ordinary FK to shared catalogue; direction_id is not a tenant key. |
| 27 | `affiliate_content` | `offer_id` | `affiliate_offers` | Tenant-owned candidate | Use same-workspace composite FK (workspace_id, referenced_id) after verified backfill. |
| 28 | `affiliate_conversions` | `campaign_id` | `affiliate_campaigns` | Tenant-owned candidate | Use same-workspace composite FK (workspace_id, referenced_id) after verified backfill. |
| 29 | `affiliate_conversions` | `click_id` | `affiliate_clicks` | Tenant-owned candidate | Use same-workspace composite FK (workspace_id, referenced_id) after verified backfill. |
| 30 | `affiliate_conversions` | `direction_id` | `directions` | Shared module | Keep ordinary FK to shared catalogue; direction_id is not a tenant key. |
| 31 | `affiliate_conversions` | `offer_id` | `affiliate_offers` | Tenant-owned candidate | Use same-workspace composite FK (workspace_id, referenced_id) after verified backfill. |
| 32 | `affiliate_expenses` | `campaign_id` | `affiliate_campaigns` | Tenant-owned candidate | Use same-workspace composite FK (workspace_id, referenced_id) after verified backfill. |
| 33 | `affiliate_expenses` | `created_by` | `auth.users` | Auth identity | Keep identity FK; validate creator/owner/assignee membership for the row's workspace. |
| 34 | `affiliate_expenses` | `direction_id` | `directions` | Shared module | Keep ordinary FK to shared catalogue; direction_id is not a tenant key. |
| 35 | `affiliate_networks` | `created_by` | `auth.users` | Auth identity | Keep identity FK; validate creator/owner/assignee membership for the row's workspace. |
| 36 | `affiliate_networks` | `direction_id` | `directions` | Shared module | Keep ordinary FK to shared catalogue; direction_id is not a tenant key. |
| 37 | `affiliate_offers` | `created_by` | `auth.users` | Auth identity | Keep identity FK; validate creator/owner/assignee membership for the row's workspace. |
| 38 | `affiliate_offers` | `direction_id` | `directions` | Shared module | Keep ordinary FK to shared catalogue; direction_id is not a tenant key. |
| 39 | `affiliate_offers` | `program_id` | `affiliate_programs` | Tenant-owned candidate | Use same-workspace composite FK (workspace_id, referenced_id) after verified backfill. |
| 40 | `affiliate_payout_routes` | `direction_id` | `directions` | Shared module | Keep ordinary FK to shared catalogue; direction_id is not a tenant key. |
| 41 | `affiliate_payouts` | `created_by` | `auth.users` | Auth identity | Keep identity FK; validate creator/owner/assignee membership for the row's workspace. |
| 42 | `affiliate_payouts` | `direction_id` | `directions` | Shared module | Keep ordinary FK to shared catalogue; direction_id is not a tenant key. |
| 43 | `affiliate_payouts` | `network_id` | `affiliate_networks` | Tenant-owned candidate | Use same-workspace composite FK (workspace_id, referenced_id) after verified backfill. |
| 44 | `affiliate_programs` | `advertiser_id` | `affiliate_advertisers` | Tenant-owned candidate | Use same-workspace composite FK (workspace_id, referenced_id) after verified backfill. |
| 45 | `affiliate_programs` | `created_by` | `auth.users` | Auth identity | Keep identity FK; validate creator/owner/assignee membership for the row's workspace. |
| 46 | `affiliate_programs` | `direction_id` | `directions` | Shared module | Keep ordinary FK to shared catalogue; direction_id is not a tenant key. |
| 47 | `affiliate_programs` | `network_id` | `affiliate_networks` | Tenant-owned candidate | Use same-workspace composite FK (workspace_id, referenced_id) after verified backfill. |
| 48 | `affiliate_tracking_links` | `campaign_id` | `affiliate_campaigns` | Tenant-owned candidate | Use same-workspace composite FK (workspace_id, referenced_id) after verified backfill. |
| 49 | `affiliate_tracking_links` | `created_by` | `auth.users` | Auth identity | Keep identity FK; validate creator/owner/assignee membership for the row's workspace. |
| 50 | `affiliate_tracking_links` | `direction_id` | `directions` | Shared module | Keep ordinary FK to shared catalogue; direction_id is not a tenant key. |
| 51 | `affiliate_tracking_links` | `offer_id` | `affiliate_offers` | Tenant-owned candidate | Use same-workspace composite FK (workspace_id, referenced_id) after verified backfill. |
| 52 | `audit_log` | `actor_id` | `auth.users` | Auth identity | Keep identity FK; validate creator/owner/assignee membership for the row's workspace. |
| 53 | `audit_log` | `direction_id` | `directions` | Shared module | Keep ordinary FK to shared catalogue; direction_id is not a tenant key. |
| 54 | `contacts` | `account_id` | `accounts` | Tenant-owned candidate | Use same-workspace composite FK (workspace_id, referenced_id) after verified backfill. |
| 55 | `contacts` | `created_by` | `auth.users` | Auth identity | Keep identity FK; validate creator/owner/assignee membership for the row's workspace. |
| 56 | `delivery_projects` | `account_id` | `accounts` | Tenant-owned candidate | Use same-workspace composite FK (workspace_id, referenced_id) after verified backfill. |
| 57 | `delivery_projects` | `direction_id` | `directions` | Shared module | Keep ordinary FK to shared catalogue; direction_id is not a tenant key. |
| 58 | `delivery_projects` | `offer_id` | `offers` | Tenant-owned candidate | Use same-workspace composite FK (workspace_id, referenced_id) after verified backfill. |
| 59 | `delivery_projects` | `opportunity_id` | `opportunities` | Tenant-owned candidate | Use same-workspace composite FK (workspace_id, referenced_id) after verified backfill. |
| 60 | `delivery_projects` | `owner_id` | `auth.users` | Auth identity | Keep identity FK; validate creator/owner/assignee membership for the row's workspace. |
| 61 | `leads` | `account_id` | `accounts` | Tenant-owned candidate | Use same-workspace composite FK (workspace_id, referenced_id) after verified backfill. |
| 62 | `leads` | `contact_id` | `contacts` | Tenant-owned candidate | Use same-workspace composite FK (workspace_id, referenced_id) after verified backfill. |
| 63 | `leads` | `direction_id` | `directions` | Shared module | Keep ordinary FK to shared catalogue; direction_id is not a tenant key. |
| 64 | `leads` | `owner_id` | `auth.users` | Auth identity | Keep identity FK; validate creator/owner/assignee membership for the row's workspace. |
| 65 | `offers` | `direction_id` | `directions` | Shared module | Keep ordinary FK to shared catalogue; direction_id is not a tenant key. |
| 66 | `opportunities` | `account_id` | `accounts` | Tenant-owned candidate | Use same-workspace composite FK (workspace_id, referenced_id) after verified backfill. |
| 67 | `opportunities` | `contact_id` | `contacts` | Tenant-owned candidate | Use same-workspace composite FK (workspace_id, referenced_id) after verified backfill. |
| 68 | `opportunities` | `direction_id` | `directions` | Shared module | Keep ordinary FK to shared catalogue; direction_id is not a tenant key. |
| 69 | `opportunities` | `owner_id` | `auth.users` | Auth identity | Keep identity FK; validate creator/owner/assignee membership for the row's workspace. |
| 70 | `profiles` | `id` | `auth.users` | Auth identity | Keep identity FK; validate creator/owner/assignee membership for the row's workspace. |
| 71 | `tasks` | `account_id` | `accounts` | Tenant-owned candidate | Use same-workspace composite FK (workspace_id, referenced_id) after verified backfill. |
| 72 | `tasks` | `assigned_to` | `auth.users` | Auth identity | Keep identity FK; validate creator/owner/assignee membership for the row's workspace. |
| 73 | `tasks` | `created_by` | `auth.users` | Auth identity | Keep identity FK; validate creator/owner/assignee membership for the row's workspace. |
| 74 | `tasks` | `direction_id` | `directions` | Shared module | Keep ordinary FK to shared catalogue; direction_id is not a tenant key. |
| 75 | `tasks` | `opportunity_id` | `opportunities` | Tenant-owned candidate | Use same-workspace composite FK (workspace_id, referenced_id) after verified backfill. |
| 76 | `touchpoints` | `account_id` | `accounts` | Tenant-owned candidate | Use same-workspace composite FK (workspace_id, referenced_id) after verified backfill. |
| 77 | `touchpoints` | `contact_id` | `contacts` | Tenant-owned candidate | Use same-workspace composite FK (workspace_id, referenced_id) after verified backfill. |
| 78 | `touchpoints` | `direction_id` | `directions` | Shared module | Keep ordinary FK to shared catalogue; direction_id is not a tenant key. |
| 79 | `user_affiliate_payout_profiles` | `direction_id` | `directions` | Shared module | Keep ordinary FK to shared catalogue; direction_id is not a tenant key. |
| 80 | `user_affiliate_payout_profiles` | `instrument_id` | `user_financial_instruments` | User-owned finance | Keep user scope; payout profile instrument must belong to same user. |
| 81 | `user_affiliate_payout_profiles` | `network_id` | `affiliate_networks` | Mixed user/workspace | Mixed edge: add explicit workspace binding for network/program references; preserve user_id + instrument_id ownership. |
| 82 | `user_affiliate_payout_profiles` | `program_id` | `affiliate_programs` | Mixed user/workspace | Mixed edge: add explicit workspace binding for network/program references; preserve user_id + instrument_id ownership. |
| 83 | `user_affiliate_payout_profiles` | `user_id` | `auth.users` | Auth identity | Keep identity FK; validate creator/owner/assignee membership for the row's workspace. |
| 84 | `user_financial_instruments` | `profile_id` | `user_financial_profiles` | User-owned finance | Keep user scope; enforce same user_id on profile/instrument relationship. |
| 85 | `user_financial_instruments` | `user_id` | `auth.users` | Auth identity | Keep identity FK; validate creator/owner/assignee membership for the row's workspace. |
| 86 | `user_financial_profiles` | `user_id` | `auth.users` | Auth identity | Keep identity FK; validate creator/owner/assignee membership for the row's workspace. |
| 87 | `user_tax_scenarios` | `user_id` | `auth.users` | Auth identity | Keep identity FK; validate creator/owner/assignee membership for the row's workspace. |

## Special handling

1. **CRM graph:** accounts → contacts/leads/opportunities/tasks/activities/projects; contacts → leads/opportunities/activities/touchpoints; opportunities → tasks/activities/projects. Every edge between tenant-owned entities must be same-workspace.
2. **Affiliate graph:** networks → programs → offers → campaigns → tracking links/clicks/conversions/content/commissions/payouts. All operational links must remain within one workspace. Current DIR-06 rows are restricted legacy content, not public shared catalogue.
3. **User finance graph:** user_financial_profiles → user_financial_instruments → user_affiliate_payout_profiles. Preserve user_id on each edge. A workspace finance_viewer must not gain access to another member's personal tax or payout instrument details.
4. **Auth owner/creator fields:** retain auth.users FK for referential integrity, but validate the user is an active member of the row's workspace when assigning owner/creator/assignee. Do not use user_metadata.
5. **Directions:** preserve ordinary FK and introduce workspace_direction_access separately. Multiple workspaces may enable the same direction.
6. **Audit:** actor_id remains an Auth identity; new audit events also carry workspace_id. Legacy audit_log is currently empty, but preserve its structure until cutover.

## Validation queries required before cutover

- Detect all tenant-owned references whose source and target workspace_id differ.
- Detect dangling optional relationships and confirm null semantics.
- Validate each owner_id, created_by and assigned_to against active workspace membership where required.
- Validate user_financial_instruments.profile_id belongs to the same user_id.
- Validate user_affiliate_payout_profiles.instrument_id belongs to the same user_id.
- Validate every affiliate program/offer/campaign relationship is same-workspace.
- Run two-user RLS tests for every referenced pair, not just SELECT on the parent table.

**Decision:** no FK or schema changes are made by this inventory. The complete map is an input to the additive tenant migration and its negative tests.

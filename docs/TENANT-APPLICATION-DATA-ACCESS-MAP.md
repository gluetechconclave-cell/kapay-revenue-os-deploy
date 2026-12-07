# KAPAY Revenue OS — application data access map

**Date:** 2026-12-07  
**Branch:** `feature/tenant-data-mapping`  
**Status:** CRM, sales, and core operations hooks migrated on feature branch; database migration still pending  
**Safety:** no database changes, no production deployment, no credentials or row contents included.

## 1. Purpose

This document connects the verified Supabase schema/ownership inventory to the React application's actual Supabase reads and writes. It is the prerequisite for changing application queries: adding a workspace selector alone does not isolate business data.

The live schema currently has no `workspace_id` columns. The current generated `database.types.ts` also has no workspace fields. Therefore, application code must not yet send `workspace_id` or claim tenant isolation.

## 2. Application query inventory

| UI area | Supabase tables observed in application | Current query boundary | Workspace implementation requirement |
|---|---|---|---|
| CRM — accounts | `accounts` | Auth user in React Query key; no row filter in SQL | Every read/update must be scoped by active workspace; inserts must be workspace-bound; database RLS remains authoritative |
| CRM — contacts | `contacts` | Auth user in cache key; no row filter in SQL | Same as accounts; linked account must belong to the same workspace |
| Sales — leads | `leads` | `direction_id` filter | Add workspace scope in query key and SQL; validate account/contact composite references |
| Sales — opportunities | `opportunities` | `direction_id` filter | Add workspace scope; validate account/contact same-workspace references |
| Operations — tasks | `tasks` | `direction_id` filter | Add workspace scope; validate optional account/opportunity references |
| Operations — delivery projects | `delivery_projects` | `direction_id` filter | Add workspace scope; validate account/opportunity/offer references |
| Operations — activities | `activities` | `direction_id` filter | Add workspace scope; validate optional account/contact/opportunity references |
| Operations — touchpoints | `touchpoints` | No React hook/component currently found; DB has direction-based RLS | Add a workspace-aware repository before exposing a timeline; validate account/contact same-workspace references |
| Monetization — advertiser catalogue | `affiliate_advertisers` | `direction_id` filter; update additionally filters by id and direction | Workspace scope for all reads and writes; keep legacy advertiser data private |
| Monetization — affiliate offers | `affiliate_offers` | `direction_id` filter | Workspace scope; same-workspace program relationship |
| Monetization — campaigns | `affiliate_campaigns` | `direction_id` filter | Workspace scope; same-workspace offer relationship |
| Monetization — tracking links | `affiliate_tracking_links` | `direction_id` filter | Workspace scope; same-workspace campaign/offer relationships |
| Monetization — partner applications | `affiliate_applications` | `direction_id` filter | Workspace scope; treat all existing application details as confidential |
| Monetization — partner content | `affiliate_content` | `direction_id` filter | Workspace scope; keep ownership and publication rights explicit |
| Monetization — performance | `affiliate_clicks`, `affiliate_conversions`, `affiliate_commissions`, `affiliate_tracking_links` | `direction_id` filter, paginated event reads | Workspace scope on each event and parent relationship; analytics must never aggregate across workspaces |
| Monetization — commissions and payouts | `affiliate_commissions`, `affiliate_payouts` | `direction_id` filter | Workspace scope added to query keys and read predicates on feature branch; execution remains disabled pending separate approval |
| Monetization — expenses | `affiliate_expenses` | No current React UI/hook found | Workspace scope required before future expense UI, exports or jobs |
| Analytics | `leads`, `opportunities`, `affiliate_conversions`, `affiliate_commissions` | `direction_id` filter | Workspace-aware query keys and predicates; verify all source rows belong to active workspace |
| Module catalogue | `directions` | Shared active catalogue; auth user in cache key | Keep shared catalogue; filter enabled modules through `workspace_direction_access` once available |
| Workspace context | RPC `get_my_workspace_memberships()` | Server-side membership lookup | Keep RPC result as context only; DB RLS must independently validate every data request |
| Demo workspace | `demo_workspaces` (referenced by UI) | Owner ID in query/mutation | Verify migration/table presence before enabling. Demo snapshots must not copy or expose operational/customer data. |

## 3. Non-negotiable query contract

After the database migration has been validated in an isolated environment, every tenant-owned query must satisfy all of the following:

1. Include `activeWorkspace.workspace_id` in its React Query key. User ID alone is insufficient because a user may belong to multiple workspaces.
2. Include a server-side `.eq('workspace_id', activeWorkspaceId)` predicate for reads and ID-based updates/deletes. This is defense in depth, not a replacement for RLS.
3. Include `workspace_id: activeWorkspaceId` on inserts only as a requested scope; database policies/triggers must verify membership and reject forged or unauthorized IDs.
4. Disable the query and reject mutations if there is no authenticated user or no active workspace.
5. Include the workspace ID in all analytics, export, pagination, and background-job boundaries.
6. On workspace switch, cancel in-flight requests and clear every workspace-scoped cache before exposing the next workspace. Never reuse cached records across workspace IDs.
7. Do not accept workspace IDs from URL parameters, local storage, user metadata, form fields, or caller-provided mutation payloads as proof of authorization.
8. Keep personal finance/tax/payout-instrument records user-scoped. A workspace finance role must not expose another member's personal legal, tax, or payment details.
9. Keep shared direction definitions read-only and separate from tenant data. A direction ID is a module reference, not a tenant ID.
10. Preserve database RLS and composite foreign keys as the final security boundary.

## 4. Table classification for application repositories

### Workspace-owned business data

- CRM: `accounts`, `contacts`.
- Sales: `leads`, `opportunities`.
- Operations: `tasks`, `activities`, `delivery_projects`, `touchpoints`, `offers`.
- Affiliate/monetization: `affiliate_networks`, `affiliate_programs`, `affiliate_offers`, `affiliate_advertisers`, `affiliate_applications`, `affiliate_campaigns`, `affiliate_content`, `affiliate_tracking_links`, `affiliate_clicks`, `affiliate_conversions`, `affiliate_commissions`, `affiliate_expenses`, `affiliate_payouts`.
- Audit events: new workspace audit records must be workspace-bound and append-only to ordinary browser roles.

Existing DIR-06 affiliate data (88 rows across populated affiliate tables) remains restricted legacy content in the legacy workspace. It is not a shared/public catalogue. A later "copy to workspace" feature must copy reviewed/licensed records into new workspace-owned rows and remap every dependent ID.

### Shared reference data

- `directions` remains a shared module catalogue.
- Module enablement belongs in `workspace_direction_access`, not in direction membership as tenant ownership.

### User-owned confidential data

- `user_financial_profiles`
- `user_financial_instruments`
- `user_tax_scenarios`
- `user_affiliate_payout_profiles`

These remain user-scoped by default. Mixed references from payout profiles to affiliate network/program data require explicit design and must not broaden access to the underlying personal finance records.

### Identity and authorization

- `profiles` remains the existing user profile.
- `private.user_roles` and `private.direction_memberships` remain legacy authorization sources during transition.
- `workspaces`, `private.workspace_memberships`, `workspace_direction_access`, and workspace audit structures are part of the additive target identity model.

## 5. Confirmed application gaps to close

1. CRM `accounts` and `contacts` hooks are now workspace-aware on this feature branch: reads include `workspace_id`, cache keys include user and workspace, inserts attach the active workspace, and ID-based updates add a workspace predicate. Four hook-level tests cover these boundaries. The live Supabase tables still have no `workspace_id`, so this code must remain gated until the additive migration and RLS policies are validated.
2. Sales `leads` and `opportunities` hooks are workspace-aware on this feature branch while retaining their `direction_id` filters.\n3. Operations `tasks`, `activities`, and `delivery_projects` hooks are also workspace-aware on this feature branch. Reads retain direction filters, inserts attach workspace scope, and updates add workspace predicates. Fourteen hook-level tests cover reads and inserts across the CRM, sales, and operations repositories.
4. The advertiser/offer registry, campaign/tracking-link management, and affiliate application/content panels now include active workspace in their query keys and filter reads by `workspace_id` when workspace mode is enabled. Inserts attach the active workspace ID; ID-based updates add a workspace predicate. These changes remain behind the tenant-data release gate.
5. Affiliate performance analytics now scopes clicks, conversions, commissions and tracking links by active workspace on every paginated fetch. Cross-module analytics now scopes leads, opportunities, conversions and commissions by workspace as well as direction.
6. Remaining audit items: any payout/expense UI or export/background jobs not covered by these panels must be mapped and scoped before tenant data is enabled.
5. The directions hook currently returns every active direction, not the current workspace's enabled modules.
6. The demo UI references `demo_workspaces`; the live schema inventory did not include that table. Verify its migration state and keep demo assignment separate from operational data.
7. Generated Supabase types describe the current live schema and do not contain workspace columns. Update types only alongside a reviewed migration contract; do not hand-edit them as if the live schema already changed.

## 6. Safe implementation sequence

### A. Repository foundation (next code stage)

- Add a typed workspace-scoped data-access helper that requires an authenticated user and active workspace.
- Make workspace ID mandatory in query-key factories for tenant-owned resources.
- Add unit tests for missing-workspace rejection, workspace-specific cache keys, and insert/update scope construction.
- Keep the helper behind the existing feature flags; do not enable tenant data.

### B. Migrate hooks by dependency order

1. CRM parent graph: accounts, contacts.
2. Sales graph: leads, opportunities.
3. Operations graph: tasks, activities, delivery_projects, touchpoints.
4. Commercial catalogue: offers and affiliate networks/programs/offers/advertisers/applications.
5. Campaign and event graph: campaigns, tracking links, clicks, conversions, content, commissions, expenses, payouts.
6. Analytics and exports last, after source repositories are workspace-aware.
7. Directions selector reads enabled module access for the active workspace.

### C. Database contract

- Add nullable workspace columns and indexes only in a tested non-production migration.
- Backfill the restricted legacy workspace using verified owner and relationship evidence.
- Add same-workspace composite foreign keys for every tenant-to-tenant edge.
- Add RLS policies with USING and WITH CHECK; test cross-workspace read, insert, update, delete and relationship forgery.
- Keep user finance policies independent from workspace roles.
- Test all six workspace roles, membership revocation, signup idempotency, RPCs, storage, analytics and exports.

### D. Release gates

- Do not set `VITE_ENABLE_TENANT_DATA=true` until every repository and database policy has passed the contract.
- Do not apply SQL to the current Production Supabase project or deploy Production without explicit approval.
- Do not create a paid Supabase branch or any other paid resource without explicit approval.
- Keep current production behavior unchanged while the feature branch is being validated.

### Current implementation progress — 2026-12-07

- CRM, sales and core operations repositories: workspace-aware on the feature branch.
- Affiliate advertiser registry, offers, campaigns, tracking links, partner applications and partner content: workspace-aware query/cache scope and insert/update predicates have been added on the feature branch.
- Affiliate performance analytics: clicks, conversions, commissions and tracking-link reads now include workspace scope in all paginated requests.
- Commission and payout summary queries in `MonetizationWorkspace` now include workspace-aware cache keys and workspace predicates; a feature test asserts the query keys.
- Cross-module analytics: leads, opportunities, conversions and commissions now include workspace scope in the query key and database predicates.
- Remaining monetization work: add expense UI/repository only if required, map exports/background jobs, and add tenant-aware relationship tests before the migration/RLS contract.
- The live Supabase schema has not been altered. No `workspace_id` columns exist on these production tables; do not enable `VITE_ENABLE_TENANT_DATA` or treat the feature branch as production-ready.

## 7. Live database verification — read-only snapshot

Read-only `information_schema`, `pg_class`, `pg_policies` and FK catalog queries on the existing Supabase project confirmed:

- No `workspace_id` column exists on any inspected public table, including all CRM, sales, operations, affiliate, payout and finance tables.
- The affiliate event/ledger tables inspected (`affiliate_clicks`, `affiliate_conversions`, `affiliate_commissions`, `affiliate_expenses`, `affiliate_payouts`) have RLS enabled and four direction-based policies each (SELECT, INSERT, UPDATE, DELETE). These policies are not yet workspace isolation.
- `touchpoints` has RLS enabled and four direction-based policies, currently based on `direction_id`.
- `user_financial_profiles`, `user_financial_instruments`, `user_tax_scenarios` and `user_affiliate_payout_profiles` have RLS enabled and user-scoped policies based on `auth.uid()`. Keep these personal records user-private; workspace membership must not expose another member's legal, tax or payment instrument data.
- `user_affiliate_payout_profiles` references network/program and a user-owned financial instrument. A future design should separate personal payment instrument data from workspace-level payout routing metadata; do not add `workspace_id` directly to personal instrument/tax tables.
- Current foreign keys generally reference IDs alone (e.g. `affiliate_commissions.conversion_id`, `affiliate_clicks.campaign_id`, CRM account/contact relationships). They do not yet prove that parent and child rows belong to the same workspace. The migration must add validated composite unique keys/FKs, after checking and resolving legacy mismatches.

This is a schema/catalog audit only; no row values or secrets were read and no database writes were made.


### Data integrity preflight snapshot — 2026-12-07

Read-only count and relationship checks returned the following snapshot for the inspected live tables: 3 accounts, 3 contacts, 3 leads, 3 opportunities, 8 tasks, 3 activities, 3 touchpoints; affiliate catalogue/management tables contain 85 rows in total across networks (7), programs (30), offers (30), advertisers (5), applications (3), campaigns (5) and content (5). Clicks, conversions, commissions, expenses, payouts and tracking links currently contain 0 rows. These are operational counts only, not business-performance metrics.

The following checks returned zero mismatches/orphans: campaign→offer direction, offer→program direction, program→network direction, program→advertiser direction, click→campaign direction, conversion→click direction, commission→conversion direction, touchpoint→account missing reference, and touchpoint→contact missing reference. This is a useful clean baseline, not proof of tenant isolation. The current FK constraints still validate IDs rather than same-workspace ownership.

## 8. Verification performed

- Read the current React query/mutation implementations for CRM, sales, operations, analytics and affiliate monetization.
- Read the current generated Supabase type definitions.
- Compared application access patterns with the live schema inventory and ownership/FK maps.
- Confirmed that the workspace selector is currently a preview foundation and does not establish data isolation.
- No live Supabase changes, deployments, secret changes, or paid resources were used in this audit.

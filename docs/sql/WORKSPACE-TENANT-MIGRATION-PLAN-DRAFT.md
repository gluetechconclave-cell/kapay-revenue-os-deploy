# KAPAY Revenue OS — tenant migration and legacy-data cutover plan

**Date:** 2026-12-07  
**Branch:** `feature/tenant-data-mapping`  
**Status:** design/preflight draft only — NOT executable and NOT applied  
**Project:** existing Supabase project `oliyosohbvroweyywzhf`

## 1. Safety boundary

This document records a migration design from read-only inspection of the current database and the application branch. It does not authorize applying SQL, changing RLS, modifying production data, deploying, merging the PR, or enabling tenant flags. Keep `VITE_ENABLE_WORKSPACES=false` and `VITE_ENABLE_TENANT_DATA=false` in production.

The database inventory was collected through read-only catalog, schema, policy, count and relationship queries. No customer row values, credentials, or payment instrument details were read.

## 2. Verified legacy baseline

The latest read-only snapshot returned:

- `public.profiles`: 1 row.
- `private.direction_memberships`: 5 rows, belonging to 1 distinct user and covering 5 directions.
- CRM and operations: accounts 3, contacts 3, leads 3, opportunities 3, tasks 8, activities 3, delivery projects 3, touchpoints 3.
- Affiliate catalogue and management: networks 7, programs 30, offers 30, advertisers 5, applications 3, campaigns 5, content 5.
- Event and finance ledger: clicks 0, conversions 0, commissions 0, tracking links 0, expenses 0, payouts 0.
- Creator attribution: all inspected CRM/sales/operations rows had a non-null creator/owner field; affiliate advertisers, applications and campaigns currently have no creator/owner attribution populated.
- Existing PKs are single-column IDs. Existing business FKs mostly point to parent IDs only, not workspace-scoped composite keys.
- Direction integrity preflight found no mismatches on the inspected affiliate relationships. This proves referential consistency of current rows only, not tenant isolation.

The one-user/five-direction snapshot makes a single initial personal/legacy workspace a plausible cutover target. It is NOT sufficient by itself to hardcode an owner mapping. Before backfill, the migration must assert that the sole profile user, all five legacy direction memberships, and every non-null creator/owner ID resolve to the same auth user. If that assertion fails, abort without updating rows. Null creator fields in affiliate records must be assigned only through verified legacy direction membership evidence, not guessed from a default user.

## 3. Ownership classification

### Workspace-owned operational data

CRM/sales/operations:
- `accounts`, `contacts`, `leads`, `opportunities`, `tasks`, `activities`, `delivery_projects`, `touchpoints`.

Affiliate and monetization:
- `affiliate_networks`, `affiliate_programs`, `affiliate_offers`, `affiliate_advertisers`, `affiliate_applications`, `affiliate_campaigns`, `affiliate_content`, `affiliate_tracking_links`, `affiliate_clicks`, `affiliate_conversions`, `affiliate_commissions`, `affiliate_expenses`, `affiliate_payouts`.

Generic delivery catalogue `offers` must be checked separately for its existing ownership model before tenant scoping; do not conflate it with `affiliate_offers`.

### Shared reference data

- `directions`: global module catalogue, not a tenant boundary.
- Module activation belongs in `workspace_direction_access`.

### User-private financial data

- `user_financial_profiles`
- `user_financial_instruments`
- `user_tax_scenarios`
- `user_affiliate_payout_profiles`

Keep these user-owned and governed by `auth.uid()` policies. Workspace finance roles must not gain access to another member's tax residence, legal profile, bank/payment instrument or personal payout destination. A future workspace payout record may reference a user-authorized payout profile through a narrow permission/consent workflow; do not add workspace ownership to the underlying personal instruments.

## 4. Required composite-key model

After adding nullable `workspace_id` columns to workspace-owned tables, create parent unique keys before adding composite FKs:

- All tenant tables: `UNIQUE (workspace_id, id)`.
- Tables with `direction_id`: additionally `UNIQUE (workspace_id, direction_id, id)`.

For each existing relationship, replace or supplement ID-only constraints with same-workspace constraints. Use direction-aware composite references where both parent and child have `direction_id`; use workspace-only composite references for CRM parents that have no direction field.

Verified relationship graph to enforce:

| Child table | Parent relationship | Target invariant |
|---|---|---|
| contacts | accounts | Same workspace |
| leads | accounts, contacts | Same workspace |
| opportunities | accounts, contacts | Same workspace |
| tasks | accounts, opportunities | Same workspace; direction remains independently valid |
| activities | accounts, contacts, opportunities | Same workspace |
| touchpoints | accounts, contacts | Same workspace |
| delivery_projects | accounts, opportunities, generic offers | Same workspace; direction remains valid |
| affiliate_programs | affiliate_networks, affiliate_advertisers | Same workspace AND same direction |
| affiliate_offers | affiliate_programs | Same workspace AND same direction |
| affiliate_applications | affiliate_networks, affiliate_programs | Same workspace AND same direction |
| affiliate_campaigns | affiliate_offers | Same workspace AND same direction |
| affiliate_tracking_links | affiliate_campaigns, affiliate_offers | Same workspace AND same direction |
| affiliate_clicks | affiliate_campaigns, affiliate_offers | Same workspace AND same direction |
| affiliate_conversions | affiliate_clicks, affiliate_campaigns, affiliate_offers | Same workspace AND same direction |
| affiliate_content | affiliate_campaigns, affiliate_offers | Same workspace AND same direction |
| affiliate_commissions | affiliate_conversions, affiliate_offers, affiliate_payouts | Same workspace AND same direction |
| affiliate_expenses | affiliate_campaigns | Same workspace AND same direction |
| affiliate_payouts | affiliate_networks | Same workspace AND same direction |

Keep direction references themselves as global catalogue references. Before changing any FK, inspect actual FK delete/update actions and all nullable columns; do not assume the table above captures every optional reference or cascade rule.

## 5. Backfill strategy — guarded and reversible

1. Take/verify a recoverable backup or export before any eventual production migration. No destructive or paid backup option may be enabled without approval.
2. Create the personal legacy workspace and membership in a single transaction, with idempotent uniqueness constraints.
3. Resolve the legacy owner only after explicit SQL assertions establish exactly one profile user, exactly one distinct legacy direction-membership user, and equality of all creator/owner IDs where populated.
4. Set workspace IDs for all legacy operational rows to that verified workspace. For affiliate rows with null creator fields, use their existing direction membership and verified one-workspace legacy ownership. Do not expose the legacy records as a global shared catalogue.
5. Keep newly added columns nullable during the backfill phase. Record per-table before/after counts and assert no row remains unassigned.
6. Add indexes and composite unique keys. Add composite FKs as `NOT VALID`, run validation separately after mismatch checks, and abort on any orphan/cross-workspace edge.
7. Replace direction-only RLS with membership-aware workspace RLS only after the complete FK graph and cross-tenant contract pass. Preserve global read-only access to `directions`.
8. Only then consider setting tenant feature flags in a non-production environment. Production enablement remains a separate approval gate.

No SQL from this plan is to be executed against the current project at this stage.

## 6. RLS and authorization contract

For every workspace-owned table:

- SELECT: active membership in `workspace_id`.
- INSERT: active membership with write-capable role; `WITH CHECK` must validate workspace membership and direction access.
- UPDATE: matching workspace row in `USING` AND new row in `WITH CHECK`; workspace and direction ownership cannot be changed to an inaccessible scope.
- DELETE: owner/admin role only unless a module-specific policy explicitly allows another role.
- Finance-sensitive tables: separate finance permissions; do not assume generic manager/operator roles may see financial details.
- RPCs: no arbitrary user ID parameters for self-service lookups; revoke PUBLIC/anon execution; fixed search_path; check `auth.uid()` internally for any SECURITY DEFINER function.
- No authorization based on editable user metadata or client-provided workspace IDs.

## 7. Required contract tests before migration approval

Use isolated fixtures and transaction rollback. Test:

1. Two workspaces, users with owner/admin/manager/operator/analyst/finance_viewer roles.
2. Cross-workspace SELECT returns no rows.
3. Cross-workspace INSERT, UPDATE and DELETE are rejected or affect zero rows as intended.
4. A child row cannot reference a parent from another workspace.
5. A child cannot reference a parent from another direction where direction alignment is required.
6. Changing `workspace_id` or `direction_id` through UPDATE is rejected unless an explicit owner-controlled transfer workflow exists.
7. Membership revocation immediately blocks subsequent DB requests.
8. Signup provisioning is idempotent and does not replace the existing profile trigger.
9. Workspace switch cancels in-flight queries and clears scoped cache.
10. Personal financial profiles, tax scenarios and instruments remain inaccessible to other workspace members, including finance_viewer unless the user explicitly shares a narrowly scoped payout authorization.
11. Analytics, pagination, exports and background jobs include workspace predicates.
12. Null legacy creator fields do not result in public/shared exposure.

## 8. Release blockers

- Live schema currently has no `workspace_id` columns on these business tables.
- The React feature branch references `workspace_id` behind feature flags; those flags must remain false until database schema and policies match.
- Generated Supabase types must be regenerated from the reviewed schema after a migration is validated; do not hand-edit types to pretend the live DB has changed.
- The full table list, including generic `offers`, demo data, exports and any scheduled jobs, must be audited before cutover.
- Confirm whether all 5 directions are intended to be enabled for the initial personal workspace; do not infer commercial priorities from legacy membership alone.
- Production deployment, merge, SQL application, secrets, paid services and paid infrastructure require separate user approval.

## 9. Supabase platform notes checked 2026-12-07

The official changelog reports that, from 2026-10-30, new public-schema tables are no longer automatically exposed to the Data API by default; explicit API exposure and role grants must be checked for any future tables. It also notes Supabase CLI v3 changes its default local/hosted behavior and asks for confirmation before hosted changes. This plan uses neither automatic exposure assumptions nor CLI-driven production changes. See https://supabase.com/changelog?types=breaking-change.


### Additional legacy ownership and relationship verification — 2026-12-07

A second read-only assertion confirmed all four baseline conditions: exactly one profile, exactly one distinct user in legacy `private.direction_memberships`, that user matches the sole profile, and exactly five legacy direction-membership rows exist. This makes a one-workspace initial backfill plausible, subject to the creator/owner equality checks in the eventual migration itself.

A separate set of 21 relationship checks returned zero mismatches/orphans across the inspected CRM/operations and affiliate edges. It covered affiliate program→network/advertiser, offer→program, application→network/program, campaign→offer, tracking link→campaign/offer, click→campaign/offer, conversion→click/campaign/offer, content→campaign/offer, expense→campaign, commission→conversion/offer/payout, and touchpoint→account/contact. The checks compare existing IDs and direction values only; they cannot prove same-workspace ownership before workspace IDs exist.

Additional creator-attribution counts: all inspected CRM/sales/operations rows had non-null creator/owner fields (3 accounts, 3 contacts, 3 leads, 3 opportunities, 8 tasks, 3 activities, 3 delivery projects). Affiliate advertisers (5), applications (3) and campaigns (5) had null creator/owner fields. These affiliate records therefore must be assigned only from the verified legacy direction-membership scope, not inferred from a missing creator field.

## 10. Verification status

- Live inspection: read-only only.
- SQL execution against live project: SELECT/catalog reads only.
- Migration applied: no.
- Production deployment: no.
- Feature flags enabled: no.
- PR merge: no.

# Tenant ownership preflight — verified snapshot

**Audit date:** 2026-12-07  
**Source:** live Supabase metadata and aggregate-only SQL checks  
**Project:** existing KAPAY Supabase project  
**Execution mode:** read-only SELECT statements only  
**Status:** preflight specification; no backfill, DDL, migration, policy or trigger changes

## Executive result

The core CRM/sales/operations records have a consistent single-user ownership signal. This is sufficient to prepare a controlled legacy-workspace mapping plan, but not to execute it automatically until the exact Auth owner-to-workspace mapping is frozen in a reviewed migration and verified in an isolated database.

| Data group | Live row count | Ownership evidence | Decision |
|---|---:|---|---|
| accounts | 3 | created_by populated on all 3; one distinct user | Candidate for explicit mapping |
| contacts | 3 | created_by populated on all 3; one distinct user | Candidate; account creator comparisons show 0 mismatches |
| leads | 3 | owner_id populated on all 3; one distinct user | Candidate; account/contact owner comparisons show 0 mismatches |
| opportunities | 3 | owner_id populated on all 3; one distinct user | Candidate; account/contact owner comparisons show 0 mismatches |
| tasks | 8 | created_by populated on all 8; one distinct user | Candidate; account/opportunity comparisons show 0 mismatches |
| activities | 3 | created_by populated on all 3; one distinct user | Candidate; account/contact/opportunity comparisons show 0 mismatches |
| delivery_projects | 3 | owner_id populated on all 3; one distinct user | Candidate; account/opportunity comparisons show 0 mismatches |
| touchpoints | 3 | no creator/owner column; account/contact links exist | Derive workspace only through validated linked business record; keep blocked until nullable/multi-link semantics are verified |
| Affiliate catalogue and operational setup | 85 across advertisers, applications, campaigns, content, networks, offers and programs | creator/owner candidate fields are NULL on every inspected row; campaign owner_id is also NULL | Restricted legacy data; do not backfill or expose by inference |
| affiliate_clicks, affiliate_conversions, affiliate_commissions, affiliate_expenses, affiliate_payouts | 0 in the inspected finance/event tables | No live transaction history to migrate in this snapshot | Keep tenant migration prepared but no synthetic ownership |

Core CRM/sales/operations total: **29 rows**. Affiliate reference/setup total: **85 rows**. The 12 checked parent/child owner comparisons returned **zero mismatches**. These are aggregate checks; no personal values or row identifiers were exported.

## Critical interpretation

- A single creator across existing core records is useful ownership evidence, not a substitute for a durable owner mapping. The migration must bind the actual Auth user to the intended workspace using a reviewed, explicit mapping.
- The affiliate dataset is not safe to treat as a shared catalogue. Its ownership columns are NULL, and prior audit identified restricted legacy direction data. Keep it quarantined until its owner and intended visibility are explicitly established.
- Do not infer workspace ownership from `direction_id`, row presence, table membership, names, timestamps, or a shared foreign-key parent alone.
- Touchpoints have no creator/owner column. Their workspace can only be derived if all populated business references resolve to the same verified workspace; ambiguous or orphaned rows must remain unmapped.
- User financial profiles, tax scenarios, instruments and payout profile records remain user-scoped. Workspace membership must not widen access to personal financial details.
- Existing business tables have RLS enabled but not FORCE RLS; current policies are not a tenant boundary. The future migration must replace/extend policies after verified workspace_id population and negative tests.

## Migration gates

1. Freeze an explicit legacy user → workspace mapping from the verified Auth identity; never select an arbitrary first user.
2. Add nullable workspace_id columns and unique (workspace_id,id) keys in an isolated test database.
3. Backfill only core CRM/sales/operations rows whose owner signal is populated, unique and consistent with all parent/child relationships.
4. For touchpoints, backfill only when every populated account/contact reference resolves to the same workspace. Otherwise report and quarantine.
5. Leave the 85 affiliate setup records unmapped. Reuse them only by explicit, reviewed copy/remap into a workspace, preserving original IDs as provenance outside the tenant key.
6. Add composite same-workspace foreign keys as NOT VALID, validate after mismatch/orphan checks, and only then enforce NOT NULL where appropriate.
7. Install workspace RLS with both USING and WITH CHECK, test two workspaces and every role, then update application writes.
8. Keep `VITE_ENABLE_WORKSPACES` and `VITE_ENABLE_TENANT_DATA` disabled in production until the full database and application cutover is approved.
9. Run a final aggregate-only read-only preflight immediately before migration; any changed counts, new owners, null owner, mismatch or unexpected table shape aborts the rollout.

## Rollback strategy

- Keep workspace columns nullable through the observation phase.
- Do not drop existing foreign keys or legacy policies in the same migration that adds tenant columns.
- If backfill or validation fails, rollback the isolated migration transaction; do not attempt partial production cleanup.
- Feature flags remain off until post-migration checks pass.
- No historical audit log, finance profile, tax scenario, payout instrument or restricted affiliate data is reassigned by inference.

## Files

- Read-only query: `docs/sql/TENANT-OWNERSHIP-PREFLIGHT-READONLY.sql`
- Full FK map: `docs/TENANT-FOREIGN-KEY-MAP.md`
- Application query map: `docs/TENANT-APPLICATION-DATA-ACCESS-MAP.md`
- Workspace audit event catalog: `docs/WORKSPACE-AUDIT-EVENT-CATALOG.md`

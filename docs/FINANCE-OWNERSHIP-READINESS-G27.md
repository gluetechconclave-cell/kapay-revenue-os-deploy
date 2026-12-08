# G27 — Finance ownership and relationship readiness

## Result of live read-only audit (2026-12-08)
- `affiliate_conversions`: 0 rows.
- `affiliate_commissions`: 0 rows.
- `affiliate_payouts`: 0 rows.
- `affiliate_expenses`: 0 rows.
- All four tables use `direction_id` as current scope and have direction-based RLS policies. RLS is enabled, but FORCE RLS is off.
- Financial rows currently have no `workspace_id`; their foreign keys are ID-only. Commission → payout, commission → conversion, conversion → click/campaign/offer and expense → campaign are not tenant-safe composite links.
- `created_by` is not a reliable universal ownership source: commissions/conversions do not have it; payout/expense creators are nullable. Historical creator evidence is insufficient for automatic assignment.
- `user_affiliate_payout_profiles` and `user_financial_instruments` are personal user-owned records protected by `auth.uid() = user_id`. They must remain outside workspace-owned financial ledgers.
- This is a point-in-time read-only snapshot. It does not imply that future financial rows are tenant-safe.

## G27 decision
No financial backfill is currently required for these four tables because the audited tables are empty. Do not add speculative `workspace_id` values or map by `direction_id`, email, creator, or current membership.

For any later historical source rows, require a row-level decision with:
- source table and immutable source ID;
- pending / approved / rejected decision;
- target workspace only for approved rows;
- reviewer identity and timestamp;
- reason and evidence reference;
- an immutable assignment record linked to that decision.

A pending or rejected row cannot be assigned. Direction membership is not ownership evidence.

## Relationship rules to implement after tenant migration approval
1. Add unique `(workspace_id,id)` keys to each tenant-owned source.
2. Convert commission → payout, commission → conversion, conversion → click/campaign/offer, payout → network, expense → campaign and other affiliate references to composite workspace-safe foreign keys where both ends are tenant-owned.
3. Keep shared catalogue references separate; do not force a tenant workspace onto global `directions`.
4. Define whether commissions can be split across payouts and whether payouts can aggregate multiple currencies before finalizing cardinality/currency constraints. Do not assume same-currency semantics from current columns.
5. Keep personal payout profiles and financial instruments user-scoped; a workspace finance role must not gain access to their tax or payment instrument data.

## Verification
`tests/finance-ownership-g27-contract.sql` is a disposable PostgreSQL 17 test ending in ROLLBACK. It covers pending/rejected/approved mapping, explicit evidence, prohibition on direction-based ownership inference, cross-workspace commission/payout links and the personal payout boundary.

`docs/sql/FINANCE-OWNERSHIP-PREFLIGHT-G27-READONLY.sql` is a read-only inspection script. It must be run in a read-only transaction.

## Release blockers
- No tenant identity migration is installed in Supabase.
- Existing dev branch remains migration-failed; do not create a paid branch or reset it.
- No staging environment is available for live RLS/trigger testing.
- No live finance rows existed at audit time; future rows must not be assigned until explicit ownership and staging controls exist.
- No live schema, RLS, grants, trigger, financial row, backfill, secret, deployment or paid resource changed during G27.

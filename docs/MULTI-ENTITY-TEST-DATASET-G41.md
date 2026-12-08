# G41 — Multi-entity synthetic test dataset

**Classification:** fixture-only, synthetic, never Production data.  
**Files:** `tests/fixtures/workspace-multi-entity-g41.json`, `tests/validate-workspace-multi-entity-g41.mjs`.

## Coverage

- Two isolated workspaces with distinct synthetic users and role coverage: owner, operator, analyst, finance_viewer.
- 17 categories, with at least two records per category: CRM accounts/contacts/leads/opportunities; operations projects/tasks/activities; monetization advertisers/offers/campaigns/tracking/applications/content; analytics clicks/conversions; finance commissions/payouts.
- Cross-entity graph references validate within a workspace. The fixture intentionally contains parallel graphs in Alpha and Beta to test isolation.
- All rows are marked `is_demo`; click/conversion metrics are aggregate synthetic examples, not event ledger rows.
- Commission records are forecasts/manual review only. Payout records are `not_payable`. No financial fixture is executable or postable.

## Validation

Run `node tests/validate-workspace-multi-entity-g41.mjs`. The validator checks category depth, unique keys, workspace existence, all relationship targets, no cross-workspace edges, role coverage and strict non-payable finance semantics.

The fixture is not automatically inserted into Supabase. It is intended for disposable integration tests and UI adapter tests. The existing 17-row immutable demo snapshot is not silently modified; publishing a richer demo snapshot requires a separately versioned migration and workspace-scoped assignment design.

## G43 integration progress

- React workspace provider tests now verify active-workspace switching, rejection of non-member workspace IDs, and cache clearing across tenant changes.
- Query-key tests cover all 17 product categories for one shared synthetic identity across Alpha and Beta.
- Role tests cover the six-role permission contract; event ingestion and financial posting remain separately restricted.
- This is not yet a full component-level run of every fixture record. CRM/sales/operations/monetization/analytics integration against a shared fixture adapter remains outstanding.

## Remaining integration

- Feed the fixture into component-level tests for CRM, sales, operations, monetization and analytics.
- Use Alpha/Beta identities for negative RLS tests and cross-workspace foreign-key rejection.
- Use roles to test operator write restrictions, analyst read-only behavior and finance_viewer financial-summary boundaries.
- Verify dashboard totals against fixture-only aggregate metrics.
- Ensure financial actions remain unavailable even when the UI displays forecasts.


## G44 multi-workspace membership semantics

- Added a disposable SQL contract for one identity holding different roles in Alpha and Beta.
- The test demonstrates that active workspace is only a client-side query filter. RLS uses authenticated identity plus server-owned membership rows; spoofing a workspace claim cannot grant access.
- Workspace IDs are immutable, and each membership's role is evaluated in its own workspace.

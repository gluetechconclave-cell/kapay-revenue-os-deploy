# ACAT 3A.4.1 — PR Dependency, Head-SHA and CI Reconciliation

**Date:** 2026-12-14  
**Branch:** `docs/acat-evolution-core-2026-12-14`  
**Mode:** read-only repository inspection + documentation  
**No PR metadata, branch refs, code, CI, deployment, database, secrets or provider settings were modified.**

## Executive result

Eight existing Draft PRs were inspected at their current head SHA. GitHub Actions workflow runs were queried for each exact head commit using the `pull_request` event. Seven PRs have successful completed runs; PR #17 has no matching run in the queried result. PR #13 and #20 are currently reported as `mergeable: false`.

The Admitad branch names form a linear-looking stack (#18 → #19 → #20 → #21), but the current base SHA values show two expected stacked-base lag conditions (not proven ancestry breaks):
- PR #19 base SHA `dca2b85a728114ef19f6b0a573fbc702f710bf60` is behind PR #18 head SHA by two commits `9bc6c1137073ac192dbdaa080d13491b8f60d8b9`.
- PR #20 base SHA `1f5aa628c2a13bb9e6834feb750b3bc4167a1f1f` is behind PR #19 head SHA by five commits `3b2e9a158df64b444fb20595ff9ed91bb8520b57`.

Do not infer that these are safe to rebase or retarget. Commit comparison confirms that each base SHA is an ancestor behind the preceding PR head: PR #19 base is behind PR #18 head by 2 commits; PR #20 base is behind PR #19 head by 5 commits. This is consistent with an intentionally stacked PR chain awaiting upstream merges, not proof of an ancestry break. Preserve the stack; do not retarget or rebase automatically.

## Current PR snapshot

| PR | Base branch | Head branch | Head SHA | Mergeable | Matching PR workflow result |
|---|---|---|---|---|---|
| #13 | feature/tenant-data-mapping | feature/affiliate-click-ingestion-v2 | `8c7d6743fad8c7fd3b08f0eacba1cdb6fe3d03ae` | false | 3 completed successful runs |
| #14 | feature/affiliate-click-ingestion-v2 | feature/affiliate-postback-security-v1 | `25ead8607b39f6521ec6f9c93b5ef0b5318ba5f8` | true | 2 completed successful runs |
| #16 | feature/affiliate-postback-atomic-ingestion-v1 | feature/affiliate-catalog-ownership-v1 | `7d2e698fe3cbe67e4e720f2ff13b79dc87ac2ec0` | true | 5 completed successful runs |
| #17 | feature/affiliate-catalog-ownership-v1 | feature/affiliate-enrollment-postback-v2 | `c2a80a12a12711f4d33a896c85a5a604680d7945` | true | no matching run found |
| #18 | feature/affiliate-enrollment-postback-v2 | feature/affiliate-enrollment-attribution-v1 | `9bc6c1137073ac192dbdaa080d13491b8f60d8b9` | true | 3 completed successful runs |
| #19 | feature/affiliate-enrollment-attribution-v1 | feature/admitad-publisher-sync-v1 | `3b2e9a158df64b444fb20595ff9ed91bb8520b57` | true | 4 completed successful runs |
| #20 | feature/admitad-publisher-sync-v1 | feature/admitad-sync-runtime-v1 | `bac5b9439f5c40d6550a4e18cdbdaa24ac754a4b` | false | 6 completed successful runs |
| #21 | feature/admitad-sync-runtime-v1 | feature/affiliate-workspace-ui-v1 | `8a9760b1ebc2bd2197125a98e1ce6304e6840b35` | true | 10 completed successful runs |

Workflow conclusions are successful for the returned runs. The run count is not a claim that every required workflow exists or that the full integration has passed end-to-end. Combined commit status endpoint returned no status entries for the inspected SHAs; Actions run records are the evidence used above.

## Branch chain evidence

### Click-ingress / provider-verification stack
- PR #13 base `feature/tenant-data-mapping`, head `feature/affiliate-click-ingestion-v2`.
- PR #14 base is exactly PR #13 head branch and its base SHA equals PR #13 head SHA.
- PR #13 is non-mergeable despite successful workflow runs. Resolve the GitHub mergeability/conflict condition before stack promotion; do not bypass it.

### Workspace / enrollment / Admitad stack
- PR #17 base SHA equals PR #16 head SHA: continuous at this boundary.
- PR #18 base SHA equals PR #17 head SHA: continuous at this boundary.
- PR #19 base branch name follows PR #18 head branch name, but base SHA differs from PR #18 head SHA.
- PR #20 base branch name follows PR #19 head branch name, but base SHA differs from PR #19 head SHA.
- PR #21 base SHA equals PR #20 head SHA: continuous at this boundary.
- PR #20 is non-mergeable despite six successful workflow runs.

## Changed-file overlap hotspots

The changed-file inventories confirm that these areas require coordinated ownership:
- PR #13 and #21 both touch the Cloudflare affiliate-click ingress Worker, its tests, and affiliate-click core tests.
- PR #19 and #20 both touch the Admitad action mapper, mapper tests, and three affiliate workflow definitions.
- PR #20 and #21 share a large dependency surface through their stacked base/head relationship; PR #21 changes 101 files and includes broad CRM/RLS, Rewardful ledger, migration provenance and React workspace work.

Do not resolve overlaps by copying one branch over another. Review exact patches and preserve the more complete tests and provenance.

## CI evidence by exact head

- #13: Affiliate click function check (two completed successful runs), Validate application JavaScript (success).
- #14: Affiliate postback function check, Validate application JavaScript (both success).
- #16: Validate application JavaScript, React app quality gate, Affiliate catalogue ownership contract, Tenant RLS contract tests, Release browser and endpoint smoke tests (all success).
- #17: no matching run returned.
- #18: Affiliate enrollment postback contract, Validate application JavaScript, Release browser and endpoint smoke tests (all success).
- #19: Affiliate postback function check, Affiliate enrollment postback contract, Affiliate click function check, Validate application JavaScript (all success).
- #20: Affiliate postback function check, Affiliate click function check (two runs), Validate application JavaScript, Affiliate enrollment postback contract, Release browser and endpoint smoke tests (all success).
- #21: React app quality gate, Affiliate click function check (two runs), Validate application JavaScript, Affiliate catalogue ownership contract, Affiliate enrollment postback contract, React quality gates, Release browser and endpoint smoke tests, Affiliate postback atomic contract, Tenant RLS contract tests (all success).

## Next actions — review-only, no implicit authorization

1. Inspect commit ancestry around the two discontinuities (#18→#19 and #19→#20) and identify exact intervening commits.
2. Inspect GitHub conflict details and changed-file patches for #13 and #20.
3. Query PR #17 checks again after a new commit or workflow dispatch occurs; do not manufacture a pass.
4. Review overlapping patches #13/#21 and #19/#20 and choose one canonical owner for each shared file.
5. Re-run required checks on the final candidate heads after any approved code changes.
6. Keep all PRs Draft and unmerged until the project owner approves the final reviewed stack.

## Gate decision

**NO-GO for merge, rebase, retarget, production deployment, provider activation, and schema/data mutation.**

**GO for further read-only ancestry inspection, patch comparison, offline test planning, and documentation.**

A green test run is evidence about one commit and one test suite. It is not production approval, provider authorization, tenant-isolation proof, or permission to merge.


## Follow-up ancestry comparison (exact commit refs)

GitHub compare results:
- PR #18 head `9bc6c1137073ac192dbdaa080d13491b8f60d8b9` vs PR #19 base `dca2b85a728114ef19f6b0a573fbc702f710bf60`: base branch is behind the preceding PR head by **2 commits**; compare status `behind`, `ahead_by=0`, `behind_by=2`.
- PR #19 head `3b2e9a158df64b444fb20595ff9ed91bb8520b57` vs PR #20 base `1f5aa628c2a13bb9e6834feb750b3bc4167a1f1f`: base branch is behind the preceding PR head by **5 commits**; compare status `behind`, `ahead_by=0`, `behind_by=5`.

Interpretation: these are expected stacked-PR dependencies waiting for upstream PRs to merge. They are not, by themselves, a broken commit ancestry. Keep PRs stacked and Draft; do not rebase or retarget to hide the lag. Merge order still requires explicit owner approval and the blockers recorded above.

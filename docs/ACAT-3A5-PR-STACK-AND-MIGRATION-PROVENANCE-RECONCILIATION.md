# ACAT 3A.5 — PR Stack and Supabase Migration Provenance Reconciliation

**Date:** 2026-12-14  
**Scope:** read-only repository/database inspection plus isolated CI workflow correction on PR #19's feature branch  
**Production mutations:** none  
**Status:** PR #19 CI recheck pending; migration provenance gap documented, not repaired.

## 1. Executive summary

This checkpoint moves ACAT from integration architecture into delivery-chain reconciliation. Two concrete issues were confirmed and one non-production correction was applied:

1. PR #19's two failed CI checks were caused by workflows referencing test/runtime files that are introduced by its descendant PR #20, not by PR #19 itself.
2. The PR #19 feature branch was corrected so its workflows test only files that exist at that dependency layer. The branch remains Draft and unmerged; rerun checks are pending at this document's cut-off.
3. Supabase's live migration ledger contains 20 migration records, while the canonical repository `main` migration directory exposes 12 SQL files and the PR #21 stack branch exposes 13. Eight live ledger versions have no corresponding SQL file in either inspected tree. This is a migration provenance gap; no migrations were fabricated, replayed or applied.

## 2. PR #19 CI root cause — confirmed from job logs

Inspected PR #19 head before correction:
`b7eb37379e53ee8bfcade230e80ae32994a0fea0`.

Failed runs:
- Affiliate postback function check: run `47887401395`, job `146868096913`.
- Affiliate enrollment postback contract: run `47887402115`, job `146868100067`.

### 2.1 Postback type-check failure

The workflow checked:
- `supabase/functions/admitad-sync/index.ts`;
- `cloudflare/admitad-sync-scheduler/src/index.ts`;
- `cloudflare/admitad-sync-scheduler/src/index.test.ts`.

Those three paths do not exist in PR #19's head/base merge ref. The CI log reports TS2307 "Cannot find module" for all three. They are introduced by descendant PR #20, whose changed-file list contains those runtime files. PR #20 also updates the same workflow to include its new implementation.

Correction applied on `feature/admitad-publisher-sync-v1`:
- removed PR #20-only paths from PR #19's workflow path filters;
- scoped `deno check` to the postback handler, signature helper and Admitad mapper/test files that exist at PR #19's dependency layer;
- scoped `deno test` to the postback signature and mapper tests present at that layer.

The descendant PR #20 remains responsible for adding and checking its scheduler/runtime files. Do not copy the descendant implementation backward into PR #19 merely to satisfy an incorrectly broad workflow.

### 2.2 Enrollment SQL contract failure

The PR #19 workflow successfully ran `tests/affiliate-enrollment-postback-contract.sql`, then failed because `tests/admitad-publisher-sync-state-contract.sql` was not present in PR #19's merge ref. PR #20 adds that test together with the Admitad sync state schema/runtime.

Correction applied on `feature/admitad-publisher-sync-v1`:
- removed the descendant-only test from PR #19's path filters;
- removed the descendant-only `psql` invocation from PR #19's contract workflow;
- retained the enrollment/postback contract that exists at PR #19's layer.

PR #20's descendant workflow version remains responsible for the publisher-sync state contract.

### 2.3 Correction commits

Two workflow-only commits were made on the existing PR #19 feature branch:
- `a067524cc2dead27923840a24d40a74ed75d80c2` — postback workflow scope;
- `3b2e9a158df64b444fb20595ff9ed91bb8520b57` — enrollment contract workflow scope.

The PR #19 head after the correction is `3b2e9a158df64b444fb20595ff9ed91bb8520b57`; PR remains Draft, open, unmerged and mergeable. At the latest check, application JavaScript validation had succeeded and the three affiliate checks were still in progress. No final pass is claimed until their completed results are inspected.

## 3. Supabase migration provenance — exact discrepancy

Supabase project `oliyosohbvroweyywzhf` returned 20 migration ledger entries.

GitHub directory inventory:
- canonical `main`: 12 migration SQL files;
- `feature/affiliate-workspace-ui-v1` (PR #21 stack): 13 migration SQL files.

Eight versions in the live ledger are absent from both inspected repository trees:

| Version | Live ledger name |
|---|---|
| `20261206063838` | `initial_revenue_os_core` |
| `20261206063848` | `grant_private_policy_function_usage` |
| `20261206063906` | `tighten_function_access_and_indexes` |
| `20261206063918` | `remove_duplicate_contacts_index` |
| `20261206134645` | `create_affiliate_revenue_engine` |
| `20261206135321` | `add_affiliate_advertisers_tracking_payouts` |
| `20261206152526` | `affiliate_application_profiles_per_entity` |
| `20261206160503` | `affiliate_foreign_key_indexes` |

The PR #21 stack adds `20261207100000_user_demo_workspaces.sql` to the 12 files present on main, but does not restore the eight missing historical sources.

**Interpretation:** the remote migration ledger and checked-in migration directory are not fully reproducible from the inspected refs. This does not, by itself, prove that the live schema is wrong or that a migration failed. It does mean a fresh environment cannot safely reconstruct the exact production migration history from the current repository tree alone.

### 3.1 Required recovery protocol

1. Preserve the current production ledger as immutable evidence.
2. Locate original migration SQL in Git history, PR patches, deployment artifacts or authorized backups.
3. Compare recovered SQL against the live catalog and object definitions; record checksums and source commits.
4. For each version, classify as recovered-identical, recovered-equivalent, schema-applied/source-missing, or unresolved.
5. Do not create fake historical migrations with old timestamps or mark migrations applied to silence drift.
6. If an original cannot be recovered, create a separately versioned forward-only reconciliation migration after review, with explicit baseline and rollback strategy.
7. Resolve the development branch `MIGRATIONS_FAILED` only after provenance is understood. Do not reset or rebase it blindly.

## 4. Current dependency topology

- PR #16 → #17 → #18 → #19 → #20 → #21 is a stacked feature chain.
- PR #13 is a separate click-ingress line based on tenant-data mapping and remains non-mergeable.
- PR #19 and #20 share workflow files; the correct version of each workflow depends on the branch layer.
- PR #20 adds the Admitad sync runtime, scheduler, state schema and publisher-state contract missing from PR #19.
- PR #21 contains extensive tenant/RLS, Rewardful atomic-ledger and click-ingress work, but is not a production release.
- PR #22 is the ACAT documentation branch based on `main`.

A green descendant check does not retroactively make its ancestor's merge ref complete. Run checks against each final merge candidate after dependency reconciliation.

## 5. Safety boundary

This checkpoint changed only two CI workflow files on the existing PR #19 feature branch. It did not:
- merge or mark any PR ready;
- change production branch `main`;
- apply/reset/rebase Supabase migrations;
- modify production Edge Functions, Worker routes, bindings, secrets or provider credentials;
- enable webhook or paid-service activity.

## 6. Next actions

1. Inspect completed CI results for corrected PR #19 head `3b2e9a158df64b444fb20595ff9ed91bb8520b57`.
2. If any check still fails, diagnose from its exact job log before changing code.
3. Recover the eight missing migration sources with commit/blob provenance.
4. Compare PR #20's migration and workflow changes against the corrected PR #19 branch.
5. Re-run the full PR #16–#21 stack on final candidate merge refs.
6. Keep production deployment gated until CRM/RLS and affiliate event security prerequisites are independently verified.

**Engineering principle:** a migration ledger is history, not source code; a passing descendant is not proof of an ancestor's readiness; and a provider connection is not production authority.


## 7. CI recheck result — corrected PR #19 head

After the two workflow-only corrections, all checks for PR #19 head `3b2e9a158df64b444fb20595ff9ed91bb8520b57` completed successfully:

| Check | Run | Result |
|---|---:|---|
| Validate application JavaScript | 49180449072 | SUCCESS |
| Affiliate click function check | 49180449057 | SUCCESS |
| Affiliate postback function check | 49180449583 | SUCCESS |
| Affiliate enrollment postback contract | 49180449078 | SUCCESS |

PR #19 remains Draft, open, unmerged and mergeable. The workflow correction validates the PR #19 dependency layer; it does not remove the need for PR #20 to validate its own Admitad runtime and state-contract files. It also does not resolve the independent eight-file migration provenance gap.


## 8. Supabase security/performance advisory snapshot

A fresh project issue scan completed all three check groups (security, performance, health) and returned two warning-level findings:

1. **Leaked Password Protection Disabled** — Auth setting. Supabase recommends checking compromised passwords through HaveIBeenPwned. Remediation guidance: https://supabase.com/docs/guides/auth/password-security#password-strength-and-leaked-password-protection. No Auth setting was changed.
2. **Multiple Permissive Policies** — `public.affiliate_payout_routes`, role `authenticated`, action SELECT. The linter identifies both `DIR06 editors manage payout routes` and `DIR06 members read payout routes`. This is a policy/performance review item; do not collapse policies without proving equivalent authorization semantics.

The Edge Function inventory independently confirms only two active functions in the inspected project:
- `affiliate-click`, version 1, `verify_jwt=false`;
- `affiliate-postback`, version 2, `verify_jwt=false`.

This confirms the earlier runtime inventory, but does not authenticate provider webhooks or establish production safety. Both functions require their own source-level authorization review because platform JWT verification is disabled. No function was redeployed or modified.

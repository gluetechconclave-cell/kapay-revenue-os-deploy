# Supabase migration provenance audit — 2026-12-08

## Scope and safety

Read-only comparison of:
- Existing Supabase project `oliyosohbvroweyywzhf` migration history.
- Git-tracked files under `supabase/migrations/` at canonical repository branch `feature/affiliate-workspace-ui-v1`, commit `0c309f9c1b3a8353656c61c913e0046a079e1d3d`.
- The parked starter repository default branch.

No migration was applied, repaired, deleted, reordered, squashed, or marked as applied. No branch reset/rebase/merge was attempted.

## Current project state

- Production Supabase project: `ACTIVE_HEALTHY`, PostgreSQL 17.12, region `ap-southeast-1`.
- Only listed development branch: `main`, status `MIGRATIONS_FAILED`, preview project `ACTIVE_HEALTHY`, `with_data=false`.
- Production migration history contains 20 applied versions.

## Provenance mismatch

The canonical repository currently tracks 13 SQL files in `supabase/migrations/` (12 already applied in Production and one not yet applied). Production reports 20 applied versions.

Eight versions in the Production migration history have no corresponding Git-tracked migration file in the canonical repository:

| Version | Production migration name |
|---|---|
| `20261206063838` | `initial_revenue_os_core` |
| `20261206063848` | `grant_private_policy_function_usage` |
| `20261206063906` | `tighten_function_access_and_indexes` |
| `20261206063918` | `remove_duplicate_contacts_index` |
| `20261206134645` | `create_affiliate_revenue_engine` |
| `20261206135321` | `add_affiliate_advertisers_tracking_payouts` |
| `20261206152526` | `affiliate_application_profiles_per_entity` |
| `20261206160503` | `affiliate_foreign_key_indexes` |

One Git-tracked migration is not in the Production applied history:

- `20261207100000_user_demo_workspaces`

The parked starter repository has no tracked `supabase/migrations/` files on its default branch. GitHub commit-history queries for the eight missing paths in the canonical repository returned no commits. Therefore their original SQL bodies cannot be recovered from the currently inspected Git paths/history.

## Interpretation

This is a migration provenance and reproducibility gap. It is a plausible contributor to migration divergence, but it does **not** by itself prove the root cause of the development branch's `MIGRATIONS_FAILED` status. The exact failing migration/SQLSTATE remains unknown because the earlier available historical-log query did not return the failure details.

The repository cannot currently reproduce the complete Production migration history from its tracked migration files. Do not attempt to repair this by creating empty placeholder migrations, guessing SQL from object names, changing version history, or applying the pending demo migration.

## Safe remediation sequence

1. Obtain authoritative source copies of the eight missing SQL migrations from the original deployment workspace, a verified backup, CI artifact, or other source of record. Do not infer their contents from the names.
2. Compare each recovered SQL file with the live Production schema/catalog and the exact applied migration version. Preserve original version identifiers and content provenance.
3. Create a read-only schema/migration diff for Production versus the failed development branch. Confirm whether the branch's migration ledger has partial versions or schema objects from failed execution.
4. Identify the first failed version and exact error using a newly available supported diagnostic source; do not repeat the same unavailable historical-log request.
5. Rehearse recovery on a disposable database or new isolated branch only after the migration provenance is complete and the recovery plan is reviewed.
6. Only after explicit approval may a controlled branch repair be attempted. No Production migration or destructive branch operation is implied by this audit.

## Release gate

**NO-GO for migration rollout and tenant/RLS cutover.** The Production project remains healthy, but migration reproducibility and the development branch's failed state are unresolved. All CRM tenant SQL remains review-only outside `supabase/migrations/`.

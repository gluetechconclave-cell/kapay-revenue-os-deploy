# Supabase migration provenance recovery register — 2026-12-09

## Scope and safety

This register records a read-only comparison between the existing Supabase Production migration ledger and the canonical repository's `supabase/migrations` directory.

Project: `kapay-revenue-os` (`oliyosohbvroweyywzhf`), region `ap-southeast-1`, PostgreSQL 17.12, status observed `ACTIVE_HEALTHY`.

Development branch: `main`, branch id `68a105b1-b8cf-4bc3-a996-b49dd6a967f3`, status `MIGRATIONS_FAILED`, `with_data=false`, preview project status `ACTIVE_HEALTHY`.

No SQL was executed against Supabase in this review. No migration, branch, schema, data, Auth, RLS, function, secret, or deployment changes were made.

## Inventory comparison

- Production migration ledger: 20 versions.
- Canonical repository migration directory: 13 SQL files.
- Matching applied source files: 12.
- Applied Production versions with no source file in the canonical repository: 8.
- Repository migration file not present in Production ledger: `20261207100000_user_demo_workspaces` (unapplied).
- Therefore the repository cannot currently serve as a complete, reproducible migration source for the Production database.

### Missing applied migration sources

| Version | Recorded migration name |
|---|---|
| `20261206063838` | `initial_revenue_os_core` |
| `20261206063848` | `grant_private_policy_function_usage` |
| `20261206063906` | `tighten_function_access_and_indexes` |
| `20261206063918` | `remove_duplicate_contacts_index` |
| `20261206134645` | `create_affiliate_revenue_engine` |
| `20261206135321` | `add_affiliate_advertisers_tracking_payouts` |
| `20261206152526` | `affiliate_application_profiles_per_entity` |
| `20261206160503` | `affiliate_foreign_key_indexes` |

### Present and matching in both ledger and repository

- `20261206140202_add_affiliate_click_id_parameter`
- `20261206140300_drop_duplicate_affiliate_click_ref_index`
- `20261206141050_affiliate_postback_idempotency`
- `20261206141106_affiliate_commission_conversion_unique`
- `20261206150920_create_affiliate_applications_registry`
- `20261206162400_index_tasks_opportunity_fk`
- `20261206163622_revoke_anon_access_affiliate_tables`
- `20261206164200_restrict_private_helper_function_execute`
- `20261206165714_create_user_financial_profile_and_payout_routes`
- `20261206170700_create_user_affiliate_payout_profiles`
- `20261206170926_add_unique_user_partner_payout_profiles`
- `20261206171051_scope_affiliate_payout_instrument_to_owner`

Repository-only unapplied migration:
- `20261207100000_user_demo_workspaces`

## Failure diagnosis

The Supabase development branch reports migration reconciliation failure: remote migration versions are not found in the local migrations directory. The observed logs previously recorded `Remote migration versions not found in local migrations directory`.

This is a source/provenance mismatch. The available evidence does not establish that any SQL statement in those missing migrations failed. The branch must not be reset or rebased as a shortcut.

## Recovery order

1. Search the original deployment workspace, build artifacts, operator backups, and source-control remotes for the exact eight original SQL files.
2. For each recovered file, verify the exact version, filename, content hash, commit/deployment provenance, dependencies, and correspondence to the current Production catalog.
3. Do not synthesize replacement files under the original historical version identifiers.
4. If originals cannot be recovered, produce a separately reviewed schema-baseline/reconciliation plan from a complete catalog snapshot. Clearly mark it as a new baseline, not as historical source recovery.
5. Rehearse the chosen approach in a disposable database or an explicitly cost-approved isolated branch only after confirming its cost and migration behavior. The current failed branch is not a clean staging environment.
6. Validate schema, functions, triggers, indexes, grants, RLS policies, default privileges, and data invariants against Production read-only snapshots.
7. Reconcile the unapplied `20261207100000_user_demo_workspaces` migration independently; do not assume it is safe to apply merely because it exists in Git.
8. Only after review and explicit approval may any branch reset/rebase, migration application, Production change, or deployment be considered.

## Explicit prohibitions

- Do not mark missing versions as applied.
- Do not create empty/placeholder SQL files to satisfy the migration CLI.
- Do not edit Supabase migration history manually.
- Do not reset/rebase the existing `main` development branch.
- Do not apply the repository-only workspace migration to Production.
- Do not reconstruct a historical migration by guessing from current schema state.
- Do not create a new Supabase project or branch without cost disclosure and explicit approval.

## Exit criteria

Migration provenance recovery is complete only when all 20 Production ledger entries have either:
- their verified original SQL source in the canonical repository with matching version and reviewed hash; or
- a separately approved, documented baseline/reconciliation treatment that does not falsely claim to reproduce historical migrations.

Until then, staging migration execution and tenant/affiliate Production rollout remain NO-GO.

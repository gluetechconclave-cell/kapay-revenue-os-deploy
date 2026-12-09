# Supabase migration provenance audit — 2026-12-08

## Scope and safety

Read-only comparison of:
- Existing Supabase project `oliyosohbvroweyywzhf` migration history.
- Git-tracked files under `supabase/migrations/` at canonical repository branch `feature/affiliate-workspace-ui-v1`, commit `f669824aa4896a92583f2d49c3808c0a2ad63541`.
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

The canonical branch's current tree at `f5a2bd9b16158041838a2a0047fed4db0974bbe2` still contains 13 migration files. The same core set was checked in `main`, `backup/pre-ux-2026-12-07`, `feature/affiliate-click-ingestion-v2`, `feature/admitad-publisher-sync-v1`, and `feature/affiliate-enrollment-attribution-v1`; none of those snapshots contains the eight missing versions. The parked starter repository's `audit/supabase-and-app-baseline` branch also contains no SQL migration files.

A directory-level Git history query for `supabase/migrations` on `backup/pre-ux-2026-12-07` returns migration-file history beginning at 2026-12-06 14:02 UTC. It includes later migration add/rename/delete commits, but no tracked-file history for the eight missing version identifiers. This is stronger evidence than checking only the current branch/path. It indicates that these eight migration files were not committed in the inspected repository history; it does not prove whether they were executed through Supabase SQL Editor, another repository, or another deployment workspace. Their original SQL bodies are not currently recoverable from the inspected Git snapshots/history.

## Interpretation

This is a migration provenance and reproducibility gap. A new read-only inspection of the Supabase unified logs now provides the concrete development-branch failure:

```text
2026-12-08 02:15:01–02:16:19 UTC
ERROR Remote migration versions not found in local migrations directory.
2026-12-08 09:55:51 UTC
ERROR Remote migration versions not found in local migrations directory.
```

The messages originate from the Supabase branch executor for development branch `main` (branch ID `68a105b1-b8cf-4bc3-a996-b49dd6a967f3`). This is a migration-version reconciliation failure, not evidence of a SQL statement failing during execution. The eight Production versions listed above are absent from the checked-in local migration directory and are the concrete mismatch to resolve. The log message does not enumerate each missing version, so the one-to-one relationship is strongly supported by the 20-versus-13 inventory but should not be represented as a separate executor-generated list.

The exact executor error is now known. No PostgreSQL SQLSTATE or failing SQL statement was emitted in these workflow logs, because the executor stopped at local/remote migration version reconciliation.

The repository cannot currently reproduce the complete Production migration history from its tracked migration files. Do not attempt to repair this by creating empty placeholder migrations, guessing SQL from object names, changing version history, or applying the pending demo migration.

## Safe remediation sequence

1. Obtain authoritative source copies of the eight missing SQL migrations from the original deployment workspace, a verified backup, CI artifact, or other source of record. Do not infer their contents from the names.
2. Compare each recovered SQL file with the live Production schema/catalog and the exact applied migration version. Preserve original version identifiers and content provenance.
3. Create a read-only schema/migration diff for Production versus the failed development branch. Confirm whether the branch's migration ledger has partial versions or schema objects from failed execution.
4. Identify the first failed version and exact error using a newly available supported diagnostic source; do not repeat the same unavailable historical-log request.
5. Rehearse recovery on a disposable database or new isolated branch only after the migration provenance is complete and the recovery plan is reviewed.
6. Only after explicit approval may a controlled branch repair be attempted. No Production migration or destructive branch operation is implied by this audit.

## Additional current Supabase linter findings

The read-only project issue check currently reports two warnings:
- Auth leaked-password protection is disabled. This is a Supabase Auth security setting; no Auth configuration was changed.
- `public.affiliate_payout_routes` has overlapping permissive SELECT policies for authenticated users: `DIR06 editors manage payout routes` and `DIR06 members read payout routes`. This is a policy-performance warning. Do not combine or alter policies in Production without first reviewing their effective OR semantics and role matrix.

Read-only policy inspection confirmed the exact overlap:
- `DIR06 editors manage payout routes` is `FOR ALL`, using `private.can_edit_direction(direction_id)` for both USING and WITH CHECK.
- `DIR06 members read payout routes` is `FOR SELECT`, using `private.has_direction_access(direction_id)`.

The helper definitions show that `can_edit_direction` implies `has_direction_access`: admins satisfy both, while non-admin editors must have a direction membership plus a `direction_manager` or `specialist` role. The most conservative performance fix is therefore to replace the broad `FOR ALL` policy with separate INSERT, UPDATE and DELETE policies, retaining the existing member SELECT policy. A review-only SQL draft is stored at `docs/sql/AFFILIATE-PAYOUT-ROUTES-POLICY-PERFORMANCE-DRAFT.sql`; it ends in ROLLBACK and is not applied anywhere. Before rollout, contract tests must cover admin, direction_manager, specialist, ordinary direction member and non-member behavior.

These findings are separate from the migration executor failure. They should be addressed through reviewed configuration/policy changes after the migration source-of-truth is restored.

## Release gate

**NO-GO for migration rollout and tenant/RLS cutover.** The Production project remains healthy, but migration reproducibility and the development branch's failed state are unresolved. All CRM tenant SQL remains review-only outside `supabase/migrations/`.


## Follow-up validation — 2026-12-08

- Added isolated PostgreSQL 17 role-matrix coverage at `tests/affiliate-payout-routes-rls-contract.sql`.
- The contract exercises administrator, direction manager, specialist, ordinary direction member and non-member behavior. It checks read/write separation and verifies that a specialist cannot move a payout route into another direction.
- The Tenant RLS contract workflow passed on commit `52baac54b7994cd23c5b30518ce6e8d2d89b547a` before the additional cross-direction UPDATE assertion was added. The expanded contract, including the cross-direction UPDATE denial, then passed on commit `8b5930e9d73d418d0d5466692706a81f9edd35a9` (workflow run `48084638455`).
- React TypeScript, ESLint, unit tests, production build and React app quality gate passed on `52baac54b7994cd23c5b30518ce6e8d2d89b547a`. Browser tests were still running at the time of that check. The separate release browser/endpoint smoke job subsequently completed successfully.
- No Supabase migration source has been recovered. Additional GitHub code searches for four of the missing migration identifiers returned no results. This does not rule out uninspected external backups or deployment workspaces.
- The eight migration source files remain a hard release blocker. No migration ledger, Production schema, Auth setting, RLS policy, database data, Cloudflare Worker, DNS, secret, or Production deployment was changed.


## Follow-up validation — 2026-12-09

A fresh read-only Supabase API check confirms that the underlying provenance blocker remains unchanged:

- Project `oliyosohbvroweyywzhf` is still `ACTIVE_HEALTHY`, PostgreSQL `17.12.0.002`, region `ap-southeast-1`.
- Production migration history still contains the same 20 versions listed by Supabase.
- The eight missing source versions listed above remain present in the remote migration ledger.
- The only development branch remains `main`, status `MIGRATIONS_FAILED`, `with_data=false`, preview project `ACTIVE_HEALTHY`.
- Fresh GitHub commit searches scoped to the canonical repository for `20261206063838_initial_revenue_os_core` and `20261206134645_create_affiliate_revenue_engine` returned no commits.

This recheck confirms that the mismatch has not self-resolved. It does not reveal the missing SQL bodies or the exact statement that originally created the live schema. No SQL was executed against Supabase in this recheck; only project, migration-ledger and branch metadata were read.

### Recovery decision

Do not create a synthetic baseline migration yet. First seek the original deployment workspace/export and verified backups. If the originals cannot be recovered, the alternative must be a separately reviewed baseline/reconciliation project built from a complete catalog snapshot, with explicit mapping to the existing remote ledger and a disposable rehearsal. It must not rewrite the Production migration ledger or claim historical source recovery.

**Release gate remains NO-GO.** No migration, branch reset, schema change, Auth setting, RLS policy, data, Worker, DNS, secret or deployment was modified.

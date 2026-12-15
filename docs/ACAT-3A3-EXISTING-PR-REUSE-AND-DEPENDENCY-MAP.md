# ACAT 3A.3 — Existing PR Reuse and Integration Dependency Map

**Date:** 2026-12-14  
**Repository:** `gluetechconclave-cell/kapay-revenue-os-deploy`  
**Mode:** read-only inventory of changed-file manifests and existing review artifacts.  
**Policy:** reuse before rebuild; no PR state, branch, merge or deployment changed.

## 1. Executive decision

The repository already contains substantial integration design and implementation work in the open Draft PR stack. The correct next move is not to create a parallel event bus, affiliate gateway, provider adapter or tenant registry. It is to reconcile and complete the existing work.

The strongest existing sources are:
- PR #11: broad workspace/tenant, CRM, finance, audit, release and domain-governance foundation;
- PR #13: trusted affiliate click ingress;
- PR #14: provider-specific postback verification;
- PR #16–#18: catalogue ownership, enrollment-aware postback and atomic ingestion contracts;
- PR #19–#20: Admitad provider adapter and sync runtime;
- PR #21: cross-cutting compatibility/security audit and additional atomic-ingestion/ledger work.

PR #21 already contains migration-provenance audits, affiliate ingress compatibility findings, postback atomic-ingestion design, Rewardful ledger reviews and CRM/RLS remediation work. Those artifacts must be read and reconciled before any new implementation is proposed.

## 2. Existing work by capability

| Capability | Existing artifact | Reuse decision |
|---|---|---|
| Product/domain registry and ecosystem governance | PR #11: G61, G54, G36 and E2E acceptance artifacts | Reuse; do not create another registry or release graph. |
| Trusted affiliate click ingress | PR #13 and PR #21 worker, tests and schema compatibility audit | Reconcile shared files and live schema before enabling. |
| Provider signature verification | PR #14 shared verification helper and tests | Reuse provider-specific verification; confirm exact provider contracts and timestamp/replay behavior. |
| Workspace affiliate ownership | PR #16 | Reuse schema/contract boundaries; preserve direction/workspace isolation. |
| Enrollment-aware postback | PR #17 | Reuse contract and compatibility requirements. |
| Atomic enrollment attribution | PR #18 SQL draft and tests | Treat as review-only; requires workspace-aware schema not proven in Production. |
| Admitad adapter | PR #19 | Reuse mapper and tests; PR #19 overlaps PR #20 on common files. |
| Admitad sync runtime | PR #20 | Reuse scheduler and cursor contracts; provider remains disabled pending staging and credentials approval. |
| Cross-cutting affiliate/CRM hardening | PR #21 | Reuse audits, SQL drafts and concurrency tests; do not assume draft SQL is deployable. |

## 3. File-overlap and dependency risks

### PR #13 ↔ PR #21
Shared paths include:
- `cloudflare/affiliate-click-ingress/worker.ts`
- `cloudflare/affiliate-click-ingress/worker.test.ts`
- `supabase/functions/affiliate-click/affiliate-click-core.test.ts`
- `docs/CLOUDFLARE-AFFILIATE-CLICK-INGRESS.md`

PR #21 additionally includes a dedicated ingress schema-compatibility audit. Do not merge or independently reimplement either worker path until their contracts are reconciled against live `affiliate-click` v1 and current Production schema.

### PR #19 ↔ PR #20
Shared paths include:
- `.github/workflows/affiliate-click-check.yml`
- `.github/workflows/affiliate-enrollment-postback-contract.yml`
- `.github/workflows/affiliate-postback-check.yml`
- `docs/ADMITAD-PUBLISHER-SYNC-DECISION.md`
- `supabase/functions/_shared/admitad-action-mapper.ts`
- `supabase/functions/_shared/admitad-action-mapper.test.ts`

These PRs form a dependency stack, not two independent patches. Reconcile their base/head commits and preserve a single canonical mapper and workflow definition.

### PR #11 ↔ PR #21
PR #11 contains the broad tenant foundation and extensive access/finance/governance contracts. PR #21 contains later CRM/RLS reviews, remediation drafts and frontend access changes. Review the later findings against the original contracts; do not treat the presence of tests in one PR as proof that the other PR's full dependency stack is ready.

### PR #16 → PR #17 → PR #18 → PR #21
The logical order is:
1. catalogue and workspace ownership;
2. enrollment-aware postback contract;
3. atomic enrollment attribution;
4. later compatibility, concurrency and provider-ledger hardening.

This order is a design dependency, not approval to merge. Each stage depends on the exact base commit and schema prerequisites of its predecessor.

## 4. Supabase migration recovery — reuse the existing audit

PR #21 already includes:
- `docs/SUPABASE-MIGRATION-PROVENANCE-AUDIT-2026-12-08.md`
- `docs/SUPABASE-MIGRATION-PROVENANCE-RECOVERY-REGISTER-2026-12-09.md`

Those artifacts document a more complete historical inventory than a single-path probe: 20 Production ledger versions, 13 repository migration files, 8 applied versions without tracked source in the canonical repository, and one repository-only unapplied migration. They also record the branch executor error: remote migration versions were not found in the local migrations directory.

This means the current blocker is not a routine failed SQL statement. It is a migration source-of-truth and reproducibility gap. Recover the original SQL from authoritative backups/workspaces or prepare a separately reviewed baseline/reconciliation strategy. Never fabricate placeholder files or rewrite migration history.

## 5. Postback design — reuse the existing atomic-ingestion contract

PR #21 already defines a stronger target:
- HTTPS POST with provider-native signature headers;
- raw-body signature verification before JSON parsing;
- provider-specific credentials and timestamp/replay validation;
- stable provider event IDs and payload digest;
- one transactional database ingestion operation;
- tenant/workspace attribution derived from the persisted click graph;
- duplicate same-body events as no-op;
- same event ID with changed body as conflict;
- atomic receipt, conversion and commission writes.

PR #18 contains a workspace-enrollment-specific atomic SQL draft. It explicitly depends on columns/tables and constraints not established in the current Production schema. It must remain review-only until migration provenance and staging prerequisites are resolved.

## 6. Recommended reconciliation sequence

1. Freeze new parallel implementation in the overlapping affiliate ingress/postback/Admitad areas.
2. Capture exact PR head/base SHAs, draft status and CI for PRs #11 and #13–#21.
3. Build a dependency graph from actual base branches and changed-file intersections.
4. Read the PR #21 compatibility and migration-provenance audits as the latest cross-cutting review inputs.
5. Compare the current live Edge Function source hashes with the intended candidate implementation.
6. Reconcile each contract against the current Production schema and the Supabase migration recovery register.
7. Select one canonical implementation path per capability.
8. Run only offline/isolated contract tests until a clean staging database is available.
9. Request explicit approval before any merge, migration, provider activation, secret change or production routing.

## 7. Exit criteria

- No duplicate implementation for a capability.
- Every selected PR has a known base/head SHA and dependency order.
- Shared files have one reconciled final version.
- Candidate code matches documented live-schema prerequisites.
- Offline contract tests pass.
- Production and provider activation remain disabled until separate approval.

**Conclusion:** the project already contains the raw material for a much stronger integration fabric. The leverage comes from consolidation, dependency-aware delivery and proof of compatibility—not from multiplying APIs, Workers or repositories.

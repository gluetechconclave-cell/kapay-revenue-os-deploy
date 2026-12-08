# G36 — staging release readiness

**Decision:** NO-GO for live schema changes or deployment.
**Scope of this stage:** documentation, dependency sequencing and a read-only catalog preflight.
**Target branch:** `feature/tenant-data-mapping`

## Executive status

G36 consolidates the G1–G35 architecture and contract work into a controlled release gate. It does not convert draft SQL into migrations and does not assert that the live Supabase schema is tenant-ready.

| Area | Status | Evidence / remaining work |
|---|---|---|
| Workspace identity | Design/contract only | No live workspace tables or signup provisioning |
| Membership lifecycle | Design/contract only | No live membership tables, email provider or durable rate-limit configuration |
| CRM tenant boundary | Blocked | Existing broad authenticated SELECT and direction-agnostic writes need replacement after staging proof |
| Sales/operations ownership | Mapping/contract work | Live tenant columns and composite FKs absent |
| DIR-06 affiliate legacy | Restricted | 100 records lack reliable ownership provenance; explicit row-level review required |
| Affiliate click/gateway | Code/contracts only | Worker and Edge Function not deployed; HMAC secrets and binding absent |
| Conversion webhook | Contract/draft only | No provider selected; no live inbox or processor |
| Finance ownership | Blocked | No workspace ownership keys; keep personal financial data user-scoped |
| Commission terms | Draft/contract only | No immutable terms snapshots in live schema |
| Payout lifecycle | Draft/contract only | No live payout processor or payment execution |
| Refund/chargeback | Contract only | No live immutable adjustment ledger |
| Commission recovery | Contract only | No live recovery ledger or reviewer workflow |
| Settlement reconciliation | Contract only | No official provider statement importer; match is evidence, not payment |
| Audit | Contract/docs only | Producers and read model not installed in Supabase |
| Application workspace UI | Feature-flagged | Must remain disabled until real staging RLS and browser integration tests pass |

## Required release sequence

1. Capture a fresh baseline of schema objects, ownership, grants, RLS policies, triggers, functions, views, extensions and Auth configuration.
2. Resolve the failed Supabase development branch or provision an approved isolated staging database. Do not reset the existing failed branch.
3. Apply and validate workspace identity in staging; preserve the existing profile trigger.
4. Apply membership lifecycle, rate-limit and audit foundation; test invitation lifecycle and final-owner protection.
5. Add tenant ownership and composite relationships in dependency order; prove every backfill with source evidence.
6. Keep ambiguous DIR-06 records restricted; do not publish or attribute them to a customer by inference.
7. Add affiliate event and finance contracts only after tenant ownership exists.
8. Validate callback signatures, idempotency, leases, concurrency, payout transitions, adjustments and reconciliation in staging.
9. Run two real Auth accounts through browser/PostgREST RLS tests, including cross-workspace denial, role matrix, revocation and personal finance privacy.
10. Rehearse rollback from a known snapshot; record recovery time and data-integrity checks.
11. Enable only the specific app module whose database and browser gates passed.
12. Obtain separate explicit approval before any Production change.

## Preflight pass criteria

A live staging candidate must satisfy all of the following:

- Required schemas, tables, columns, constraints, indexes, functions and triggers exist in the expected versions.
- Workspace identity is internally consistent: one active owner membership per personal workspace, no orphan memberships, no duplicate personal workspaces.
- Every tenant-owned table has a non-null workspace key where required, RLS enabled and FORCE RLS reviewed; no browser grant bypasses the intended boundary.
- All workspace-owned foreign keys are tenant-safe composite relationships; shared catalog and Auth/user-owned relationships are explicitly classified.
- CRM policies are workspace-scoped and direction-aware; no broad authenticated SELECT or any-direction write policy remains.
- No ambiguous legacy affiliate rows are visible to ordinary users.
- Finance ownership is verified; personal payout/tax/instrument tables remain user-scoped.
- Private helpers use fixed search_path, strict identity checks and narrow execute grants; SECURITY DEFINER functions are reviewed.
- Audit is append-only and redacted; event producer coverage is complete for enabled operations.
- Edge Functions and Workers have verified secrets/configuration without exposing values; rate limiting is available and fails closed.
- Provider callback and statement schemas are documented; duplicate, replay, conflict, reversal and discrepancy paths tested.
- Two-user staging tests and browser smoke tests pass against the actual staging project.
- Backup/restore and stage-specific rollback rehearsal pass.

The G36 SQL file is an inventory report, not a pass/fail migration and not an authorization mechanism. A green catalog inventory alone cannot authorize release.

## Operational gates

### Before migration
- Confirm target project ref and environment identity.
- Confirm backup/restore point and recovery owner.
- Freeze schema-affecting deploys.
- Compare the exact migration diff with the approved dependency graph.
- Verify all referenced tables/columns and migration ordering.
- Confirm migration lock and maintenance/traffic plan.
- Obtain explicit approval for the target environment and exact migration set.

### After migration
- Re-run the read-only preflight and compare before/after snapshots.
- Verify Auth signup, profile trigger and workspace provisioning.
- Run role matrix and two-account RLS tests.
- Verify grants, policies, function EXECUTE privileges, triggers and exposed schemas.
- Verify no cross-workspace FK, orphan, duplicate or unowned row.
- Check audit event creation and redaction.
- Run browser smoke tests against staging.
- Confirm rollback readiness before enabling any feature flag.

## Rollback and incident response

- Stop rollout and disable the affected feature flag before database recovery.
- For additive schema failures, prefer forward-fix unless the stage-specific rollback has been rehearsed and data loss is demonstrably impossible.
- Never drop tenant columns, audit history, inbox rows, payout events or adjustment ledgers automatically.
- For ownership errors, suspend affected workspace access and quarantine records; retain mapping evidence and decision history.
- For callback incidents, pause intake/processing and preserve immutable digests and provider event identities.
- For financial discrepancies, stop automatic processing and require reviewed compensating entries. Never edit settled payout or ledger history in place.
- Restore from a verified backup only under an approved incident procedure; record the recovery and rerun all integrity gates.

## Current release blockers

- Supabase dev branch `main` remains `MIGRATIONS_FAILED`.
- No free isolated Supabase staging database is available; the quoted branch is paid.
- No live workspace schema or tenant columns are installed.
- CRM cross-tenant policy risk is unresolved.
- DIR-06 ownership is unresolved for 100 affiliate records.
- Finance ownership/composite tenant keys are absent.
- Provider, official statement format and email delivery provider are not selected.
- HMAC secrets, Cloudflare rate-limit binding and live callback endpoints are not configured.
- Live audit producers, two-account RLS tests and browser-to-Supabase tests are absent.

## Scope boundary

This package changes no Supabase objects or data, Auth settings, Cloudflare configuration, secrets, Pages deployments, financial records or paid resources. The PR must remain Draft and unmerged until the owner reviews the release design and separately approves any live action.

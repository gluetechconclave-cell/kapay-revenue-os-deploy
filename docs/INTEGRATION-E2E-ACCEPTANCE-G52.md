# G52 — Cross-module integration and end-to-end acceptance matrix

**Status:** test specification committed; not represented as an executed test run.
**Branch:** `feature/tenant-data-mapping`
**Decision:** GO for isolated synthetic staging tests; NO-GO for production cutover, live provider callbacks, real commission approval or payout.

## Purpose

Prove that KAPAY Revenue OS modules work as one coherent system while preserving direction boundaries, future workspace isolation, event idempotency and financial state transitions.

This is a test contract, not evidence that the hosted application has passed the scenarios. No live customer or financial records are used.

## Test environment requirements

- Disposable Supabase-compatible staging project with a documented schema/migration baseline.
- Synthetic identities for at least two independent users, two workspaces and distinct roles.
- Synthetic directions, accounts, contacts, leads, opportunities, tasks, activities and delivery projects.
- Synthetic campaigns, offers, clicks, conversions, commission terms, commission snapshots, expenses and payout records.
- Provider callbacks replaced by signed local fixtures; no live provider secrets.
- Commit-pinned React build and browser test target.
- Database reset/seed scripts must be deterministic and must never point to Production.
- Staging URL, project ref and environment marker must be asserted before every destructive test.

## End-to-end scenario matrix

| ID | Scenario | Required assertion |
|---|---|---|
| E2E-01 | Lead → opportunity → task → activity | Relationship integrity, correct direction and audit trail |
| E2E-02 | Won opportunity → delivery project | Project links to the correct account/opportunity; pipeline value is not cash revenue |
| E2E-03 | Campaign → click → conversion | Valid attribution, campaign/offer relationship and idempotency |
| E2E-04 | Duplicate provider event | Exactly one accepted ledger event and one downstream calculation |
| E2E-05 | Late conversion / replay | Deterministic attribution window and replay-safe result |
| E2E-06 | Conversion reversal/refund | Reversal is append-only; original evidence is preserved |
| E2E-07 | Approved commission | Immutable terms version and immutable calculation snapshot |
| E2E-08 | Concurrent approval attempts | Exactly one valid state transition; no double approval |
| E2E-09 | Commission → payout batch | Only eligible approved unpaid liabilities can be included |
| E2E-10 | Settlement evidence | Payout becomes settled only with trusted settlement evidence |
| E2E-11 | Two workspace users | No cross-workspace read/write through UI, API, RPC or nested relations |
| E2E-12 | Suspended membership | Access is revoked server-side; cached data is not shown after switch |
| E2E-13 | Role matrix | Viewer, operator, finance and admin actions match explicit grants |
| E2E-14 | Personal payout profile | Visible only to the owning user; never exposed in workspace analytics |
| E2E-15 | Direction switch | All queries, mutations and cached results respect selected direction |
| E2E-16 | Dashboard reconciliation | Aggregates reconcile to synthetic source events and ledger states |
| E2E-17 | Missing/stale source data | Dashboard labels freshness and suppresses misleading recommendations |
| E2E-18 | Export and audit | Exports are role-gated and sensitive access is auditable |

## Required security assertions

- Every tenant-owned row is authorized by server-side membership and role checks.
- Direct PostgREST calls cannot bypass policies by omitting or changing UI filters.
- Cross-tenant composite foreign keys reject mismatched parent/child relationships.
- Client-provided `created_by`, owner, workspace or direction identifiers are not trusted as authorization.
- Service-role credentials never enter browser bundles, logs or test fixtures.
- Security-definer functions have fixed safe search paths, narrow grants and explicit actor checks.
- RLS behavior is tested under real authenticated JWT claims, not only SQL editor/service-role context.
- Cache switching, browser back/forward, multiple tabs and stale sessions do not leak data.
- Audit records contain actor, action, target, timestamp and correlation ID without secrets or payment instrument data.

## Financial invariants

1. Click and provider event ingestion is idempotent.
2. One accepted conversion cannot create duplicate approved commission.
3. Commission calculation references an immutable terms version and input snapshot.
4. Approval and revocation are append-only, actor-attributed state transitions.
5. A payout cannot include a commission twice.
6. Settled totals cannot exceed eligible approved liabilities.
7. Reversal and refund effects are represented explicitly; historical evidence is not overwritten.
8. Cash collected, accrued revenue, approved commission, payable liability and settled payout remain separate measures.
9. Cross-currency aggregation requires an explicit rate source and timestamp.
10. Synthetic tests must never call real payment APIs or create payable external transactions.

## Analytics acceptance

For each KPI, compare dashboard output with an independently calculated fixture oracle. Include zero denominator, missing currency, late event, duplicate event, reversal, timezone boundary, and stale source cases. Verify formulas and status inclusion rules from the G51 metric contract.

## Execution and release gates

**Gate A — environment:** verify staging project ref and explicit non-production marker; abort if missing or unexpected.

**Gate B — migration:** apply reviewed migrations to disposable staging only; capture schema diff and rollback/recovery rehearsal.

**Gate C — database:** run SQL contract tests, RLS/JWT matrix, concurrency and idempotency tests.

**Gate D — application:** run lint, typecheck, unit tests, browser tests and accessibility checks against the same commit.

**Gate E — reconciliation:** compare synthetic event, commission, payout and KPI oracles; all unexplained variance blocks release.

**Gate F — evidence:** retain commit SHA, migration versions, test logs, environment marker, known limitations and reviewer sign-off.

**Gate G — approval:** request explicit authorization before any Production migration, flag enablement, real provider integration, credential change or payout execution.

## Failure policy

Any cross-tenant read/write, duplicate financial effect, missing immutable evidence, unexplained reconciliation variance, secret exposure or environment ambiguity is a hard blocker. Do not downgrade these to warnings.

## Current limitations

- The existing hosted Supabase project does not yet have verified workspace identity/membership schema and tenant ownership keys on CRM, Operations or affiliate finance tables.
- Existing PRs are drafts; their presence is not evidence of merged or deployed functionality.
- G51 is a metric blueprint, not an active analytics pipeline.
- No staging project with a verified baseline was established during this documentation stage.
- No end-to-end suite was executed by this commit.

## Change log

- Documentation-only G52 integration acceptance matrix.
- No schema changes, test data writes, migrations, real provider calls, secrets, external communications, payout actions, Cloudflare configuration, Production deployment or paid resources.

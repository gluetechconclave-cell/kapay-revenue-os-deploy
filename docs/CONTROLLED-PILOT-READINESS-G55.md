# G55 — Controlled pilot readiness and operator acceptance protocol

**Status:** pilot protocol prepared; no pilot has been launched.
**Branch:** `feature/tenant-data-mapping`
**Decision:** NO-GO for real-user or Production pilot until every mandatory gate is evidenced and explicitly approved.

## Pilot objective

Validate that KAPAY Revenue OS solves real operator workflows safely and predictably before public launch. The first pilot is a controlled usability and workflow validation, not a financial beta and not permission to process live payouts.

## Pilot cohorts

Start with one internal owner/operator using synthetic data. Then, only after security gates pass, invite a very small number of consenting test users in an isolated non-production workspace. Do not use real customer, tax, payout or payment-instrument data. Do not promise production-grade availability.

## Entry gates

1. Named pilot owner and accountable incident contact.
2. Exact application commit, schema version and deployment URL recorded.
3. Verified disposable staging Supabase project; never infer staging from a preview URL.
4. Workspace membership, ownership mapping, RLS and composite relationships implemented and independently tested.
5. Separate test identities for each role and workspace.
6. G52 E2E matrix passes against staging with synthetic fixtures.
7. G51 KPI calculations reconcile to synthetic oracle data.
8. No unresolved critical/high security findings.
9. Backup/restore and rollback rehearsed in a disposable environment.
10. Privacy notice, data handling scope, retention and support process disclosed to participants.
11. Free-tier/resource limits and any optional third-party costs disclosed.
12. Explicit written approval before any external participant is invited.

## Pilot scope

Allowed:
- onboarding and role assignment using synthetic data;
- CRM records and pipeline workflows with synthetic entities;
- campaign setup and attribution simulations;
- dashboards calculated from synthetic event fixtures;
- automation recommendations in suggestion-only mode;
- data export/import round-trip using synthetic records;
- usability feedback and bug reporting.

Excluded:
- real payment processing or payout execution;
- storing real tax/payment credentials;
- live affiliate provider callbacks or production network credentials;
- automated external messages or applications;
- real customer lists or production CRM migration;
- automatic budget changes or financial approvals;
- production tenant cutover.

## Success metrics

Measure, do not assume:
- task completion rate by workflow;
- time-to-complete for onboarding and core tasks;
- user-reported clarity and trust;
- workflow error and recovery rate;
- data export/import success;
- dashboard reconciliation variance;
- permission-denial correctness and cross-workspace isolation;
- application error rate and performance;
- support burden per pilot user;
- free-tier resource consumption.

Set numeric thresholds with the owner before recruitment; do not manufacture baseline values or success claims.

## Feedback and incident handling

- Collect the minimum feedback necessary; avoid secrets and personal financial data.
- Every issue records severity, affected version, reproducible steps and synthetic evidence.
- Security/privacy incidents immediately pause the pilot and trigger access review.
- Data leakage, cross-tenant access, unauthorized financial transition or secret exposure is an automatic stop condition.
- Provide a participant exit path and data export/deletion procedure consistent with retention obligations.
- Publish known limitations and resolution status; do not conceal failures.

## Go / no-go review

**GO** only when all entry gates pass, the owner approves the participant list and scope, and the release commit is pinned.

**PAUSE** for non-critical defects that undermine usability, clarity or reliability.

**STOP** for any security boundary failure, unexplained financial result, unauthorized action, data loss or unexpected cost.

**EXIT** after the agreed pilot window with a written outcome report, defect disposition and recommendation: iterate, expand or cancel.

## Current status

- No verified disposable staging Supabase environment has been established in this work.
- Tenant ownership/RLS for CRM, Operations and affiliate finance data remains a blocker.
- G51 KPI blueprint, G52 test matrix, G53 release controls and G54 open ecosystem governance are documentation artifacts, not deployed capabilities.
- Existing related PRs remain drafts; no merge or deployment is implied.
- No pilot participants have been invited and no real-user data has been collected.

## Change log

- Documentation-only G55 controlled pilot protocol.
- No accounts, participants, production settings, database records, migrations, secrets, external provider calls, payouts, paid services or deployments were changed.

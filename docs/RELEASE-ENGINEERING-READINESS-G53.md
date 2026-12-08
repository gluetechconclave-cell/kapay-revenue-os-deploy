# G53 — Release engineering, observability and operational readiness

**Status:** release-readiness specification committed; no production release or live infrastructure changes.
**Branch:** `feature/tenant-data-mapping`
**Decision:** NO-GO for Production release until the gates below are evidenced and approved.

## Release principles

- One reviewed commit SHA must identify source, build artifact, migrations and test evidence.
- Draft pull requests are not releases; merge and deploy are separate controlled events.
- Production branch and environment remain protected.
- No paid plan, paid action, external provider activation or irreversible operation without explicit approval.
- Existing GitHub, Cloudflare Pages and Supabase are reused; do not create duplicate infrastructure.
- Preview deployments must use non-production credentials and synthetic data.

## Pipeline stages

1. **Source control:** branch protection, required review, signed/traceable commits where available, dependency lockfile and secret scanning.
2. **Static validation:** formatting, lint, TypeScript, unit tests, dependency and license review.
3. **Build:** reproducible React production build; record toolchain versions and artifact checksum.
4. **Database validation:** migration ordering, clean-database replay, schema diff, SQL contract suite and rollback/forward-recovery rehearsal in disposable staging.
5. **Security:** dependency audit, secret scan, RLS/JWT integration tests, role matrix, browser bundle scan for privileged keys.
6. **Preview:** Cloudflare Pages preview tied to exact PR commit, with non-production Supabase endpoint and publishable key.
7. **Acceptance:** browser smoke, accessibility, mobile/responsive, performance and G52 E2E evidence.
8. **Release approval:** named reviewer accepts known limitations, data migration plan, backup/restore evidence and rollback decision.
9. **Production:** only after explicit user approval; no automatic promotion from feature branches.

## Environment separation

| Environment | Data | Credentials | Allowed use |
|---|---|---|---|
| Local/dev | Synthetic | Dev-only | Feature work |
| Preview | Synthetic | Preview-only | PR review |
| Staging | Synthetic or formally anonymized | Staging-only | Integration, migration and security tests |
| Production | Real business data | Production-only | Approved live operations |

Never copy Production data into Preview or Staging without a documented lawful basis, minimization, anonymization and explicit approval. Never place service-role or provider secrets in Vite `VITE_*` variables or client bundles.

## Database migration safety

- Every migration has an owner, purpose, preconditions, expected lock/impact, validation query and recovery path.
- Prefer additive, backward-compatible expand → migrate → contract changes.
- Backfills are deterministic, resumable, observable and idempotent.
- Verify row counts and relationship integrity before and after; do not auto-assign ambiguous legacy ownership.
- Do not run tenant cutover until workspace membership and all related ownership keys/RLS are deployed and tested.
- Finance and payout tables require reconciliation and maker-checker review before any cutover.
- Migration rollback must not destroy user-created data; use forward-fix when reversal is unsafe.

## Observability and operational controls

Minimum signals:
- application availability and error rate;
- API latency and failure rate by endpoint class;
- database connection saturation, slow queries and pool health;
- failed jobs, webhook signature failures and retry backlog;
- provider ingestion lag and duplicate/replay rate;
- reconciliation variance and financial state-transition failures;
- stale analytics freshness and failed quality checks;
- auth failures, suspicious access denials and privilege escalation attempts.

Logs must be structured and correlation-ID based. Redact tokens, secrets, personal payment/tax data and sensitive customer payloads. Define retention and access before enabling verbose logs. Free-tier observability must respect provider limits and must not silently incur charges.

## Backup and recovery

- Confirm Supabase backup/PITR availability and plan-specific retention before claiming recovery objectives.
- Export schema and migration history; store recovery instructions in restricted repository documentation without secrets.
- Rehearse restore into a disposable target and validate application compatibility.
- Define and approve RPO/RTO targets with the project owner; do not invent them.
- Verify Cloudflare deployment rollback path and preserve the last known-good artifact/commit.
- Test restore and rollback before first production tenant migration or financial workflow activation.

## Release checklist

- [ ] PR is non-draft, reviewed and approved.
- [ ] Exact commit SHA is recorded.
- [ ] CI passes on that SHA.
- [ ] Dependency and secret scans pass.
- [ ] Build artifact is reproducible and checksum recorded.
- [ ] G52 integration and RLS tests pass in isolated staging.
- [ ] Migration plan, schema diff and recovery rehearsal approved.
- [ ] Preview uses non-production credentials and synthetic data.
- [ ] Accessibility and responsive checks pass.
- [ ] Finance reconciliation and payout safeguards pass where applicable.
- [ ] Monitoring, alert routing and incident owner are defined.
- [ ] Backup/restore and Cloudflare rollback are verified.
- [ ] User explicitly approves Production deployment and any irreversible action.

## Current verified status and blockers

- Existing GitHub, Cloudflare Pages and Supabase infrastructure is retained.
- PR #11 remains Draft; other affiliate-related work is also represented by Draft PRs.
- No evidence of a verified disposable staging Supabase project was established in G49–G52.
- The live schema remains direction-scoped without workspace ownership keys for CRM/Operations and affiliate finance entities.
- G51 is a blueprint and G52 is a test specification; neither represents deployed analytics or executed E2E tests.
- No production pipeline promotion, database migration, feature-flag change, provider credential setup, backup configuration change or payout operation was performed as part of this stage.

## Change log

- Documentation-only G53 release engineering specification.
- No live infrastructure, schema, secrets, data, deployment settings, billing, paid services or Production resources changed.

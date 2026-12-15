# ACAT 3A.35 — Live Federation Evidence Reconciliation

Status: Draft candidate. Evidence is read-only and point-in-time. No provider writes, credential changes, production deployment, merge or activation.

## Purpose

3A.34 defined the capability federation. 3A.35 adds an evidence reconciliation layer that distinguishes the availability of an assistant-side tool from an authenticated provider session, a discovered project resource, an observed deployment, a successful test, and production approval.

A green signal in one plane must never be promoted into a green signal in another plane.

## Evidence state machine

- `tool_available`: an assistant-side connector/tool is exposed.
- `account_access_observed`: a provider API call succeeded in the authorized session.
- `resource_discovered`: a named project/resource was returned by the provider.
- `observed`: a bounded fact was retrieved with source and timestamp.
- `tested`: an explicit test of the exact capability/resource succeeded.
- `production_approved`: a separately authorized release decision exists.

States are not interchangeable and must not be inferred from one another. A search returning no matching resource is `not_found_in_query`, not proof that the provider account or all projects are absent.

## Deployment planes

Track independently:
1. source repository and commit;
2. GitHub Actions workflow/check results for the exact commit;
3. Cloudflare Pages Preview build and deployment;
4. Cloudflare Worker build and deployment;
5. production Pages deployment;
6. runtime health/observability;
7. Supabase project, schema, migrations and Edge Functions;
8. Vercel project/deployment presence, when applicable.

A Pages Preview success does not imply a Worker build succeeded. CI success does not imply either was deployed. A preview deployment does not imply production approval.

## Read-only snapshot (2026-12-15, point-in-time)

### GitHub
- Repository: `gluetechconclave-cell/kapay-revenue-os-deploy`, public, default branch `main`.
- PR #65 is open, Draft, unmerged, mergeable; head `f22ef4d701fbb7273c7bd6ff51f31ea3211bd775`.
- Exact-head workflow runs: ACAT Registry Validation, Application JavaScript and Browser/Endpoint Smoke — all completed successfully.
- These are CI results, not production approval.

### Cloudflare
- Account API access observed.
- Pages project `kapay-revenue-os` is Git-connected to the same GitHub repository; production branch `main`; preview deployments enabled for all branches.
- Preview for PR #65 head `f22ef4d701fbb7273c7bd6ff51f31ea3211bd775` completed successfully. Preview URL: `https://dd9178ed.kapay-revenue-os.pages.dev`.
- Production Pages deployment observed on `main`, commit `da179f6d6084c10ac02dfa7fe75243827eac149c`. This is not the PR #65 candidate.
- Separate Cloudflare Worker named `kapay-revenue-os-deploy` exists. GitHub bot evidence for the PR #65 commit reported Worker build `Failed`, deployment state `Not deployed` (2026-12-14T13:00:12Z). Do not equate this with the successful Pages Preview.
- Worker observability metadata showed query-string redaction disabled and traces disabled for this Worker. Treat as a configuration review item; do not enable verbose traces or change configuration without a redaction and cost review.
- Other Worker resources `acat-github-observer`, `autonomous-crypto-agi-trader`, and `saas-admin-template` were visible. Their presence does not authorize reuse or cross-project data sharing.

### Supabase
- Project `kapay-revenue-os` is `ACTIVE_HEALTHY`, region `ap-southeast-1`.
- Migration ledger contains 20 entries. Ledger presence is not proof that every corresponding migration source file is present in Git.
- Active Edge Functions: `affiliate-click` v1 and `affiliate-postback` v2; both report `verify_jwt=false`. This is a security review item, not a finding of exploitability.
- Current advisor warnings:
  - leaked-password protection disabled;
  - multiple permissive SELECT policies on `public.affiliate_payout_routes`.
- Existing CRM RLS and migration-provenance blockers remain open. No schema or policy changes were made.

### Vercel and other capability providers
- Vercel connector call for project search `kapay` returned zero matching projects. Record as `not_found_in_query`; do not claim Vercel is part of KAPAY deployment.
- Exa, TinyFish and PostHog tool surfaces are available in the assistant environment, but this stage did not establish a KAPAY project-side API connection for them.
- n8n, Apps Script, Telegram, Admitad and Rewardful remain candidate domains pending resource-specific evidence and explicit authorization.

## Reconciliation rules

1. Every observation is scoped to provider, resource, commit and environment.
2. Every deployment assertion must identify deployment plane and exact source commit.
3. Missing, stale, contradictory or incomplete evidence yields `unknown` or `drift`, never healthy.
4. CI success, Pages success, Worker success, production deployment and runtime health are separate facts.
5. Provider tool availability does not prove user account linkage.
6. Project search with no result is not a global absence assertion.
7. Evidence snapshots contain no secrets, tokens, raw customer data, personal contacts or query-string values.
8. No automated repair, credential rotation, scope change, webhook activation, production deployment or database mutation is in scope.

## Next engineering priorities

- Resolve Worker source/build provenance without changing the deployed Worker.
- Inspect why the PR-triggered Worker build fails while Pages Preview succeeds.
- Review Worker query-string redaction before enabling traces or broader log retention.
- Reconcile PR #65 with parallel PR #55 and other ACAT candidates before merge.
- Address Supabase CRM RLS, migration-source provenance, Edge Function authorization and payout policy warnings as separate security workstreams.

## Stage boundary

Execution: read_only_observation  
Mutations: false  
Production approval: not_granted  
Merge: not_performed  
Deployment: no production deployment performed by this stage

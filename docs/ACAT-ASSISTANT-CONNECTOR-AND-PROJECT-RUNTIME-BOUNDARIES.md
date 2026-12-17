# ACAT — Assistant Connector Plane vs Project Runtime Plane

Status: design and read-only observation note, captured 2026-12-15. No production changes.

## Why this boundary exists

The assistant's available connector tools are not automatically integrations deployed inside KAPAY Revenue OS. A connector can be callable in the assistant session while the project has no corresponding API adapter, OAuth grant, webhook, secret binding, runtime route or durable event consumer.

ACAT therefore tracks three separate planes:

1. **Assistant Collaboration Plane** — tools available to the assistant in the current session, including authorized provider connectors. These support research, inspection and user-directed operations.
2. **Project Runtime Plane** — adapters, credentials, queues, webhooks, Workers, Edge Functions and scheduled jobs actually configured in the KAPAY infrastructure.
3. **Governance & Evidence Plane** — registry, policy decisions, provenance, freshness, approval and audit evidence that prove what happened and under which authority.

No capability may be promoted from one plane to another by inference.

## Evidence vocabulary

| State | Meaning | What it does not mean |
|---|---|---|
| tool_available | A connector/tool surface is available in the assistant session | The project uses the provider |
| account_authorized | A read-only account identity call succeeded | All account resources are visible |
| resource_discovered | A named project/resource was returned by a provider | It is configured as a KAPAY dependency |
| observed | Sanitized point-in-time facts were retrieved | The integration was functionally tested |
| contract_validated | Static schema and synthetic tests passed | A live provider request succeeded |
| integration_tested | A bounded non-production end-to-end test succeeded | Production readiness |
| production_approved | Explicit governance approval and release gates passed | Unlimited future authority |

Missing evidence is `unknown`, not healthy. Search returning no results is `not_found_in_query`, not proof of global absence.

## Read-only observations captured on 2026-12-15

### GitHub

The repository `gluetechconclave-cell/kapay-revenue-os-deploy` is accessible through the authorized GitHub connector. ACAT work is represented by multiple open Draft PRs, including parallel capability-federation, authorization/RLS, live evidence and provider-attestation workstreams. These branches are not a single integrated release. PRs remain unmerged and must be reconciled by dependency and exact-head CI.

### Cloudflare

The authenticated Cloudflare profile lookup succeeded. This proves connector account access only. It does not prove that a particular Worker script, Pages project, Git build configuration, preview endpoint or production deployment is synchronized with a GitHub branch.

The Worker build plane and Pages deployment plane must be evaluated independently. A successful Pages Preview is not proof of a successful Worker build or deployment.

### Supabase

Project `kapay-revenue-os` (`oliyosohbvroweyywzhf`) was returned as `ACTIVE_HEALTHY`, region `ap-southeast-1`. The migration ledger contains 20 entries.

Two active Edge Functions were listed:
- `affiliate-click`, version 1, `verify_jwt=false`
- `affiliate-postback`, version 2, `verify_jwt=false`

These are public-ingress/security-review signals, not proof of exploitability. Review handler-level authentication, token placement, rate limits, abuse controls, request validation and data minimization before changing configuration.

Security Advisor observations:
- `auth_leaked_password_protection`: WARN; leaked-password protection disabled.
- `rls_enabled_no_policy`: INFO for `private.direction_memberships` and `private.user_roles`. This alone does not establish public exposure; inspect grants, schema exposure, helper functions and caller paths.

Performance Advisor observations:
- Two foreign keys on `public.user_affiliate_payout_profiles` lack covering indexes.
- `public.affiliate_payout_routes` has multiple permissive SELECT policies for authenticated users.
- Multiple unused-index observations exist. Unused-index findings require workload/window analysis before any removal.

No schema, RLS, Auth, Edge Function, secret, webhook or production resource was modified during this observation.

### Vercel

A project search for `kapay` returned zero matches. State: `not_found_in_query`. This does not prove that no Vercel project exists under another name, team, repository filter or account context. Do not create a duplicate project to resolve an incomplete search.

### Exa, TinyFish and PostHog

Connector tool surfaces are available in the assistant environment. That fact does not establish project-side credentials, a deployed adapter, a webhook, a scheduled monitor or an authorized KAPAY runtime integration. Treat each as `tool_available` only until a specific project resource and bounded test provide evidence.

### n8n, Apps Script, Telegram, Admitad and Rewardful

These remain candidate integration domains in the ACAT registry. No project-side runtime connection is asserted by this note. Messaging, partner callbacks, payouts and billable workflows remain disabled until their resource identity, scope, cost, security and approval contracts are established.

## Required adapter handshake

Every provider adapter must expose a bounded handshake with:
- provider and account identity (sanitized);
- exact resource identity and environment;
- adapter contract/version and operation class;
- requested scopes and data classification;
- quota/cost ceiling and hard-stop behavior;
- request correlation ID and observation timestamp;
- normalized result, freshness and evidence digest;
- explicit `execution` and `mutations` flags;
- approval state and known limitations.

Secrets, access tokens, raw customer records and private payloads must never enter the registry or evidence report.

## Integration maturity ladder

1. Discover tool surface.
2. Confirm authorized identity.
3. Discover the exact existing resource.
4. Validate adapter manifest and least-privilege scopes.
5. Run a read-only handshake and normalize evidence.
6. Run bounded preview integration tests with synthetic data.
7. Evaluate cost, freshness, reliability, security and rollback.
8. Obtain explicit approval for production capability.
9. Enable only the smallest approved operation set.
10. Continuously reconcile drift and revoke stale capabilities.

## Q-Branch replication policy

Parallel branches are experiments, not independent authorities. All candidates must share pinned fixtures, schemas and acceptance tests. A branch may contribute only verified code, tests, provenance and documentation. Never copy credentials, personal data, OAuth sessions, provider identities or production grants between branches.

## Release blockers retained

- CRM accounts/contacts ownership and SELECT RLS model requires a complete design and negative tests.
- Missing historical migration source files require provenance recovery; do not reconstruct SQL from migration names.
- Affiliate click ingress and postback contracts require live-schema reconciliation.
- Supabase Auth leaked-password protection and payout-route policy warnings require owner-reviewed remediation.
- Cloudflare Worker build/source mismatch must be resolved from the actual intended Worker entrypoint and deployment model, not by blindly editing Wrangler configuration.
- No Vercel project should be created until the existing account/team/resource search is conclusive.

## Current state

Assistant connector access: partially observed, provider-specific.  
Project runtime federation: not established for every listed provider.  
Evidence collection: point-in-time, read-only.  
Production mutations: none.  
Paid actions: none.  
Merge/deploy approval: not granted.

---

## ACAT 3A — Integration Governance & Prompt Alignment Addendum
**Revision:** 2026-12-17  
**Scope:** Integration work across GitHub, Cloudflare, Supabase, Vercel, market-data providers, TradingView/Pine, MSP and project satellites.

This section is the integration-specific governing addendum for the Master, Technical and Operational prompt roles. It extends this existing boundary document; it does not create a parallel registry, dispatcher, runtime, or duplicate prompt library.

### A. Master directive — mission and decision hierarchy

ACAT integration work follows this invariant sequence:

**AUDIT → ROOT CAUSE → PLAN → IMPLEMENT → TEST → VERIFY → REPORT → MONITOR → OPTIMIZE.**

The system objective is a dependable, evidence-backed autonomous research and Shadow/Paper capability. Autonomy is earned per capability and exact resource scope; it is never inferred from connector availability, token possession, a green build, or a successful preview.

Decision priority:
1. Safety, least privilege, deterministic behavior and reversibility.
2. Data integrity, provenance, freshness, independent verification and observability.
3. Reliability, recoverability, idempotency and bounded resource use.
4. Model/agent effectiveness and measured learning.
5. Delivery speed and breadth of automation.

Existing infrastructure and canonical artifacts are preferred. Before creating anything, search the current repository, deployed account resources, branches, open PRs and registries. Reuse an existing implementation only after verifying its identity, ownership, state and scope. Do not create duplicate queues, databases, workers, dispatchers, registries, secrets, projects or prompt documents.

### B. Technical directive — integration contracts

Every integration is represented across three distinct planes:
- **Assistant Collaboration Plane:** connector/tool availability in the assistant session.
- **Project Runtime Plane:** actual project-side adapter, credential binding, route, queue, schedule or provider configuration.
- **Governance & Evidence Plane:** identity, exact resource scope, policy, provenance, freshness, approval, audit and rollback evidence.

No capability is promoted between planes by inference. Each provider adapter must bind:
- provider/account identity and exact resource/environment;
- contract version, operation class and least-privilege scopes;
- data classification and payload minimization;
- request/correlation/trace identifiers and idempotency key;
- observed-at/expiry timestamps, source provenance and content digest;
- quota/cost ceiling, rate limit and hard-stop behavior;
- explicit read/write/execute/mutate flags;
- approval state, failure semantics and rollback evidence.

Unknown, stale, unauthenticated, contradictory or incomplete evidence fails closed to **hold** or **quarantine**. 'eligible_for_shadow' is a review state, never execution authority. Deterministic policy and runtime gates remain outside autonomous-agent discretion.

### C. Operational directive — execution and release gates

Default mode is read-only research and Shadow/Paper. Dry-run is the default for any proposed mutation. Live trading, testnet order placement, production deployment, production SQL/schema/RLS changes, secret rotation, paid resources, irreversible actions, merges and permission changes require a distinct explicit approval gate. A general instruction to continue does not override these specific gates.

For every stage:
1. Record the exact repository, branch, commit SHA and resource identity.
2. Capture baseline and inspect existing state before mutation.
3. State the hypothesis and expected observable result.
4. Make the smallest reversible change on a feature branch.
5. Run focused tests, full relevant CI and negative/failure-path tests.
6. Verify the exact resulting SHA and external resource state.
7. Update this document and the technical architecture only with observed facts.
8. Report completed work, evidence, unresolved blockers and the next gate.

Never claim a task is deployed, integrated, autonomous, authenticated, Pine-compiled, or production-ready without corresponding direct evidence. A successful Pages Preview does not prove a Worker build; a successful static contract test does not prove a live provider handshake.

### D. AGI/agent competency contract

Agents may research, propose, implement and test within their declared scope. They must preserve deterministic evidence and explicit uncertainty. Specialist responsibilities include:
- integration architect: dependency graph, source-of-truth and reuse;
- adapter engineer: provider contract, schemas, idempotency and error handling;
- provenance/data-integrity auditor: freshness, signatures, lineage and contradiction detection;
- security/risk guardian: scopes, cost ceilings, approvals, kill switch and fail-closed decisions;
- CI/release gatekeeper: exact-SHA tests, reproducibility and rollback;
- evidence-fusion orchestrator: compare independent evidence without erasing disagreement.

No agent may self-grant credentials, widen permissions, promote a skill to production, change risk budgets, bypass approval, or transfer identity/trust/authority between satellites. Self-improvement is limited to reviewed, versioned, testable artifacts and offline/Shadow evaluation.

### E. Current verified state and open gates (2026-12-17)

- The integration registry file on main and on PR #158 has identical blob SHA '6799f2a1b7a8c1ec7bcfe5cdd7fc357ec0a064d2'.
- The full-file Ruby/Psych parser passed in GitHub Actions on PR #158 HEAD '36324ccda9e5890132b1470b9eb70c61da8fb580'; because the registry blob is identical, the current main registry content is parseable by that parser. Issue #157 was closed as no longer reproducible. Do not rewrite registry content absent a new reproducer.
- PR #158 validation and browser/endpoint smoke checks passed on its exact head. Cloudflare Pages Preview succeeded. In PR #159, Pages Preview and both deterministic validation workflows passed on the current feed branch; Supabase Preview was skipped because automatic PR preview branches are disabled in the Supabase project integration settings. That setting was not changed.
- The Cloudflare Workers Builds failure was traced to a branch-only trigger: empty build command, deploy command 'npx wrangler preview', previews disabled, and no Wrangler configuration/Worker entrypoint in this repository. Deleting the first trigger did not persist across a later push because the Git integration recreated it. The current branch trigger is now path-filtered to 'wrangler.toml', 'wrangler.jsonc' and 'worker/**', so ordinary application/docs/test changes no longer invoke the unrelated Worker build. The already-deployed Worker and its production version/settings were not changed. The current failed build is a non-applicable stale run; future Worker CI requires a real, separately scoped source-controlled Worker package.
- Pine v6 evidence from closed unmerged PR #156 is now carried in Draft PR #159 alongside the Binance feed. It is still not part of main. Offline contract tests do not compile Pine; no Pine Editor compilation, TradingView alert, webhook receiver or live ingestion is claimed.
- No canonical standalone ACAT Master/Technical/Operational prompt files are present in the current main tree. This addendum records their integration-specific directives in the existing canonical boundary document; do not create duplicate prompt files. When the canonical prompt repository/paths are verified, propagate these clauses there with version linkage.

### F. Documentation and evidence hygiene

The integration registry remains the single catalog of provider integrations. This boundary document owns plane separation and adapter governance. The evolution architecture records technical stage design and dependencies. Runtime code, tests, CI results and provider observations are authoritative for implementation status; prose cannot upgrade a capability.

When sources conflict, preserve both claims, identify the exact SHA/time/resource and resolve through reproducible verification. Missing evidence is 'unknown', not healthy. A search miss is 'not_found_in_query', not proof of global absence.

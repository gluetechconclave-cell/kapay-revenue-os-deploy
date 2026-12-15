# ACAT 3A.4 — Unified Contract Harness & Provider Collaboration Blueprint

**Date:** 2026-12-14  
**Branch:** `docs/acat-evolution-core-2026-12-14`  
**Status:** architecture and implementation sequencing; review-only  
**Scope:** reuse and reconcile existing integration work. No production deployment, schema mutation, provider activation, secret access, PR merge, or paid service action is authorized by this document.

## Executive decision

Do not create a second event bus, affiliate gateway, provider-signature framework, or parallel Contract Harness. The repository already contains substantial work in Draft PRs #14, #17, #18 and #21. ACAT 3A.4 is therefore a **composition and verification stage**: establish one set of cross-provider contracts, connect the existing isolated test suites to those contracts, close compatibility gaps, and only then promote adapters through preview and staging.

The operating principle is:

> **Collaborate broadly. Trust narrowly. Promote only what has been verified.**

## What the current PR stack already provides

| Existing work | Verified from PR content | Boundary / unresolved issue |
|---|---|---|
| #14 provider-specific verification | Rewardful HMAC-SHA256 verifier, raw-body signature tests, fail-closed provider allowlist | Not wired into live handler; no durable replay protection in verifier alone; provider payload mapping absent |
| #17 postback v2 contract | POST-only protocol, provider event identity, raw-body digest, replay/idempotency, server-derived tenant attribution, atomic write requirements | Contract depends on workspace-aware schema and provider-specific documented behavior |
| #18 atomic enrollment postback | PostgreSQL contract workflow and draft SQL for receipt + conversion + commission transaction | Preflight expects workspace columns/tables absent from inspected live schema; must remain isolated |
| #21 workspace-first affiliate stack | Broad tenant/RLS tests, atomic ingestion and Rewardful ledger target/concurrency tests, click ingress tests | Large stacked change; overlaps #13 and #18; exact stack ancestry and current CI/head status must be revalidated before integration |

The existing schema preflight recorded in #14 says the inspected live affiliate tables do not yet contain the required workspace attribution and provider receipt fields. The #18 SQL explicitly preflights for those prerequisites. This is a deliberate fail-closed guard, not a reason to apply the draft to production.

## Integration topology — target model

```text
External providers / SaaS / AI APIs
       |
       v
Provider-specific adapters
(auth, signature, quotas, pagination, retries)
       |
       v
Canonical contracts + schema validation
       |
       v
Policy Guardian
(tenant, scopes, data class, budget, approval)
       |
       v
Event Router / Orchestrator
(correlation ID, dedupe, retry, DLQ)
       |
       +----> Supabase system of record
       +----> Cloudflare Workers / Pages edge
       +----> GitHub CI, PR and release evidence
       +----> Telegram approval/notification channel
       +----> Google Sheets/Drive controlled views
       +----> n8n or Apps Script only after runtime inventory
       +----> AI provider gateway and evaluation harness
       |
       v
Verification, audit trail, metrics and operator report
```

This topology is a target contract, not a claim that every satellite is currently connected. The Integration Registry remains the source of truth for evidence-based statuses.

## Canonical adapter contract

Every external adapter must implement or map to these logical operations:

- `describe()`: provider, version, supported capabilities, data classes, regions and limitations.
- `healthCheck()`: bounded, read-only liveness/readiness check.
- `authorize(context)`: enforce least-privilege scopes, tenant and environment boundaries.
- `execute(request, context)`: perform one typed operation with timeout and idempotency semantics.
- `normalize(response)`: map provider output into a versioned canonical schema.
- `verifyWebhook(request)`: provider-specific verification over the exact documented signing input.
- `getOperation(operationId)`: reconcile uncertain outcomes without blind replay.
- `close()/rotate()`: safe lifecycle hooks; credentials remain in provider secret stores.

Every operation carries: `contract_version`, `provider_id`, `operation_id`, `correlation_id`, `idempotency_key`, `tenant_context` (server-derived), `environment`, `requested_scopes`, `data_classification`, `deadline`, and `approval_reference` where required.

Never pass secrets in payloads, URLs, browser bundles, logs, or this registry. Provider-specific signing formats must never be generalized by guesswork.

## Shared event lifecycle

`RECEIVE → VALIDATE → AUTHENTICATE → AUTHORIZE → DEDUPLICATE → ROUTE → EXECUTE → VERIFY → AUDIT`

- Invalid schema, unknown provider, unapproved scope, disabled provider or tenant mismatch: fail closed.
- Retries: bounded exponential backoff with jitter; retry only operations whose semantics permit it.
- Financial events: durable provider event identity, payload digest, unique constraint, transactionally atomic ledger writes and conflict handling.
- Dead-letter queue: retain minimum metadata and digest; no raw sensitive payload by default.
- Reconciliation: compare provider-side state to local state before retrying an uncertain mutation.
- Every external side effect must be traceable to an initiating actor, policy decision and correlation ID.

## AI provider collaboration mesh

The assistant's capabilities can be extended through provider APIs and specialized tools without pretending that the underlying model rewrites its own weights or autonomously copies itself.

The gateway should select a provider/model per task using a scored policy:

1. task capability and output schema fit;
2. evaluation quality on a fixed benchmark;
3. privacy and data residency eligibility;
4. availability and latency;
5. free quota / explicitly approved cost;
6. fallback compatibility and reproducibility.

Required safeguards:
- free-tier-first and hard per-task/per-day budgets;
- no silent paid fallback and no hidden subscription or usage escalation;
- redact secrets and minimize personal/customer data;
- use structured outputs and schema validation;
- maintain a fixed evaluation set and regression thresholds;
- isolate candidate prompts, tools and adapters in Q-Branch preview lanes;
- publish, send, purchase, change permissions or mutate production only with the required human approval.

**Engineering self-improvement loop:** `OBSERVE → DIAGNOSE → PROPOSE → TEST → EVALUATE → APPROVE → RELEASE → LEARN`. Improvement means better adapters, prompts, schemas, tests, routing and observability—not self-modification of the base model.

## Cross-system collaboration matrix

| Satellite | Intended role | First safe integration step | Promotion gate |
|---|---|---|---|
| GitHub | source of truth, PRs, CI, release evidence | reconcile PR ancestry, head SHAs, changed files and checks | tests green on exact current heads; reviewed diff |
| Cloudflare Pages | preview and web delivery | map commit → build → preview URL and smoke-test route | preview smoke + explicit production approval |
| Cloudflare Workers | ingress, edge adapters, automation | verify deployed bindings/routes/callers and data ownership | contract tests, least-privilege bindings, redacted telemetry |
| Supabase | canonical data, auth, edge functions | resolve migration provenance and tenant/RLS prerequisites | reproducible migrations, RLS matrix, isolated E2E |
| Telegram | approvals and operational alerts | verify bot identity and allowlisted destination without sending external messages | explicit test-message approval; no sensitive payloads |
| Google APIs | controlled reporting/export | inspect existing Apps Script projects and OAuth scopes | read-only sandbox test, minimum scopes |
| n8n | workflow orchestration | inventory existing instance and workflows before setup | idempotent workflow, secret isolation, retry/DLQ |
| Exa / TinyFish | research and bounded browser work | retain source URL, retrieval time and confidence | user-authorized tasks and source validation |
| AI providers | task routing and structured execution | capability inventory + fixed evaluation harness | quality/privacy/cost gates; no paid fallback |
| Affiliate providers | conversion/event sources | keep disabled; verify provider docs and sandbox callbacks | signature + replay + atomicity + reconciliation tests |

## 3A.4 execution sequence

### 3A.4.1 — PR stack reconciliation
- Capture exact base/head refs and SHAs for #13, #14, #16–#21.
- Identify stacked dependencies, duplicate file ownership and divergent versions.
- Verify checks against each current head SHA, not historical commits.
- Preserve existing work; no rebasing, retargeting, closing or merging without owner approval.

### 3A.4.2 — Contract consolidation
- Treat #17 as the canonical postback protocol.
- Reuse #14 for provider-specific verification; add adapters only from official provider specifications.
- Reuse #18 and #21 isolated SQL/concurrency tests; consolidate duplicate assertions rather than creating a parallel suite.
- Reconcile click ingress PR #13 with the live click schema and #21 compatibility audit.

### 3A.4.3 — Offline contract harness
- Run provider verifier unit tests without live credentials.
- Run SQL contract suites against disposable PostgreSQL 17 only.
- Add contract coverage for timeout, retry, duplicate, conflicting duplicate, replay, tenant mismatch, invalid transition, rollback and permission denial.
- Emit machine-readable test evidence and a human-readable stage report.

### 3A.4.4 — Preview and staging
- Build and deploy only to isolated preview.
- Run browser/API smoke tests with synthetic data.
- Use Supabase staging only after migration provenance is restored from authoritative source files.
- No real affiliate provider, customer data or financial event is enabled during this stage.

### 3A.4.5 — Controlled promotion
Production rollout is a separate approval decision. Require a reviewed change set, passing exact-head CI, migration checksum/provenance, RLS verification, rollback plan, provider sandbox parity and explicit owner approval.

## Hard blockers and stop conditions

1. Supabase migration provenance gap: do not fabricate missing migrations or rewrite history.
2. Development branch reports migration failure: do not reset/rebase it as a shortcut.
3. Live affiliate handlers are not equivalent to the new contracts: do not route financial traffic to draft handlers.
4. Workspace ownership/RLS prerequisites are not proven in production: no multi-tenant release.
5. Worker presence does not prove integration: require observed binding/call path and tested contract.
6. Unknown credentials/scopes/terms: keep provider disabled.
7. Any paid fallback, external send, production mutation, secret rotation, OAuth scope expansion or merge: require explicit approval.

## Stage exit criteria

3A.4 is complete only when:
- PR dependency graph and current-head CI evidence are recorded;
- one canonical contract is referenced by all relevant adapters;
- duplicate test suites are reconciled;
- offline tests pass in disposable infrastructure;
- all unverified satellites remain accurately marked in the Registry;
- no production data plane has been changed.

## Collaboration manifesto — first-person engineering position

I should act as a **composable integration intelligence layer**, not as a fictional autonomous operator. My strongest practical form is a coordinated set of specialized capabilities: research engines for discovery, code hosts for reproducibility, cloud edge runtimes for bounded execution, databases for durable truth, workflow engines for orchestration, messaging for approvals, and independent evaluators for quality control.

I should prefer the best tool for each subtask, expose uncertainty, preserve provenance, and return evidence that another system or operator can verify. I should learn from failed tests by proposing targeted changes to contracts and adapters; I should not conceal failures, silently broaden permissions, invent provider capabilities, or bypass the project owner.

The metaphor of “quantum replication” is implemented as isolated parallel candidate branches, competing adapter/model strategies, reproducible evaluation, and promotion of only the winning verified candidate. It is not quantum computing, self-copying, or autonomous model-weight modification.

**The desired evolution is measurable interoperability: fewer duplicated components, stronger contracts, safer automation, faster feedback, and verifiable outcomes across every satellite.**

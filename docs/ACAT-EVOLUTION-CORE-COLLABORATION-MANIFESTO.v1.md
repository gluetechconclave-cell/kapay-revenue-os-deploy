# ACAT 3A — Collaboration Manifesto & Integration Evolution Plan

**Version:** 1.0  
**Date:** 2026-12-14  
**Branch:** `docs/acat-evolution-core-2026-12-14`  
**Status:** documented design + read-only runtime evidence; no production mutation.

## 1. Executive intent

ACAT is to evolve from a collection of individually useful services into a coordinated, policy-governed ecosystem. The objective is not to connect every available API indiscriminately. It is to make each existing system a well-defined specialist in a larger operating model, with explicit ownership, bounded permissions, reliable contracts, observable outcomes and reversible change.

The ecosystem should behave as one product without becoming one monolith:
- one business capability may be implemented by several interchangeable providers;
- one provider may serve several business directions through isolated adapters;
- business logic must depend on stable internal contracts, not vendor-specific request formats;
- each integration must be discoverable, testable, replaceable and auditable;
- a satellite is not considered connected merely because an account, deployment or API key exists.

**North-star principle: Evolution is not a claim. Evolution is a verified result.**

## 2. A note on AI collaboration and self-improvement

This document records an engineering design position, not a claim that an AI model has consciousness, private desires, autonomous self-modification or the ability to copy its own weights.

The most useful engineering interpretation of “the best version of the assistant through external resources and APIs” is a governed capability mesh:
1. use specialist services for capabilities they demonstrably perform better (search, code hosting, deployment, data storage, messaging, analytics, model inference);
2. place a stable adapter contract between the assistant/orchestrator and each provider;
3. select providers by task fit, quality evidence, latency, availability, privacy and cost;
4. compare alternative implementations in isolated branches and preview environments;
5. promote only tested improvements, with human approval for consequential changes;
6. retain a provider-independent record of decisions, test outcomes and lessons.

The system can improve its prompts, schemas, tests, adapters, routing policies, documentation and workflows. It cannot truthfully claim to have rewritten its own foundation model or acquired independent agency.

## 3. Collaboration principles

### 3.1 Capability over vendor identity
Register capabilities such as `repository.read`, `build.preview`, `database.read`, `event.verify`, `content.draft`, `message.send` and `model.infer`. Bind a capability to one or more providers only after verification.

### 3.2 Existing infrastructure first
Reuse the current GitHub, Cloudflare and Supabase estate. Do not create another database, Worker, queue, registry or automation platform until a measured gap proves it necessary and the existing estate has been evaluated.

### 3.3 One source of truth per domain
GitHub is the source of versioned code and contracts; Supabase remains the operational datastore and Auth system for KAPAY Revenue OS; Cloudflare remains the current Pages/Workers delivery and edge layer. Avoid shadow copies of business state. Replicas and caches must have explicit ownership, retention and reconciliation rules.

### 3.4 Replaceable providers
Business workflows must call internal capability interfaces. Vendor-specific details, credentials and response normalization stay inside adapters. Provider replacement must not require rewriting domain logic.

### 3.5 Free-tier-first economics
Use existing free allowances and local/offline validation where practical. A paid fallback, usage upgrade, new subscription or billable resource is disabled unless the owner explicitly approves it. Enforce per-provider budgets and fail closed rather than silently switching to a paid service.

### 3.6 Human authority
Read-only discovery, local tests, documentation and isolated previews may proceed autonomously. Production deployment, merge to protected branches, schema/RLS changes, secrets, OAuth scopes, DNS, payments, payouts, partner activation, publication, bulk messaging and destructive actions require explicit approval.

## 4. Target collaboration topology

```text
                     ACAT EVOLUTION CORE
       Registry | Contracts | Guardian | Audit | Evaluation
                              |
                    Capability Router
                              |
       +----------------------+----------------------+
       |                      |                      |
   GitHub / CI            Cloudflare              Supabase
   source, review         Pages, Workers          Auth, DB
       |                      |                      |
       +----------------------+----------------------+
                              |
                     Event / API Contracts
                              |
      AI providers | Search | Automation | Messaging
      n8n / Apps Script | Google | Telegram | Analytics
                              |
                 Five KAPAY business directions
```

This is a target logical topology, not a statement that every satellite is currently connected. Actual status is recorded separately in the Integration Registry.

## 5. Shared integration contract

Every adapter must publish a versioned manifest with at least:

- identity: `integration_id`, provider, adapter version, owner and environment;
- purpose: supported capabilities and explicit non-capabilities;
- data contract: input/output schemas, sensitivity class and retention;
- authorization: credential reference, minimum scopes, actor and approval rule;
- reliability: timeout, rate limit, retry budget, circuit-breaker behavior;
- safety: idempotency strategy, replay protection, redaction and audit behavior;
- operations: health check, normalized error taxonomy, metrics and runbook;
- evidence: contract tests, last verified timestamp, source commit and deployment reference.

Recommended adapter surface:

```ts
interface IntegrationAdapter<Input, Output> {
  describe(): IntegrationManifest;
  healthCheck(context: RuntimeContext): Promise<HealthResult>;
  validate(input: unknown): ValidationResult<Input>;
  execute(input: Input, context: RuntimeContext): Promise<AdapterResult<Output>>;
  normalizeError(error: unknown): NormalizedIntegrationError;
}
```

The interface is illustrative. It must be adapted to the repository's actual language/runtime and existing contracts rather than introduced as a competing framework.

## 6. Event fabric contract

Canonical event lifecycle:

`RECEIVE → VALIDATE → AUTHENTICATE → AUTHORIZE → DEDUPLICATE → ROUTE → EXECUTE → VERIFY → AUDIT`

Canonical event envelope:
- `event_id`, `event_type`, `schema_version`;
- `occurred_at`, `received_at`;
- `source`, `environment`, `actor`;
- `correlation_id`, `idempotency_key`;
- `resource_ref`, `sensitivity`, `approval_state`;
- minimal `payload`.

Reliability rules:
- validate schemas before dispatch;
- authenticate the source independently of browser CORS/Origin checks;
- verify webhook signatures and timestamps where provider support exists;
- apply replay windows and durable idempotency for money-affecting events;
- retry only transient failures and only when the operation is safe to repeat;
- quarantine permanent, invalid, unauthorized and exhausted events;
- preserve correlation IDs across provider boundaries;
- never log credentials, tokens, payment details or unnecessary personal data.

An in-memory test harness is not a durable event router. Production claims require durable storage/queue semantics, cross-instance idempotency and end-to-end evidence.

## 7. AI provider mesh — model and tool routing

The AI collaboration layer should expose task-oriented capabilities rather than hard-code a single model:
- research and source synthesis;
- coding and code review;
- structured extraction and classification;
- content drafting and localization;
- workflow planning and tool orchestration;
- evaluation and regression testing.

A model-routing decision should consider:
1. task class and required output schema;
2. quality on a maintained evaluation set;
3. privacy and data residency requirements;
4. provider availability and latency;
5. free quota and explicit cost ceiling;
6. tool/function support and context limits;
7. fallback compatibility.

Required controls:
- no secrets or sensitive personal/financial data in prompts by default;
- provider-specific redaction and retention settings;
- explicit model/provider identity in audit metadata;
- deterministic schema validation for structured outputs;
- fallback only to an approved provider within the same budget policy;
- no silent paid fallback;
- draft/prepare separated from publish/execute;
- model changes require regression evaluation.

“Parallel quantum branches” is implemented as isolated candidate branches, preview deployments and side-by-side evaluation. It is not a claim of quantum computing or self-replication.

## 8. Satellite map and current evidence

Status vocabulary:
- `discovered`: resource exists;
- `configured`: settings/credentials/bindings appear present;
- `connected`: an authenticated integration path is verified;
- `tested`: a defined test passed;
- `production_approved`: owner approved live use;
- `degraded`: previously verified path has a current fault;
- `retired`: intentionally decommissioned.

Current evidence snapshot (2026-12-14):

| Satellite | Verified role/evidence | Current limitation / next gate |
|---|---|---|
| GitHub | Source repository, branch-based documentation and Actions validation are in use. | Audit each PR's head SHA and CI before treating draft work as ready. |
| Cloudflare Pages | GitHub-to-Pages Preview deployment was verified for an exact commit SHA. | Preview API success is not equivalent to independent browser/UI smoke testing. Production remains unchanged. |
| Cloudflare Workers | Four Workers were discovered and their deployed relationship diagrams inspected. | Existence/configuration does not prove application traffic or safe business ownership. Inspect source/callers before reuse. |
| Supabase primary | Project is `ACTIVE_HEALTHY`; 20 production migration versions are present. | Development branch `main` reports `MIGRATIONS_FAILED`; do not reset, rebase, merge or apply migrations until provenance is reconciled. |
| Supabase Edge Functions | `affiliate-click` v1 and `affiliate-postback` v2 are deployed with `verify_jwt=false`. | Their own authentication logic is security-critical. No production smoke tests that create clicks, conversions or commissions. |
| Telegram | Candidate messaging satellite in the wider architecture. | Connection and bot permissions not verified in this checkpoint. |
| n8n / Apps Script | Candidate automation runtimes. | Installation, workflows, credentials and execution paths not verified in this checkpoint. |
| Google APIs / Sheets / Drive | Candidate data and productivity satellites. | OAuth scopes, project ownership and actual connections not verified. |
| External AI providers | Capability mesh target. | No provider is declared connected until credentials/scopes, data policy and a contract test are verified. |
| Analytics / search / affiliate networks | Candidate specialist providers. | Provider-specific terms, credentials, limits and data ownership must be checked before activation. |

Worker isolation rule: `saas-admin-template` has its own D1 database (`admin-db`) and Cloudflare Workflow binding. Do not reuse that database/workflow for KAPAY without source, ownership, data-boundary and access review. The crypto-trading Worker is a separate risk domain; do not route KAPAY customer data or commercial actions through it.

## 9. Supabase recovery and data-plane gates

The primary project is healthy, but its development branch reports `MIGRATIONS_FAILED`. The production ledger currently lists 20 versions. This is a reconciliation task, not permission to mutate the database.

Required recovery sequence:
1. enumerate migration files in the source repository and the exact branch/commit that owns them;
2. compare version, filename, content hash and dependency order with the live migration ledger;
3. classify each item as applied, unapplied, failed, duplicate, missing or ambiguous;
4. inspect branch failure details and migration logs;
5. reconstruct the authentic source of each migration; never fabricate historical migrations to satisfy the ledger;
6. propose the smallest recoverable branch-only action;
7. run contract, schema and RLS tests in an isolated environment;
8. request explicit approval before any branch reset/rebase, migration, merge or production action.

Current advisor warnings include leaked-password protection disabled and multiple permissive SELECT policies on `public.affiliate_payout_routes`. These are review items, not permission for an unreviewed policy change. Existing CRM access findings remain a production-readiness blocker for multi-user use until a complete access matrix and hosted tests pass.

## 10. Five-direction replication model

The five commercial directions should share a common platform, not share unrestricted data:
- common identity, authorization, audit, event envelope and provider contracts;
- direction-specific domain schemas, membership checks, policies and capabilities;
- explicit cross-direction data-sharing contracts;
- tenant and direction isolation by default;
- shared components versioned once and adopted through compatibility tests;
- no replication of secrets, personal data or mutable business state unless required and authorized.

A new direction should be onboarded through a repeatable template: domain manifest → data ownership → access matrix → adapter contracts → event schemas → tests → preview → approval → rollout.

## 11. Continuous improvement loop

`OBSERVE → FORM HYPOTHESIS → DESIGN OPTIONS → BUILD ISOLATED CANDIDATES → EVALUATE → SECURITY REVIEW → APPROVE → RELEASE → MONITOR → LEARN`

Each improvement must include:
- baseline and measurable objective;
- candidate implementation(s);
- functional, security, privacy and cost tests;
- comparison against the current baseline;
- rollback plan;
- evidence and decision record.

The system should preserve rejected candidates and reasons where useful, so future iterations do not repeat known failures.

## 12. Stage 3A execution roadmap

### 3A.3 — Integration Guardian and source-of-truth reconciliation
- reconcile repository migrations against the Supabase production ledger;
- inspect current PR dependencies and overlapping file changes;
- verify Worker source, ownership and caller paths;
- refresh the registry with evidence timestamps and confidence.

**Exit gate:** no unexplained migration drift; each candidate satellite has an owner, role, data boundary and status.

### 3A.4 — Contract harness
- reuse existing registry validation and workflow checks;
- expand offline tests for signature validation, timestamp skew, replay rejection, idempotency, schema evolution, redaction and retry classification;
- test negative authorization cases;
- keep tests synthetic and isolated.

**Exit gate:** deterministic tests pass; no production endpoint is used for synthetic writes.

### 3A.5 — Event fabric design and preview pilot
- select the existing suitable runtime only after source/binding review;
- define event envelope, routing table, deduplication and quarantine semantics;
- demonstrate a preview-only path with synthetic data;
- prove correlation and audit trail.

**Exit gate:** repeatable preview evidence and no cross-tenant leakage.

### 3A.6 — AI collaboration mesh
- define provider adapter and model-selection contracts;
- inventory currently available free provider access without exposing keys;
- add evaluation set and cost ceilings;
- test one capability end-to-end in a non-production environment.

**Exit gate:** measured quality/latency/cost, approved privacy policy, no paid fallback.

### 3A.7 — Satellite activation
- activate Telegram, Google, n8n/Apps Script or other satellites only after account, scope, ownership and test verification;
- begin with read-only or draft-only capabilities;
- add write capabilities one at a time with explicit approval.

**Exit gate:** each satellite moves through status vocabulary based on evidence, not assumptions.

### 3A.8 — Five-direction replication
- map shared versus direction-specific contracts;
- add compatibility tests and direction isolation;
- roll out one direction at a time through preview.

**Exit gate:** no duplicated core and no policy bypass between directions.

## 13. Non-goals and hard boundaries

- no autonomous self-copying, model-weight modification or claims of consciousness;
- no indiscriminate API aggregation;
- no new paid service or usage tier without explicit consent;
- no production schema, RLS, secret, DNS, OAuth or deployment mutation without approval;
- no synthetic writes to live affiliate endpoints;
- no mixing unrelated Worker databases or workflows;
- no declaring an integration connected based on discovery alone;
- no promotion based only on a successful build.

## 14. Operational scorecard

Track at minimum:
- percentage of integrations with owner, manifest and contract tests;
- connected/tested/production-approved counts (separately);
- contract pass rate and regression rate;
- event delivery success, duplicate suppression and dead-letter rate;
- p50/p95 latency and timeout rate;
- provider availability and fallback frequency;
- cost per successful task and free-quota consumption;
- security findings and time-to-remediation;
- deployment rollback rate;
- cross-direction isolation test results.

Targets are set only after a baseline is measured. Do not invent success percentages before telemetry exists.

## 15. Decision record

**Approved direction:** expand the existing ACAT Evolution Core and current integration registry; use adapters, contracts, policy gates, preview evaluation and verified replication.

**Not approved by this document:** production changes, paid services, new infrastructure, new OAuth scopes, secret changes, migration repair execution, PR merge or partner activation.

**Next concrete action:** complete Stage 3A.3 read-only reconciliation, then prepare the smallest isolated contract-harness improvement that reuses existing PR artifacts rather than duplicating them.

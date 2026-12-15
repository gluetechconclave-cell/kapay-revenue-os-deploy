# ACAT 3A.65 — Federated Integration Supermesh & Cognitive Collaboration

**Status:** Draft / architecture and registry proposal / human-review only.
**Parent:** 3A.64 Federated Adapter Conformance & Drift Reconciliation.
**Deployment:** None. No live transport, provider calls, credential changes or production authority.

## 1. Purpose
Move ACAT from separately described integrations toward a federated, evidence-driven integration fabric. Satellites remain replaceable while sharing versioned contracts, bounded events, correlated evidence, health signals, cost controls and safe degradation. This is a logical architecture, not a new vendor product or infrastructure deployment.

Reuse existing GitHub Actions for source validation, Cloudflare Pages for preview delivery, existing Workers only after separate runtime approval, and the existing Supabase project for governed application data. Do not create a second database, event bus, scheduler, identity provider or secrets store when an approved existing component can fulfil the role.

## 2. Three isolated planes
| Plane | Responsibility | Boundary |
|---|---|---|
| Assistant Control Plane | ChatGPT tools/connectors, research, planning and review | Tool availability does not prove deployed-app connectivity; no secrets copied into assistant context |
| Project Runtime Plane | App, Cloudflare Pages/Workers and Supabase Edge Functions | Only approved runtime adapters with their own credentials and policies call providers |
| Governance Plane | Registry, capability policies, evidence, approvals, audit and release gates | May propose, deny or hold; never silently grants credentials, scopes or execution authority |

A capability discovered in one plane must not be silently promoted into another. Each plane has separate identity, authentication, authorization, telemetry and evidence.

## 3. Provider-neutral adapter contract
Every adapter declares stable provider/adapter/resource identity; contract and schema versions; owner and lifecycle state; exact capabilities and scopes; data classification and residency; allowed runtime plane and environment; authentication-mode reference (never credential values); quota, timeout, retry and circuit-breaker semantics; idempotency, audit and rollback properties; cost class; health SLO; evidence freshness; revocation and emergency-disable procedure.

Unknown fields, wildcard scopes, undeclared capabilities and secret-bearing evidence fail closed. Unknown pricing is not free. An adapter is not connected merely because a tool or provider was discovered.

## 4. Lifecycle and evidence
Lifecycle: discovered → declared → connected → authenticated → authorized → tested → preview_verified → production_approved. Each transition requires evidence appropriate to that state. A successful preview is not production approval.

Evidence envelopes contain provider/adapter identity, observation time and expiry, environment, correlation and idempotency references, schema version, payload digest, result classification, sanitized diagnostics and provenance/verifier references. Raw credentials, tokens, personal data and unbounded provider payloads are forbidden. Expired or contradictory evidence returns hold.

## 5. Event and collaboration protocol
Logical flow: OBSERVE → NORMALIZE → VALIDATE → CORRELATE → POLICY CHECK → ROUTE PROPOSAL → APPROVAL → EXECUTE → VERIFY → AUDIT.

Events require versioned allowlisted schemas, producer/consumer identity, event type, timestamp, correlation ID, idempotency key, sequence reference, classification, TTL and payload digest. Live delivery additionally requires durable transport, bounded retries, dead-letter handling, replay protection and independent audit. 3A.65 documents the contract only; it does not create or activate transport.

## 6. Satellite collaboration map
| Satellite | Primary role | Evidence exchanged | Boundary |
|---|---|---|---|
| GitHub | Source, branches, PR review, CI, artifacts | Commit SHA, PR state, checks, artifact provenance | No automatic merge or repository-policy changes |
| Cloudflare Pages | Preview and production delivery | Project/source binding, deployment ID, environment, exact commit, stage result | Preview is not production approval |
| Cloudflare Workers | Runtime API and automation | Script/version, bindings, routes, triggers, redacted health | Separate from Pages; no deployment or binding mutation by default |
| Supabase | Existing DB, Auth and Edge Functions | Project health, migration lineage, function version, RLS/Auth review | No schema, RLS, Auth or data mutation without approval |
| Search/research | External discovery and source evidence | Source URL, retrieval time, citation and confidence | Retrieved content is untrusted, never policy |
| AI/model providers | Inference and structured reasoning | Provider/model/version, latency, quality, quota and cost | No substitution that weakens classification or cost policy |
| Automation | Scheduled/event-driven workflows | Workflow version, run ID, trigger, retries and outcome | No duplicate scheduler or unapproved activation |
| Analytics/observability | Operational/product measurement | Redacted metrics, traces, error budgets, correlation IDs | No secrets or raw personal data in telemetry |
| Finance/market-data | Pricing, attribution and financial evidence | Source, timestamp, currency, freshness, reconciliation | Financial writes/payments separately approved |
| Messaging/channels | Notifications and distribution | Delivery status, consent basis, idempotency, rate limits | No bulk messaging or outbound activation without approval |

This is a target interoperability map, not a claim that all listed integrations are installed or operational. Register connected state only when supported by current evidence.

## 7. Adaptive routing and graceful degradation
Route proposals must pass capability/scope subset matching, classification and residency ceilings, fresh healthy evidence, exact environment/resource binding, latency/quota/cost budgets, bounded idempotent retries, and policy-equivalent fallback. If no candidate meets every hard constraint, return hold. Never route to an unapproved provider because it is faster or cheaper. Fallback may not weaken policy.

## 8. Q-Branch Lab and controlled replication
Isolated candidate branches compare alternative adapters, mappings, event schemas and routing policies against identical fixtures and benchmarks. Compare conformance, false-accept/false-deny rates, evidence freshness, provenance, latency, reliability, recovery, cost, quota, privacy and maintainability. Require reproducible evidence and independent review.

Only reviewed source code, schemas, tests and documentation may be replicated. Never replicate model identity/weights, credentials, tokens, trust roots, permissions, user data or production authority. This is controlled engineering replication, not autonomous self-modification.

## 9. Reliability, observability and cost
Approved live adapters expose redacted health, latency, error rate, quota/rate-limit state, retry count, circuit-breaker state and last successful verification. Define SLOs and alert thresholds before activation. Prefer existing free-tier capabilities; classify unknown pricing as hold; estimate worst-case calls, retries and storage; enforce runtime budgets; require explicit approval before paid capability or overage. Notifications do not block spend. Send providers only data required for the declared purpose.

## 10. Security and governance
- Least privilege, exact scopes and short-lived credentials held only by the runtime secret manager.
- Separate preview and production identities and credentials.
- No credentials in Git, PR comments, logs, artifacts, chat or evidence.
- Explicit approval for writes, deploys, OAuth changes, secret rotation, webhooks, payments, messaging and database/RLS/Auth changes.
- Idempotency and independent audit for side effects.
- Revocation and emergency-disable path for every adapter.
- Human approval for promotion and production authority.

## 11. Current infrastructure baseline
Cloudflare currently exposes the existing kapay-revenue-os Pages project linked to the canonical GitHub repository and production branch main; production deployments are enabled and preview branch inclusion is broad (*). The separate kapay-revenue-os-react-preview project uses the same repository, has production deployments disabled and an explicit preview branch allowlist.

The latest observed Pages metadata did not identify the 3A.64 HEAD as the latest deployment. Do not claim exact-head preview verification until a fresh commit-to-deployment match is observed. Broad preview inclusion is a governance consideration; narrowing it is a separate Cloudflare configuration change and is not performed here.

Known upstream PR #108 mergeability and previously recorded Supabase security/RLS findings remain blockers. This document does not waive them.

## 12. Acceptance criteria
- Registry records this stage with explicit non-executable authority flags.
- Architecture records planes, adapter contract, lifecycle, evidence, event protocol and satellite map.
- No duplicate infrastructure is provisioned.
- Assertions are testable offline before live adapter work.
- Exact-head CI and preview evidence are recorded only after observed.
- PR remains Draft until lineage, CI and security blockers are reconciled.

## 13. Explicit non-goals
No provider API calls, credential issuance, OAuth changes, token minting, secret reads/writes, webhook activation, event delivery, task dispatch, database writes, migrations, RLS/Auth changes, route/binding changes, paid service activation, production deployment, merge or automatic self-modification.
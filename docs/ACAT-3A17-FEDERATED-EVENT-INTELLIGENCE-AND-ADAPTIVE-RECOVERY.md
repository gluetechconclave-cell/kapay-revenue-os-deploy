# ACAT 3A.17 — Federated Event Intelligence & Adaptive Recovery

**Status:** offline candidate; exact-head CI pending  
**Date:** 2026-12-14  
**Base:** verified PR #25 head e3e14422fb9870e855be34d9548699f640341b37

## Mission

Turn the integration mesh into a capability-aware federation. Route by declared capability, required scope, evidence freshness, health, latency and cost class. Propose recovery actions from normalized event state without executing provider calls or changing external systems.

## Federation model

Every integration is described by a provider capability contract:
- stable provider and adapter identity;
- capability and minimum required scope;
- environment and data sensitivity;
- read/write classification;
- evidence timestamp, contract version and health state;
- quota/cost class, rate-limit headroom and latency observation;
- owner, approval requirement and rollback boundary.

A connector's presence is not proof of runtime integration. Statuses remain distinct: discovered, observed, configured, connected, tested, production-approved. Only connected/tested evidence may enter the offline route candidate list, and production routing is rejected by this stage.

## Adaptive routing

The offline planner filters providers by capability, exact scope, verified status, read-only flag, supported free/existing-quota cost class and evidence freshness. It ranks eligible candidates deterministically: free tier first, then freshest evidence, then lower measured latency, then stable provider ID. A route plan is a recommendation only; no provider is invoked.

## Recovery intelligence

| Observed condition | Proposed response | Gate |
|---|---|---|
| Healthy | No action | None |
| Stale evidence | Request read-only refresh | Existing authorized read scope |
| Transient failure | Bounded retry candidate | Human approval before activation |
| Unauthorized | Halt and review permissions | Owner/security review |
| Contract drift | Quarantine candidate and review contract | Contract tests + owner review |
| Unknown / partial | Hold and collect evidence | No lifecycle promotion |

No silent failover, permission escalation, token rotation, paid fallback, destructive retry or production mutation is allowed.

## Implementation

- `scripts/acat-federated-router.rb`: deterministic offline route planner and recovery decision table.
- `tests/acat-federated-router-test.rb`: synthetic tests for ranking, scope filtering, status, freshness, read-only enforcement, production rejection, duplicate IDs and recovery gates.
- `docs/schemas/acat-federated-route-plan.schema.json`: strict output schema.
- `docs/ACAT-3A17-REGISTRY-EXTENSION.yaml`: stage overlay pending canonical registry reconciliation.

## Q-Branch evaluation

Evaluate Lean (single provider/manual refresh), Resilient (ranked read-only candidate plus bounded recovery proposal), and Scale (batched event hints and coalesced evidence refresh) on identical synthetic fixtures. Compare correctness, evidence freshness, p95 latency after adequate samples, quota use, blast radius and operator burden. Candidate branches are isolated; only reviewed, exact-head-tested behavior may be adopted.

## Assistant collaboration design

The assistant acts as the integration intelligence layer: interpret goals, inspect authorized capability surfaces, select tools, translate provider responses into minimal evidence, compare contracts, propose routes/recovery and generate tests/documentation. Tool permissions remain those explicitly granted by connected services. The assistant does not acquire independent account ownership, self-replicate, rewrite its base model or autonomously expand permissions.

“Self-improvement” is a measurable engineering loop over adapter contracts, routing policies, evaluation fixtures and operational documentation. “Quantum replication” is parallel isolated Q-Branch experimentation, not model cloning. Promotion is gated by evidence, review and explicit approval.

## Planes and satellites

- Control plane: assistant orchestration, capability registry, policy planner and evidence intelligence.
- Runtime plane: existing KAPAY Pages, Workers, Supabase Edge Functions and application.
- Data plane: existing Supabase source of truth; no duplicate database or CRM.
- Governance plane: approvals, scopes, audit, cost ceilings and release controls.
- Satellite adapters: GitHub/Cloudflare/Supabase first; Exa/TinyFish research, n8n/Apps Script, Telegram, Google Workspace, AI providers and affiliate networks remain candidate surfaces until separately evidenced.

Never move secrets, customer data, financial records or production authority between planes merely to replicate a successful integration.

## Known concurrent candidate

PR #26 / `feature/acat-3a16-event-driven-cognitive-federation` contains a parallel event observer. Source inspection found duplicate constant/method declarations, regex escaping that requires runtime verification, and test methods outside the test class. It is not used as this branch's code base and must not be merged until repaired and checked. PR #25 is the verified base for this 3A.17 candidate.

## Release gates

- Ruby syntax and all offline tests pass.
- Strict schema parses and synthetic report validates.
- No provider invocation, network/credential access, production route or mutation.
- Exact-head CI and Cloudflare Preview required.
- Existing Supabase CRM RLS, migration provenance, affiliate ingress/postback and development-branch blockers remain release blockers.
- PR stays Draft/unmerged; production activation requires separate explicit approval.

**Decision:** 3A.17 implements a deterministic, evidence-aware routing and recovery recommendation layer. Live event intake, live failover and automated remediation are separate future steps.

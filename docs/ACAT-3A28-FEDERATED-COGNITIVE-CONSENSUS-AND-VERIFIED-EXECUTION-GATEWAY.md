# ACAT 3A.28 — Federated Cognitive Consensus & Verified Execution Gateway

**Status:** Draft candidate; offline deterministic evaluator.  
**Base:** ACAT 3A.27 Federated Integration Control Plane (PR #47, exact base `516e416c55063dab56ea9f8c762047c6aaff6c11`).  
**Reconciled input:** parallel ACAT 3A.27 Cognitive Routing & Multi-Agent Consensus (PR #43, head `9e77f7300189bbe3895eb7b9169c087fdf6af1a6`).  
**Branch:** `feature/acat-3a28-cognitive-consensus-execution-gateway`.

## Purpose

Unify the two parallel 3A.27 lines without merging their divergent histories or duplicating the capability router. The existing federated control plane remains the single deterministic provider-ranking component; the cognitive consensus evaluator remains the independent-review component; this gateway composes their outputs and enforces a final approval boundary.

## Decision pipeline

`NORMALIZE EVIDENCE → FILTER CAPABILITIES/SCOPES → RANK PROVIDERS → INDEPENDENT CONSENSUS → CROSS-CHECK WINNER → HUMAN APPROVAL → EXECUTION (separate system)`

1. **Federated provider plan:** reuse `ACAT::ControlPlane`; exact capability and scope, connected/tested status, read-only, free/existing quota, fresh evidence, development/preview/test only.
2. **Cognitive consensus:** reuse `ACAT::CognitiveRoutingConsensus`; minimum two distinct evaluator IDs per route, reject/abstain/dissent fails closed, unverified evidence or ineligible capability blocks consensus, multiple winners remain ambiguous.
3. **Cross-check:** consensus winner must equal the first deterministic provider candidate. A disagreement between ranking and consensus produces `hold`, never a silent fallback.
4. **Approval boundary:** matching result becomes `approval_required`, not an execution command. Owner approval is not inferred or fabricated.
5. **Execution boundary:** this stage does not invoke a provider. A future execution adapter must independently validate approval identity, resource, scope, environment, expiry, idempotency key, budget and audit correlation.

## Federated satellite roles

| Satellite | Intended evidence/capability | Boundary |
|---|---|---|
| GitHub | source, branches, PRs, workflow/check evidence | feature-branch writes only when authorized; no auto-merge |
| Cloudflare | Pages/Workers inventory, preview and deployment evidence | Pages Preview is not Workers Builds Preview; production deploy separate |
| Supabase | project/schema/migration/function health evidence | current CRM RLS and migration provenance blockers remain release gates |
| Exa / Context7 | external research and current technical documentation | source-bound citations; research does not grant execution authority |
| TinyFish | authorized browser observations | bounded user-directed browser work; no credential or data-boundary bypass |
| PostHog | product telemetry and operational signals | minimize personal data; telemetry is not authorization |
| n8n / Apps Script | workflow orchestration candidates | inventory existing instances first; free-tier limits and owner scopes |
| Telegram | approval notifications and operational alerts | allowlisted chats; no secrets or unnecessary customer data |
| AI providers | classification, synthesis, extraction, evaluation | free-tier first, hard budget, redaction, no silent paid fallback |
| Affiliate providers | conversion and attribution events | signature, idempotency, reconciliation and financial approval required |

These are target capability mappings, not claims that every satellite is currently live-connected or activated.

## Engineering note — assistant collaboration model

The assistant is an architecture and coordination layer, not a disguised third-party service and not an autonomous copy of itself. It can map provider APIs, draft adapters, normalize permitted evidence, compare alternatives, generate tests and maintain integration documentation. Provider-native API calls must still occur through the relevant authorized connector or runtime, under that provider's own identity and permissions.

“Self-improvement” is operationalized as a reproducible loop:

`OBSERVE → DIAGNOSE → DESIGN → PROTOTYPE → TEST → SHADOW → REVIEW → PROMOTE`

“Quantum replication” means parallel isolated Q-Branches (Lean / Integrity / Resilient) with identical synthetic fixtures, reproducible outputs and comparative evaluation. Only verified code/contracts/documentation may be promoted. Secrets, PII, sessions, tokens and production authority are never replicated.

A consensus is not proof of truth: evaluators can share correlated blind spots. Distinct evaluator IDs are a structural quorum check, not cryptographic proof of independent people, models or organizations. Before any live execution, evaluator identity and independence require authenticated, source-bound attestations; the offline evaluator does not establish them. Source provenance, freshness, evidence-bound assessments, explicit uncertainty and human accountability remain mandatory.

## Acceptance and non-goals

- offline deterministic execution only;
- strict schema and digest validation;
- tests for disagreement, abstention, insufficient quorum, ambiguous winners, ranking/consensus mismatch, policy denial and tamper detection;
- no network, provider calls, credential access, DB writes, external writes, production mutations, paid fallback, automatic failover, merge or deploy;
- no Supabase schema/RLS/Auth/Edge Function change and no Cloudflare Worker/route/binding/secret change.

CI success proves the offline contract only. It does not prove live provider connectivity, provider authenticity or production readiness.

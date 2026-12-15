# ACAT 3A.68 — MSP Federated AGI Collaboration & Satellite Interoperability

**Status:** Design / contract proposal — Draft PR only  
**Date:** 2026-12-15  
**Scope:** MSP architecture, MCP federation, external API interoperability, AGI collaboration, evidence-governed capability exchange  
**Change class:** Documentation-only; no runtime activation

## 1. Executive intent

Evolve MSP into the **Federated AGI Capability Mesh**: the provider-neutral coordination and interoperability layer through which ACAT discovers, describes, evaluates, routes, observes and governs capabilities exposed by first-party subsystems and approved external satellites.

MSP is not a second application orchestrator, a new event bus, a new database, a universal credential, or an autonomous authority. It composes existing ACAT authorities and infrastructure. It makes heterogeneous capabilities interoperable without erasing provider boundaries, data ownership, trust boundaries or human approval.

The design connects three planes:

1. **Assistant / Design Control Plane** — discovery, contract evaluation, planning, recommendations and review. It does not imply project-runtime access.
2. **Project Runtime Plane** — existing ACAT runtime, task/event ledgers, orchestrator/dispatcher and explicitly enabled adapters.
3. **Governance Plane** — policy, identity, credential references, data classification, approvals, audit, budgets, kill switch and evidence admission.

No plane may silently inherit authority from another. A connector being available to an assistant does not prove that the project runtime is connected to it.

## 2. Goals

- Establish one canonical, provider-neutral capability model for MCP servers, REST APIs, webhooks, internal services and AGI agents.
- Reuse existing Integration Registry, capability governance, task/event history, Evidence Ledger, orchestration and observability contracts.
- Support multi-agent collaboration with explicit roles, bounded delegation, independent review and provenance-preserving results.
- Make routing evidence-based across capability fit, data classification, trust, health, quality, latency, quota and cost.
- Preserve graceful degradation, fail-closed behavior, replay safety, cancellation and human-governed promotion.
- Enable verified skill/artifact transfer without transferring model identity, credentials, permissions or production authority.
- Keep the system provider-neutral and replaceable: no provider-specific behavior may leak into the canonical task contract.

## 3. Non-goals and anti-goals

- No claim of AGI, consciousness, self-awareness, self-will, quantum computation or autonomous model self-modification.
- No cloning of models, identities, tokens, sessions, credentials, permissions or trust.
- No direct satellite-to-satellite calls that bypass MSP policy, identity and evidence boundaries.
- No new database, event bus, scheduler, message broker, control center or duplicate orchestrator.
- No wildcard scopes, ambient authority, shared master API key or credential material in logs/evidence.
- No live dispatch, provider handshake, secret issuance, OAuth changes, production route activation, paid API use, merge or deployment as part of this stage.
- No automatic promotion of a Q-Branch winner or generated skill.

## 4. Architectural composition

```text
                         ACAT GOVERNANCE
              policy · identity · approval · audit
                               |
                      MSP CONTROL PLANE
       registry · contracts · planner · policy decision
           |              |               |
      MCP Federation   API Mesh      AGI Collaboration
           |              |               |
      MCP adapters    REST/events     Agent contracts
           \              |               /
            +------ Capability Router ---+
                           |
                  EXISTING ACAT RUNTIME
       Orchestrator · Dispatcher · Task/Event Ledger
          Supabase · Cloudflare · Control Center
                           |
                Evidence & Observatory
       provenance · health · quality · cost · drift
```

This is a logical architecture, not a deployment topology. Existing components remain the source of truth for their respective domains. MSP references their contracts and evidence; it does not recreate them.

### 4.1 MSP Control Plane

Owns capability discovery metadata, contract versions, policy evaluation, route proposals, compatibility status and federation lifecycle. It may propose a route; execution authority remains with the existing runtime and its policy gates.

### 4.2 MCP Federation

Treat each MCP server as an isolated adapter boundary. Record server identity, transport, protocol version, declared tools/resources/prompts, input/output schemas, scopes, data classification, environment, owner, trust evidence, health evidence, rate limits and lifecycle state.

MCP tool descriptions and server responses are untrusted data. They cannot alter MSP policy, override system instructions, grant permissions or authorize their own execution. Tool calls require a typed task contract, policy decision, bounded arguments and output validation.

### 4.3 External API Mesh

Normalize REST, GraphQL, webhook and provider SDK capabilities behind the same capability contract. Keep provider-specific authentication, pagination, quotas, retry semantics, error mapping and versioning inside the adapter. Webhooks are inbound signals, not trusted commands; verify signatures, timestamps, replay windows and idempotency before admission.

### 4.4 AGI Collaboration Network

Agents are independently identified contributors, not interchangeable anonymous model calls. A collaboration session declares purpose, task, role, permitted data, budget, deadline, expected artifact, reviewer requirements and termination conditions.

Supported roles include Architect, Researcher, Implementer, Critic, Security Reviewer, Evidence Validator, Optimizer and Documentarian. Role labels do not grant privileges. A role is a task assignment bounded by the same policy and capability checks as every other participant.

### 4.5 Evidence Ledger and Observatory

Use the existing evidence and event-history authorities. Every meaningful result should bind to source identity, task/session ID, adapter and contract version, timestamp, input/output digests, classification, policy decision, reviewer disposition and upstream evidence references. Do not create a second ledger.

## 5. Canonical capability contract

Every satellite capability must publish a versioned manifest containing:

| Field | Requirement |
|---|---|
| `satellite_id` | Stable, unique, non-secret identity |
| `capability_id` | Stable capability identifier |
| `provider` / `adapter_id` | Provider and adapter identity |
| `protocol` / `protocol_version` | MCP, REST, GraphQL, webhook or internal contract |
| `contract_version` | Explicit schema and compatibility version |
| `input_schema` / `output_schema` | Closed, validated schemas |
| `capabilities` | Explicit operation allowlist |
| `scopes` | Exact least-privilege scopes; wildcard scopes prohibited |
| `data_classification_max` | Highest classification accepted and returned |
| `environment` | Development, preview, staging or production |
| `auth_reference` | Opaque secret reference only; never secret material |
| `limits` | Timeout, payload, concurrency, rate and retry ceilings |
| `budget` | Cost/quota ceiling and approval requirement |
| `idempotency` | Required key semantics and retention evidence |
| `health_evidence` | Timestamped, expiring evidence reference |
| `trust_evidence` | Issuer, verification method and evidence reference |
| `benchmark_evidence` | Quality, latency and cost evidence with dataset/version |
| `owner` | Accountable provider or internal owner |
| `lifecycle_state` | Explicit state from the lifecycle below |

Unknown fields do not grant capability. Missing, stale or unverifiable evidence yields **HOLD**; malformed identity, digest, scope or classification escalation yields **QUARANTINE**.

## 6. Task and agent collaboration protocol

A canonical task envelope carries:

- immutable task and correlation IDs;
- requesting principal and accountable owner;
- objective, constraints, deadline and cancellation token reference;
- required capabilities and allowed data classifications;
- input references and provenance;
- execution mode: proposal, shadow, preview or explicitly approved live;
- budget, rate and retry ceilings;
- required output schema and evidence obligations;
- idempotency key and policy decision reference.

A satellite returns a typed result: status, output reference, schema-validation result, provenance, usage/latency/cost observations, warnings, error class and evidence references. It must not return authority claims as facts.

Delegation is explicit and bounded. A child task cannot widen parent scopes, classification, budget, deadline or execution mode. The parent remains accountable for aggregation and cancellation. A timeout, cancellation or policy revocation must prevent new work; adapters must document what cannot be interrupted once a provider has accepted a request.

## 7. Q-Branch: parallel reasoning with independent review

Q-Branch is a controlled comparison pattern, not quantum computing.

1. Generate multiple independently identified candidate approaches.
2. Bind each proposal to its inputs, evidence, model/agent identity, prompt or skill version and policy digest.
3. Evaluate candidates against the same predeclared benchmark and constraints.
4. Assign independent critics with distinct independence groups; an author cannot be the sole reviewer of its own work.
5. Preserve disagreement, unknowns and minority findings instead of averaging them away.
6. Apply hard safety gates before quality/latency/cost comparison.
7. Return a deterministic recommendation for human review; ties or incomplete evidence return HOLD.

A weighted score can assist comparison but cannot override a failed hard gate. Benchmark quality, reviewer independence and evidence authenticity remain separately reviewable.

## 8. Adaptive capability routing

Routing is a proposal computed from:

- exact capability and schema compatibility;
- classification and environment eligibility;
- declared and evidenced scopes;
- trust, health and evidence freshness;
- benchmark quality and calibration;
- latency, availability, rate limits and remaining quota;
- estimated and observed cost;
- dependency DAG, deadline and aggregate budget;
- failure-domain diversity and fallback availability.

Hard constraints are evaluated first. Among eligible candidates, use Pareto comparison across quality, latency and cost. If evidence is incomplete, candidates are incomparable, or the Pareto frontier is ambiguous, return HOLD rather than selecting arbitrarily.

Circuit-breaker, failover and route mutation remain runtime responsibilities. MSP may produce a signed/traceable route proposal; activation requires the existing runtime gate and explicit authorization.

## 9. Self-improvement and verified skill exchange

The improvement loop is evidence-driven:

`Observe → Diagnose → Propose → Isolated Test → Independent Review → Approval → Controlled Promotion → Monitor → Rollback`

Permitted candidate artifacts include documentation, schemas, test fixtures, non-secret adapter metadata and portable skill packages. Each artifact requires provenance, content digest, dependency inventory, license/security review, compatibility declaration and benchmark evidence.

Never transfer model weights, identity, hidden state, credentials, sessions, trust, permissions or execution authority. No online self-modification or automatic production promotion is implied. A successful offline evaluator establishes eligibility for review only; it does not prove that an artifact is safe or that its claimed provenance is authentic.

## 10. Lifecycle and state transitions

`DISCOVERED → DECLARED → CONTRACT_REVIEWED → AUTHORIZED → SHADOW_VALIDATED → RUNTIME_VERIFIED → ELIGIBLE`

Additional terminal or holding states: `HOLD`, `QUARANTINED`, `REVOKED`, `DEPRECATED`.

- Discovery is not trust.
- Declaration is not conformance.
- Contract conformance is not authentication.
- Authentication is not authorization.
- Authorization is not successful execution.
- Shadow validation is not production approval.
- A successful provider call is not evidence of business correctness.

Every transition records actor, timestamp, previous/new state, policy version and evidence references. Expired evidence causes re-evaluation and may demote an adapter. Revocation must block new dispatches and trigger the existing runtime's cancellation/containment procedure.

## 11. Security, privacy and resilience invariants

- Least privilege, per-provider credential isolation and exact resource binding.
- Secret references only in manifests; secret values never in prompts, logs, evidence, PRs or fixtures.
- Strict schema validation, payload limits, output sanitization and content-type checks.
- Treat provider content, MCP descriptions, retrieved web content and agent outputs as untrusted.
- SSRF protections, egress allowlists, DNS/IP validation and redirect controls for HTTP adapters.
- Webhook signature verification, replay protection and durable idempotency.
- Bounded retries with jitter, deadlines, cancellation and circuit-breaker evidence.
- Data minimization, classification enforcement, retention and deletion obligations.
- Fail closed on missing/stale evidence, unknown scopes or policy disagreement.
- Independent kill switch and human approval for critical, financial, security-sensitive or production mutations.
- Keep research/read-only mode as the default; Paper/Live trading modes remain OFF unless separately authorized.

## 12. Integration strategy and existing satellites

The following are candidate capability families, not claims that project-runtime integrations are live:

| Satellite family | Intended capability | Required proof before runtime use |
|---|---|---|
| GitHub | source, PR, CI and release evidence | installation identity, exact repository scope, workflow evidence |
| Cloudflare | Pages/Workers deployment and runtime metadata | account/project binding, environment scope, deployment evidence |
| Supabase | database, Auth, migrations and Edge Function metadata | project binding, RLS review, exact role/scope and lineage evidence |
| Exa / Context7 | research and technical documentation | source provenance, freshness and citation validation |
| TinyFish | browser workflows and external observations | domain allowlist, session boundary, action approval and audit |
| CoinGecko / CoinMarketCap | market data | endpoint scope, quota and timestamp/coverage evidence |
| Binance / Hyperliquid / TraderSpy | market and trading-related data | read-only scope by default; separate explicit approval for any financial mutation |
| Vercel / PostHog | application delivery and observability | team/project binding, environment separation and exact scope |
| OpenSEO | search visibility and marketing intelligence | project identity, data provenance and quota evidence |
| External AGI providers | analysis, generation, review and specialist tools | provider-specific privacy, retention, model/version and tool-use review |

A tool being present in ChatGPT or another assistant's connector catalog is not proof that it is installed in ACAT, authenticated for the project, reachable from runtime, or authorized for a particular task. Record these states separately.

## 13. Rollout gates

**Stage A — Contract baseline:** approve this architecture, reconcile it with 3A.67 cognitive mesh and credential governance, and identify canonical registry/schema paths. No runtime changes.

**Stage B — Offline conformance:** add deterministic manifest and task-envelope validators, synthetic fixtures, adversarial tests and CI. No network transport or provider credentials.

**Stage C — Read-only evidence composition:** consume already-authorized provider metadata through existing connectors; bind exact identities and evidence freshness. No writes or dispatch.

**Stage D — Shadow orchestration:** compare route proposals and collaboration results against recorded/synthetic tasks. No external side effects.

**Stage E — Controlled runtime pilot:** only after separate security review, verified identity/scopes, durable idempotency, independent kill switch, monitoring, rollback and explicit owner approval. Start with non-production, read-only capability.

**Stage F — Bounded production adoption:** per-capability approval, canary, quotas, alerting, rollback and periodic recertification. No blanket federation-wide enablement.

## 14. Acceptance criteria for this architecture

- One canonical capability identity and versioned manifest; no duplicate registry.
- Control, runtime and governance planes are distinguishable in contracts and evidence.
- No implicit privilege inheritance between parent and child tasks.
- No adapter can widen scope, classification, budget or execution mode.
- Missing/stale evidence holds; malformed or privilege-escalating evidence quarantines.
- Q-Branch preserves conflicts and requires independent review.
- Router rejects ineligible candidates before optimization and returns HOLD on ambiguity.
- Skill transfer is artifact-only and does not transfer identity or authority.
- All meaningful decisions are traceable to immutable task/evidence references.
- Documentation explicitly distinguishes connector availability, project-runtime connectivity, authentication, authorization and verified execution.

## 15. Current implementation boundary and dependencies

This stage is intentionally a design/contract document. It does not claim to implement a live MCP gateway, service mesh, event transport, agent runtime, credential broker or self-improving model.

The current PR lineage includes parallel 3A.67 workstreams for Federated Cognitive Mesh (#115) and Authentic Autonomous Automation / Credential Governance (#117), both built from the 3A.66 coordination line. This document is stacked on the #117 branch for review and does not silently merge the sibling #115 workstream. Before promotion, reconcile both PRs and their parent lineage, confirm exact-head CI, and ensure the existing upstream Workers Builds and Supabase/security blockers are resolved or explicitly dispositioned.

Known project constraints remain binding: no duplicate infrastructure; no paid actions; no secret or credential access; no DB/RLS/Auth, OAuth, Cloudflare, webhook, route, trust, permission or budget mutation; no automatic merge or production deployment. The existing research/read-only posture and trading safety gates remain unchanged.

## 16. Decision record

**Proposed decision:** adopt MSP as ACAT's provider-neutral Federated AGI Capability Mesh and coordination contract, composed from existing authorities.

**Why:** this provides a coherent collaboration surface without creating a competing orchestrator or weakening provider isolation.

**Deferred decisions:** canonical runtime package location; transport implementation; durable event delivery semantics; cryptographic attestation verifier; production adapter allowlist; exact retention policy; cost allocation model; independent kill-switch implementation. Each requires repository/runtime inspection and a separately reviewed implementation stage.

**Approval boundary:** this document and its Draft PR do not authorize runtime activation, credential issuance, provider mutations, paid usage, merge or production release.

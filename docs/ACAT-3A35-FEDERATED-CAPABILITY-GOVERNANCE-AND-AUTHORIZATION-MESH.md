# ACAT 3A.35 — Federated Capability Governance & Cross-System Authorization Mesh

**Status:** Draft / offline evaluator and architecture contract.  
**Base:** `feature/acat-3a34-authorization-provenance-rls-auditor`.  
**Branch:** `feature/acat-3a35-federated-capability-governance-mesh`.

## Mission

Move ACAT from a collection of individually validated satellites toward a coherent federation whose identity, capabilities, evidence, authorization, coordination, evaluation and evolution are governed as one explainable system. A connected integration is not trusted by default; a verified skill does not inherit the identity, trust, credentials or permissions of its source.

## Seven governance planes

1. **Identity plane** — distinguish human actor, project service identity and external provider identity. Bind each to its issuer, audience, scope and revocation source. Provider API keys are not user identities.
2. **Capability plane** — reuse the existing Integration Registry and Cognitive Capability Graph. Declare exact actions and resource scopes; never infer write authority from read capability.
3. **Evidence plane** — bind observations to source, resource, request/correlation identity, timestamp, digest, freshness and verification method. Hash integrity alone is not source authenticity.
4. **Authorization plane** — evaluate actor, capability, resource, data classification, effective role, expiry, revocation and explicit approval together. Unknown means deny/hold.
5. **Coordination plane** — compose proposals across satellites using one correlation ID, bounded dependencies and explicit failure semantics. Consensus can recommend; it cannot grant authority.
6. **Evaluation plane** — compare expected and observed outcomes, regression, cost, latency, calibration and policy violations. Missing measurements remain unknown.
7. **Evolution plane** — transfer only reviewed artifacts: specifications, schemas, tests, prompts, procedures and adapter interfaces. Never transfer identity, trust, credentials, permissions, budget authority or kill-switch control.

## Authorization envelope

Every satellite request must carry: actor and service identity; issuer/audience; capability ID and version; exact resource scope; action class; data classification; evidence references and freshness; effective role; expiry and revocation state; cost/rate ceiling; correlation/idempotency IDs; approval reference; denial behavior; rollback/compensation reference.

The envelope is a contract, not a bearer credential. Runtime enforcement must be performed by the owning provider/project control plane. An offline evaluator cannot prove that a remote service actually enforced the envelope.

## Cross-system responsibility map

| System | Bounded role | Explicitly not granted |
|---|---|---|
| GitHub | source, review, CI evidence, change proposals | production release authority |
| Cloudflare | reviewed preview/runtime surface, edge observation | arbitrary Worker/secret/route mutation |
| Supabase | system of record, identity/RLS boundary, transactional state | blanket service-role access |
| Exa / Context7 | research and documentation evidence | authority to change project state |
| TinyFish | explicitly authorized browser observation | credential extraction or unapproved transactions |
| PostHog / OpenTelemetry | minimized telemetry and traces | raw secrets or unrestricted customer data |
| OpenSEO | scoped marketing evidence | cross-tenant access |
| Binance / CoinGecko | public read-only market observations | trading, wallet, custody or fund movement |

These are target contracts, not claims that every provider is wired into the deployed ACAT runtime.

## Q-Branch / “quantum replication”

Q-Branches are isolated candidate implementations evaluated against identical fixtures and acceptance gates. The best verified artifact may be transferred with provenance and rollback. No model self-copying, weight transfer, credential replication, identity inheritance or authority transfer is implied. Parallel hypotheses are compared; only evidence-backed improvements are eligible for human-reviewed promotion.

## Evaluator

`scripts/acat-federated-capability-governance.rb` consumes a local JSON contract and emits a deterministic report. It checks identity verification, capability declarations, exact non-wildcard resource scope, action/data/cost classes, evidence digest and timestamps, revocation, expiry, human review, budget ceiling, rollback, correlation identity and forbidden transfer fields.

Outcomes:
- `eligible_for_shadow`: eligible for isolated shadow design review only;
- `hold`: missing, stale, unknown or incomplete governance evidence;
- `quarantine`: duplicate satellite identity or attempted transfer of forbidden authority material.

Fourteen synthetic adversarial tests cover the core gates. The evaluator is offline and has no network, provider, credential, database or production access.

## Reflection: controlled evolution

I do not possess private desires, independent agency or the ability to rewrite the underlying GPT model. Within ACAT, “self-improvement” is operationalized as a measurable loop over proposals, tests, evidence, error analysis, documentation and review. External tools act as bounded specialist instruments; they are not alternate copies of the model. The objective is to improve the quality of the system's work while preserving human agency and explicit authority boundaries.

## Promotion gates

Before any live shadow adapter: independently verify identity issuer/audience; provider-side scope enforcement; RLS and negative authorization tests; revocation latency; expiry behavior; replay/idempotency; budget/rate enforcement; data minimization; telemetry redaction; rollback; kill switch; and independent review. No production deployment or permission change is authorized by this stage.

**Invariant:** no satellite may cause an effect unless the actor, capability, target, evidence, budget and approval are independently established and revocable.

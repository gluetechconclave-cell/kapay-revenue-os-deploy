# ACAT 3A.61 — Federated Capability Runtime & Least-Privilege Access

**Status:** Draft / offline policy evaluator / no credentials or grants issued.  
**Parent:** 3A.60 Skill Supply-Chain Gate.

## Mission
Provide one capability contract for ACAT satellites and external adapters. Replace implicit trust and broad API access with explicit subject, adapter, resource, action, purpose, audience, scope, TTL, budget, approval and revocation evidence.

## Capability envelope
- Subject and adapter identity; resource/action/purpose/audience.
- Exact allowlisted scopes; wildcard and unknown scopes denied.
- Pinned policy and revocation snapshot digests.
- Maximum TTL 60 minutes; explicit call/cost budget ceilings.
- Mutating scopes require explicit human approval evidence.
- Decision report has deterministic digest and secret-free audit correlation.

## Decisions
- `capability_request_eligible_for_human_review`: request is structurally within the declared policy; not a grant.
- `hold`: missing evidence, invalid time window, missing approval or incomplete policy.
- `deny`: forbidden action, unknown/wildcard/escalated scope, budget overrun or rejected approval.

## Adapter federation
Adapters are replaceable and capability-scoped: GitHub (read/review/draft PR), Cloudflare (Pages/Workers read), Supabase (metadata/read), external AI/search/automation (purpose-bound invocation). Each adapter has its own audience, policy pin, rate/budget envelope, audit correlation and revocation path. No adapter inherits another adapter's scope.

## Runtime boundary
This PR implements an offline policy review evaluator only. It does not mint tokens, issue credentials, call providers, execute tasks, write Memory/DB, mutate routes/trust/permissions/budgets, merge, deploy or change production.

Production enforcement requires a separately deployed broker: short-lived audience-bound credentials, exact scope attenuation, atomic revocation, idempotent request ledger, rate limits, secret isolation, tamper-evident audit, circuit breaker and independent kill switch. Broker deployment requires a separate approved change and security review.

## ACAT interaction model
Cognitive Engine proposes intent; Orchestrator decomposes work; Capability Gate evaluates least privilege; adapter performs only approved action; Verification Engine checks evidence; Memory admission remains human-governed. Research, Evolution and Alignment receive evidence, never inherited credentials. This is the capability firewall between cognition and execution.

## Governance
Deny by default. No wildcard scopes. No credential propagation between satellites. No automatic authority expansion. Human approval for mutations. Every request has TTL, budget, purpose and audit correlation. Revoke before rotate; test rollback and kill switch before promotion.

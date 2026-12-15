# ACAT 3A.64 — Federated Adapter Conformance & Drift Reconciliation

**Status:** Draft / offline contract evaluator / human review only.  
**Parent:** 3A.63 Adaptive Cognitive Orchestration.  
**Composes:** 3A.53 adapter contract, 3A.60 supply-chain lineage, 3A.61 capability firewall, 3A.62 evidence exchange, 3A.63 adaptive route proposals.

## Purpose
Establish one conformance gate for every satellite adapter so that declared capabilities, observed scopes, runtime plane, evidence freshness, cost class and side-effect controls remain aligned. The gate detects drift before routing or activation. It does not create a new gateway, provider registry, scheduler, database or event bus.

## Provider-neutral integration model
The registry describes *what a provider may do*; evidence records describe *what was actually observed*; the conformance evaluator compares the two. Provider adapters remain replaceable and must expose:
- stable provider and adapter identity plus contract version;
- exact capability and scope allowlists (wildcards denied);
- data classification ceiling and runtime plane;
- environment and operation class;
- cost/quota class, timeout and retry semantics;
- idempotency and audit support for side-effecting operations;
- evidence digest, source identity, observation time and freshness limit.

Assistant Control Plane connectors and Project Runtime Plane adapters are separate trust domains. A connected ChatGPT tool is not evidence that the deployed KAPAY runtime has the same provider connection, credentials, scopes or availability.

## Conformance rules
1. Reject secret-bearing evidence payloads; only secret-free metadata and digest references are accepted.
2. Observed scopes/capabilities must be subsets of the declared contract. Unknown, wildcard or escalated authority is quarantined.
3. Enforce data classification and runtime-plane boundaries.
4. Stale or incomplete evidence, inactive/degraded providers, environment mismatch and unapproved paid capability return hold.
5. Write, deploy, messaging and financial operations require explicit human approval, audit support and idempotency where applicable.
6. Return a deterministic report with per-adapter findings, no inferred connectivity and no authority grants.

## Provider coverage
Use the same contract for GitHub, Cloudflare Pages/Workers, Supabase, research/search, AI inference, automation, analytics, finance/market-data and messaging satellites. Register only providers supported by observed evidence. Provider-specific API availability, pricing and rate limits must be refreshed at integration time; do not infer them from names or assistant tool discovery.

## Decisions
- `adapter_conformance_ready_for_human_review`: all adapters match declared contracts and safety controls.
- `hold`: missing/stale evidence, degraded provider, environment mismatch, unapproved paid capability or incomplete side-effect controls.
- `quarantine`: secret-bearing fields, wildcard/unknown scope, undeclared capability, classification escalation, duplicate identity or malformed evidence.

## Safety
Offline evaluation only. No provider calls, OAuth changes, credential issuance, secret reads, token minting, webhook activation, dispatch, event persistence, database writes, runtime route changes, merge, deployment or production mutation. A passing report is not an authorization. Live enforcement requires a separately approved capability broker, authenticated adapters, durable idempotency, independent audit and rollback.

## Q-Branch and controlled replication
Parallel branches may propose different adapters or mappings against the same contract and fixtures. Compare conformance, false-accept rate, false-deny rate, evidence freshness, latency and cost. Transfer only reviewed adapter code, schemas, tests and documentation; never transfer credentials, identity, trust roots, permissions or production authority.

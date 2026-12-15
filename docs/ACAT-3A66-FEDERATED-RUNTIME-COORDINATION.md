# ACAT 3A.66 — Federated Runtime Coordination Contract & Adapter Readiness

## Purpose

Define a common, reviewable contract for coordination across existing external systems and ACAT runtime adapters. This layer bridges the observability snapshot (3A.65), capability policy (3A.61), evidence exchange (3A.62) and adaptive orchestration proposal (3A.63). It does not execute handshakes or coordinate live workloads.

## Adapter domains

The contract can describe existing GitHub source/CI, Cloudflare Pages, Cloudflare Workers, Supabase and separately approved external AI providers. These are logical adapter domains, not a claim that each is connected, healthy, configured or production-ready. Their real status must be established from fresh, independently sourced evidence.

## Contract fields

Each adapter declaration binds:
- stable adapter and system identity;
- protocol and schema versions plus schema digest;
- exact capability reference and least-privilege scopes;
- data-classification ceiling;
- trust, health and observability evidence digests;
- evidence timestamp and bounded expiry;
- declared idempotency, cancellation, audit and independent kill-switch properties;
- adapter state and human-review requirement.

Wildcards, unknown scopes, unsupported classification, malformed digests, duplicate adapter IDs and inconsistent protocol/schema declarations are quarantined. Missing or stale evidence, unavailable adapters, absent safety properties or unverified readiness produce hold. No adapter is deemed operational merely because a contract says so.

## Coordination model

The evaluator checks that declarations are structurally compatible and that every required adapter domain is represented. It produces a coordination proposal for human review, including adapter readiness, missing evidence and incompatible contract reasons. It does not negotiate protocols, issue credentials, mint capability tokens, establish sessions, poll health endpoints, invoke APIs, dispatch tasks, deliver events or perform retries.

## Existing infrastructure policy

Reuse existing approved GitHub, Cloudflare and Supabase surfaces. Do not create a duplicate gateway, service mesh, database, queue, scheduler, telemetry backend or credential broker. Before enabling a real adapter, inventory its current owner, endpoint, authentication mode, data residency/classification, rate limits, retention, failure behavior, audit source and rollback path.

## Security and authority

Deny by default. Scopes are exact, bounded and audience-specific. Credentials are never included in declarations. Short-lived credentials, atomic revocation, durable idempotency, cancellation propagation, circuit breakers, secret isolation, tamper-evident audit and an independent kill switch must be enforced by a separately reviewed runtime broker before any execution integration.

All authority flags remain false: provider invocation, task dispatch, event delivery, credential issuance/access, Memory/DB writes, route/policy/trust/permission/budget changes, remediation, merge and deployment. Human approval is required.

## Decisions

- `runtime_coordination_contract_coherent_for_human_review`: complete, fresh, internally compatible declarations; not proof of live connectivity.
- `hold`: missing/stale evidence, degraded/unavailable adapter, incomplete safety controls or unverified operational status.
- `quarantine`: malformed/duplicate identity, invalid digest, wildcard/unknown scope, classification escalation or prohibited secret material.

## Limitations

This is an offline contract evaluator, not a service mesh, runtime broker, health checker, API gateway, identity provider, workflow engine or production readiness certification. Contract declarations are claims; independent evidence is required to establish actual implementation and operational behavior.

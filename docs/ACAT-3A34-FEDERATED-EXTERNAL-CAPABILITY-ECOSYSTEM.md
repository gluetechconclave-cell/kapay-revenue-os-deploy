# ACAT 3A.34 — Federated External Capability Ecosystem

Status: Draft candidate; offline design and validation only. No provider execution, credential handling, production mutation, merge or deployment.

## Intent

Evolve point-to-point integrations into a governed federation of external capabilities. A provider is not trusted merely because it is listed, reachable, or available as a tool. Every capability has a versioned contract covering identity, operation, scopes, data class, quota, cost, freshness, evidence quality and approval requirements.

**Connect capabilities, not credentials.** Provider APIs remain behind adapters. The ACAT control plane routes intent and evaluates evidence without inheriting provider authority.

## Architecture

1. **Capability Registry** — canonical inventory of providers, capabilities, adapter versions, operations, data classes, scopes, quotas, cost, freshness and lifecycle status.
2. **Adapter Boundary** — provider-specific translation into stable request/response envelopes; no silent scope widening.
3. **Federation Planner** — deterministic selection by policy, availability, cost ceiling, freshness and evidence requirements.
4. **Event & Task Fabric** — stable event identity, schema validation, idempotency, bounded retries, dead-letter quarantine and trace propagation.
5. **Evidence Bridge** — normalized source/resource/request identity, observation time, freshness, digest and limitations. observed is not connected, verified or production-approved.
6. **Policy Guardian** — least privilege, data minimization, cost ceilings, environment isolation and approval gates.
7. **Q-Branch Lab** — isolated candidates tested against identical synthetic fixtures and measured on reliability, latency, evidence coverage, cost and policy compliance.
8. **Verified Replication** — promote only contracts, adapters and tests that pass gates; never replicate secrets, personal data, sessions or production authority.

Lifecycle: DISCOVER → DECLARE → VALIDATE → PLAN → AUTHORIZE → EXECUTE → NORMALIZE → VERIFY → AUDIT. In 3A.34, execution is disabled; declaration, static validation and synthetic evaluation are in scope.

## Provider capability domains

| Domain | Candidate providers | Capability families | Initial posture |
|---|---|---|---|
| Research | Exa | search, content discovery, research evidence | Read-only; quota/cost declared |
| Browser workflows | TinyFish | user-directed navigation, extraction | Approval-gated |
| Product analytics | PostHog | events, insights, errors | Read-only first |
| App delivery | Vercel, Cloudflare | deployment metadata, build evidence, runtime health | Read-only first; deploy/rollback approval-gated |
| Data & identity | Supabase | schema, migrations, auth metadata, edge functions | Read-only; DDL/DML/RLS blocked |
| Workflow automation | n8n, Apps Script | workflow metadata, orchestration | Disabled pending authorization |
| Messaging | Telegram | bot updates, notifications | Outbound messaging requires approval |
| Monetization | Admitad, Rewardful | offers, clicks, conversions, payouts | Contracts first; secrets and payouts excluded |

These are design targets, not claims that every provider account, API, OAuth grant, webhook or runtime adapter is connected.

## Capability contract

Each declaration includes provider/capability IDs; adapter ID and semantic version; operation class (read/write/execute); explicit scopes and data classes; environment allowlist; quota and cost ceiling; timeout/retry/idempotency behavior; evidence type and maximum age; verification method; human approval requirement; prohibited side effects.

Unknown, missing or contradictory fields fail closed. A write-capable operation cannot be labelled read-only.

## Routing and collaboration

Filter by policy before convenience. Rank eligible candidates by evidence quality, freshness, reliability, latency and cost, with deterministic tie-breaking. Providers cannot self-certify evidence. High-impact decisions require independent evaluators and quorum; dissent, abstention, stale evidence or digest mismatch yields approval_required or unknown, never implicit success.

Cross-provider workflows use stable event ID, schema version, trace ID, source identity, timestamp, payload digest and idempotency key. Retries are bounded. Non-idempotent actions require an explicit effect boundary and human approval.

## Cost and quota governance

- Free-tier-first is the default.
- No paid API call, upgrade, subscription, paid browser session or billable action without explicit approval.
- Every adapter declares quota source, reset semantics, estimated cost and hard-stop behavior.
- Missing cost metadata is unknown and ineligible for unattended execution.
- Budget exhaustion pauses a route; it never silently switches to a paid provider.

## Security and data boundaries

- Credentials remain in provider-managed secret stores or authorized connector sessions; never in registry files, logs, fixtures or evidence payloads.
- Keep assistant collaboration, project runtime and governance planes separate.
- Minimize PII; never use CRM contacts or notes as test fixtures.
- Browser automation is user-directed and constrained to allowed domains/actions.
- Production deploys, merges, migrations, RLS/permissions, OAuth scope changes, webhook activation, payouts and mass messaging require explicit approval.
- Read-only evidence does not grant mutation authority.

## Q-Branch / quantum replication model

Create isolated candidate branches with identical fixtures and pinned inputs. Compare deterministic outputs and policy outcomes. Replicate only verified source, schema, tests, provenance and documentation. Branch proliferation is not progress unless it reduces measured uncertainty or improves a declared SLO.

## Self-improvement loop

OBSERVE → CLASSIFY → HYPOTHESIZE → BRANCH → TEST → COMPARE → VERIFY → APPROVE → RELEASE → LEARN.

The assistant collaboration layer can propose adapters, contracts, tests and tool combinations. It cannot alter its underlying model, grant itself credentials, create provider authority or promote its own candidate to production. Improvements are repository artifacts and measurable evaluation results.

## Acceptance criteria

1. Registry/schema parse deterministically.
2. Invalid provider, operation, scope, cost, freshness or approval declarations are rejected.
3. Secrets and PII are excluded from normalized evidence.
4. Free-tier and cost ceilings fail closed when unknown.
5. Read-only and write-capable operations are never conflated.
6. Candidate selection is deterministic for identical inputs.
7. Provider unavailability, stale evidence and evaluator dissent remain explicit.
8. Offline CI makes no provider calls and no production mutations.

## Known blockers carried forward

This stage does not resolve CRM RLS exposure, migration-source provenance, affiliate click-ingress incompatibility, postback atomicity, Supabase leaked-password protection or permissive affiliate payout policies. These remain separate release gates.

## Stage boundary

Execution: not_executed  
Mutations: false  
Provider connections asserted: none  
Production approval: not_granted  
Release state: draft_candidate

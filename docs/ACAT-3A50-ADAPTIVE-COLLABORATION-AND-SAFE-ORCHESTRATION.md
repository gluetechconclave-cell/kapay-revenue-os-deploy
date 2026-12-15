# ACAT 3A.50 — Adaptive Collaboration & Safe Orchestration

## Purpose

Turn the evidence mesh (3A.48–3A.49) into a deterministic planning layer that recommends which satellite capability could handle a task, while keeping planning separate from execution. The planner is an offline decision-support component, not an agent with provider credentials.

## Architecture

`TASK INTENT → CAPABILITY MATCH → POLICY EVALUATION → ROUTE RANKING → APPROVAL CLASSIFICATION → HUMAN REVIEW → EXTERNAL EXECUTOR (OUT OF SCOPE)`

The repository implements only the first five stages. No executor, queue, scheduler, provider API client or persistent task ledger is introduced here.

## Capability federation

Each capability advertises:
- provider and capability identifier;
- supported task types and required scopes;
- read-only / side-effect classification;
- data classes handled;
- health and evidence freshness;
- cost class (free / existing quota / paid / unknown);
- idempotency support and bounded retry declaration;
- human approval requirement.

Capability declarations are claims until backed by current provider evidence and contract tests. Tool availability does not prove app integration, account authorization or production readiness.

## Adaptive routing

The planner:
1. rejects malformed requests and duplicate capability identities;
2. filters providers not in the explicit allowlist;
3. checks task type, scopes and data-class compatibility;
4. excludes unhealthy, stale, paid (unless task explicitly permits paid) or unknown-cost candidates by default;
5. prefers read-only and idempotent capabilities;
6. ranks eligible candidates deterministically using declared reliability, freshness and cost;
7. marks side-effecting or sensitive tasks as `approval_required`;
8. emits a plan only — never executes it.

No probabilistic model or inferred provider behavior is trusted as authorization. Ranking is deterministic and explainable.

## Approval tiers

- `automatic_read_only_candidate`: read-only, non-sensitive, fresh evidence, no external side effect. This is still only a candidate plan; runtime execution is not implemented here.
- `approval_required`: write/side-effect, external communication, personal data, financial or production impact.
- `blocked`: unknown provider, missing scope, stale/unknown health, disallowed cost, unsupported data class or malformed contract.

Human approval is necessary but not sufficient: the eventual executor must independently revalidate identity, scopes, policy, idempotency, evidence freshness and target environment.

## Satellite roles

- GitHub: source, PR and CI evidence; source changes remain review-gated.
- Cloudflare: Pages/Workers deployment evidence; production deploy is a separate approval-gated operation.
- Supabase: schema, migration, auth and data evidence; migrations/RLS/data mutations remain blocked absent explicit approval.
- Exa: external research discovery; retrieved content is untrusted input.
- TinyFish: authorized browser navigation; purchases, submissions, messaging and account changes require approval.
- PostHog: privacy-minimized telemetry; no raw personal event exports by default.
- Vercel: build/deployment evidence when linked to the project.
- n8n / Apps Script: orchestration candidates; triggers, secrets and outbound actions are separately governed.
- Telegram: notifications and approval UI; a Telegram response is not cryptographic identity proof.
- Admitad / Rewardful: affiliate events only after ingress, signature, replay and reconciliation contracts are verified.

Only GitHub, Cloudflare and Supabase have schemas in the current evidence pipeline. Other providers remain documented candidates pending authorized evidence.

## Governance and cost

- Free-tier-first; no paid capability is selected unless the request explicitly permits paid usage.
- Credentials never enter task plans, logs or repository fixtures.
- Least privilege: request scopes must be a subset of capability scopes.
- No cross-tenant data movement unless an independently verified policy allows it.
- PII, secrets, payment data and production changes are sensitive classes.
- Retry only when capability declares idempotency and bounded retry semantics.
- Conflicting evidence or missing provenance yields `blocked` / `unknown`, never optimistic routing.

## Q-Branch / “quantum replication”

Alternative planners and adapter candidates may be developed in isolated branches with identical fixtures. Compare deterministic output, policy coverage, test results and operational cost. Do not replicate credentials, personal data, production authority or autonomous execution. Promote only reviewed behavior with explicit approval and rollback.

## Acceptance criteria

- Strict schemas for task and capability manifests.
- Deterministic route ranking.
- Scope, data class, freshness, health and cost gates.
- Write/sensitive operations cannot become automatic candidates.
- Explainable reason codes for every accepted or rejected candidate.
- Offline synthetic tests and dedicated CI.
- No network, provider calls, credentials, writes, persistence, scheduler or external side effects.

**Evolution is verified capability coordination. A plan is not permission to execute.**

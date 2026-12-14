# ACAT 3A.27 — Federated Integration Control Plane

**Status:** offline planning candidate; provider execution is intentionally absent.
**Parent:** ACAT 3A.26 / PR #45.
**Branch:** `feature/acat-3a27-federated-integration-control-plane`.

## Purpose

Coordinate integrations by capability and policy rather than by hard-coded vendor preference. The control plane accepts normalized provider evidence, filters eligible read-only capabilities, and emits a deterministic route proposal. It does not call providers.

## Provider federation model

- GitHub: source, repository, pull request and workflow evidence.
- Cloudflare: Pages/Workers deployment and configuration evidence.
- Supabase: project, schema, migration and Edge Function evidence.
- Exa/TinyFish: research and browser-observation capabilities, subject to separate connector authorization.
- n8n / Apps Script: workflow execution candidates, not presumed connected.
- AI providers: model inference candidates, with explicit data-classification and cost policy.
- Monetization partners: Admitad/Rewardful remain candidates until OAuth/webhook evidence is verified.

This catalog describes architectural roles, not live connection status. Credentials are never copied into provider evidence.

## Routing policy

A provider candidate is eligible only when:
- status is `connected` or `tested`;
- exact capability and exact scope match;
- `read_only=true`;
- cost class is `free` or `existing_quota`;
- evidence is no older than 24 hours and is not future-dated;
- contract version is syntactically valid;
- latency is known and nonnegative.

Deterministic preference: free tier, freshest evidence, lower latency, stable provider ID. Write-class tasks and production environments are rejected from this planner and require separate approval-controlled workflows.

## Q-Branch experimentation

- **Lean:** minimum eligible provider set and low coordination overhead.
- **Integrity:** strict scope, freshness and contract-drift checks.
- **Resilient:** alternate eligible read-only candidates with bounded recovery recommendations.

All branches consume the same synthetic fixtures. Compare deterministic plans and policy decisions; do not replicate secrets, customer data, provider sessions or production authority.

## Governance

Lifecycle: `DISCOVER → NORMALIZE → CLASSIFY → AUTHORIZE → PLAN → COMPARE → VERIFY → APPROVE → EXECUTE`.

The current implementation ends at PLAN. Execution is deliberately absent. No automatic failover, OAuth changes, webhook activation, paid fallback, production deployment, database mutation or permission escalation is performed.

## Self-improvement stance

The assistant's role is a collaboration and reasoning layer: discover tool capabilities, draft adapters, normalize evidence, compare alternatives, test contracts, document decisions and recommend improvements. It does not claim independent desires, consciousness, self-modification of the base model or autonomous replication. "Quantum replication" is implemented as isolated Q-Branch candidates sharing fixtures and acceptance criteria; only verified code and documentation may be promoted after review.

## Acceptance criteria

1. Deterministic route plan and digest.
2. Exact capability/scope matching.
3. Stale/future evidence excluded.
4. Disconnected, write-capable and paid providers excluded.
5. Production and write tasks rejected.
6. No provider invocation, credentials or external mutation.
7. CI validates schema, syntax and synthetic tests.


## Additional integrity checks

The plan validator rejects duplicate provider identities and a selected provider that is not the first ranked eligible candidate, even if a caller recomputes the non-authenticating SHA-256 envelope. This protects internal plan consistency; it does not authenticate the evidence producer.

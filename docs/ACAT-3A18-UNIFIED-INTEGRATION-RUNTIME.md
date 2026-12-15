# ACAT 3A.18 — Unified Integration Runtime & Cross-Provider Collaboration

**Status:** offline candidate; pending exact-head CI and review.  
**Branch:** \`feature/acat-3a18-unified-integration-runtime\`  
**Base:** verified 3A.17 documentation head \`5e8332584fb3d5896ef285ab8ce69bb2701dbe60\`.

## Intent

Move from a collection of provider-specific connections to a federated runtime that coordinates capabilities through explicit contracts. GitHub, Cloudflare, Supabase, automation platforms, AI providers and future satellites remain independent trust domains; ACAT coordinates evidence and task intent without inheriting their credentials or authority.

## Runtime layers

1. **Ingress normalizer** — validates source identity, event type, timestamps and schema before accepting an event.
2. **Contract negotiator** — selects the highest mutually supported semantic version within the requested major; incompatible major versions are quarantined.
3. **Correlation fabric** — carries event, correlation and causation identifiers across provider boundaries. Correlation is metadata, not authorization.
4. **Idempotency guard** — same key + same payload digest becomes a no-op; same key + different payload digest is quarantined as a conflict.
5. **Task handoff broker** — emits an execution candidate with bounded retry budget; this stage does not invoke providers.
6. **Dead-letter quarantine** — permanent failures and exhausted retries are retained for review; replay requires explicit approval and a fresh authorization check.
7. **Audit ledger** — records allowlisted metadata, decision, reason and payload digest. Credentials and secret values are never copied into audit records.
8. **Policy boundary** — provider scopes, environment, cost class and human approval remain independently enforced by the relevant provider adapter and policy guardian.

## Lifecycle

\`RECEIVE → NORMALIZE → NEGOTIATE CONTRACT → CORRELATE → DEDUPLICATE → AUTHORIZE → PLAN HANDOFF → EXECUTE (separately authorized) → VERIFY → AUDIT\`

This candidate implements the offline planning and validation portion only. Provider execution, live retries, webhook activation, secret resolution, database writes and production mutations are intentionally absent.

## Cross-provider collaboration pattern

- GitHub can publish a workflow/deployment observation.
- Cloudflare can report a Pages/Worker deployment observation.
- Supabase can publish a schema/function/migration observation.
- The event envelope links these observations through correlation and causation IDs.
- A policy-aware planner can propose the next read-only check or isolated preview task.
- The result returns as a new event with the same correlation chain and a new event ID.

No provider is treated as a universal source of truth. Each fact retains its source, observation time, scope, contract version and evidence digest.

## Q-Branch lab / “quantum replication”

Lean, Resilient and Scale variants are separate candidate implementations evaluated against identical synthetic fixtures. They may compare latency, retry behavior, failure containment and evidence completeness. No credentials, personal data, customer payloads or production authority are copied between branches. Promotion requires deterministic tests, exact-head CI, review and explicit approval.

## API collaboration principles

- Capability contracts over vendor-specific assumptions.
- Least privilege and explicit scopes over shared master tokens.
- Version negotiation over silent schema coercion.
- At-least-once delivery with idempotent handling; do not claim exactly-once execution across independent services.
- Bounded retries with backoff policy owned by the future runtime executor.
- Dead-letter replay is manual, audited and re-authorized.
- Free-tier/existing-quota preference; no paid fallback.
- Provider outages degrade only the affected capability; no automatic privilege escalation or blind failover.

## Acceptance criteria

- Stable event identity, correlation and idempotency behavior.
- Conflicting replays are quarantined.
- Unsupported major contracts are quarantined.
- Retry budget is bounded and permanent failures enter dead-letter.
- Audit output contains only allowlisted metadata and digests.
- Plan output explicitly declares no network, credential, provider or production side effects.
- CI validates Ruby syntax, synthetic tests and JSON schema.
- Live activation remains a separate reviewed stage.

## Known project constraints

The existing CRM RLS mismatch, missing migration-source provenance, affiliate click/postback trust boundaries, Supabase development branch migration failure and separate Cloudflare Worker build issue remain independent release blockers. This stage does not resolve or bypass them.

## Engineering position

**Evolution is a verified result, not a claim.** ACAT can improve its orchestration logic, adapter contracts, evidence quality and recovery plans through isolated experiments. It cannot rewrite its own model, grant itself permissions, or deploy changes without the project's authorization gates.

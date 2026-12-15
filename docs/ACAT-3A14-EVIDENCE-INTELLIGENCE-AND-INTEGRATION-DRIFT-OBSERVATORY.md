# ACAT 3A.14 — Evidence Intelligence & Integration Drift Observatory

**Date:** 2026-12-14  
**Mode:** offline analysis, synthetic fixtures, documentation and CI.  
**Production mutations:** none.  
**Branch:** \`feature/acat-3a14-evidence-drift-observatory\`.

## Purpose

3A.14 adds a repeatable comparison layer to the existing Integration Registry and 3A.11 evidence normalizer. It detects changes between two already collected snapshots. It does not collect provider data, authenticate, call APIs, refresh credentials, or activate integrations.

The governing rule is: **a connection is trustworthy only to the extent that current, attributable evidence supports the claim.** A historic successful check is not proof of current health.

## Implemented artifacts

- \`scripts/acat-evidence-drift.rb\`: offline snapshot comparator.
- \`tests/acat-evidence-drift-test.rb\`: Minitest fixtures for contract drift, scopes, stale evidence, cost and read-only boundary changes, additions/removals, validation and deterministic digest.
- \`docs/schemas/acat-evidence-drift-report.schema.json\`: strict report envelope.
- CI validates schema syntax and runs the new tests.
- Registry and Evolution Core architecture record the capability and its limits.

## Snapshot contract

Each snapshot has a stable \`snapshot_id\`, \`observed_at\` and integration records. Each integration record is intentionally allowlisted:

- stable integration ID and provider;
- lifecycle status;
- contract version and opaque fingerprint;
- declared scopes and capabilities;
- read-only declaration and cost class;
- timestamp of the evidence supporting the observation.

Unknown fields are rejected. This deliberately prevents accidental ingestion of API keys, bearer tokens, connection strings, raw payloads or personal data. The fingerprint is an opaque digest, not source code.

## Drift analysis

The comparator identifies:

1. integration added or removed;
2. lifecycle status changes;
3. contract version or fingerprint changes;
4. added/removed authorization scopes;
5. a read-only boundary becoming writable;
6. cost class changes, including transition to paid;
7. evidence older than the configured freshness window.

A dependency graph calculates downstream blast radius. This is a configuration-level impact estimate, not proof of live traffic or runtime call paths. Cycles are harmless to the bounded traversal; unknown dependency IDs are rejected.

Severity is deterministic. A paid transition, loss of read-only declaration, removal, or degraded/retired state is critical. Contract/scope changes and stale evidence are warnings. New observations are informational. Severity is a review priority, not an automatic block or an authorization decision.

## Safe operating model

\`OBSERVE → NORMALIZE → COMPARE → CLASSIFY → MAP BLAST RADIUS → RECOMMEND → HUMAN REVIEW\`

- The comparator runs locally/offline in CI or an authorized analysis environment.
- Provider snapshots must be collected separately by an authorized read-only control plane.
- No secret values or raw customer data enter the snapshot.
- A finding never triggers automatic reconnection, scope expansion, paid fallback, failover, deployment or schema change.
- Recommendations are proposals for a human operator.
- Evidence status remains \`observed\`; the comparator cannot promote \`connected\`, \`tested\` or \`production_approved\`.

## Q-Branch evaluation

Lean, Resilient and Scale variants may consume the same sanitized snapshot pair and fixtures. Compare precision (false positives), coverage, runtime and deterministic output. A candidate is promoted only after identical fixtures pass, review confirms the policy boundaries, and exact-commit CI succeeds. No credentials, customer data or production authority are replicated.

## Assistant collaboration layer — engineering position

The assistant is a reasoning and coordination layer, not an owner of external accounts or a self-modifying model. Its useful role is to:

- translate goals into provider-neutral capabilities;
- select among already authorized tools by capability, scope, evidence freshness and cost;
- normalize outputs into a common evidence envelope;
- compare alternatives and explain trade-offs;
- generate isolated candidate implementations and tests;
- document decisions, provenance, limitations and rollback plans.

External APIs are adapters, not alternate identities. The assistant must never claim that a provider is connected merely because a tool is available in the assistant environment. The assistant control plane, project runtime plane and governance plane remain separate.

“Self-improvement” means improving prompts, adapters, tests, routing policies and documentation through measured iterations. “Quantum replication” means parallel isolated Q-branches with shared fixtures and deterministic evaluation. It does not mean copying the model, changing its base weights, autonomous self-replication or transferring secrets.

## Existing blockers remain release gates

This stage does not repair or waive previously documented issues: CRM \`accounts/contacts\` RLS ownership mismatch; eight unrecovered historical migration source files; Supabase development branch \`main\` migration failure; click-ingress contract mismatch; public affiliate function authentication/replay concerns; and unverified live OAuth/webhook credentials. Do not run production writes as a smoke test.

## Acceptance criteria

- [ ] Both snapshots pass strict field/type/time validation.
- [ ] Unknown fields and duplicate integration IDs are rejected.
- [ ] Drift classes and severities are deterministic.
- [ ] Dependency impact is included for every finding.
- [ ] Stale/future evidence is handled safely.
- [ ] Input digest is stable for identical input.
- [ ] CI validates schema syntax and runs offline tests.
- [ ] No network, credential, provider action or production mutation path exists.

## Next stage

3A.15 should add an authorized evidence collection adapter contract and scheduled snapshot retention design, beginning with GitHub workflow metadata, Cloudflare deployment metadata and Supabase project/schema/function/migration metadata. Collection must be read-only, bounded, rate-aware, sanitized and disabled until each source's scopes and owner are confirmed. Persistent storage should reuse an existing approved store; do not create a new database solely for observability.

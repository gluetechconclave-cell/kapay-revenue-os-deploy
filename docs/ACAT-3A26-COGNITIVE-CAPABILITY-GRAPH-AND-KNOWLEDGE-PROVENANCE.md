# ACAT 3A.26 — Cognitive Capability Graph & Knowledge Provenance

**Status:** Draft, offline graph validator  
**Base:** 3A.25 Federation Evidence Reconciliation Gate  
**Purpose:** represent which cognitive capabilities exist, which evidence supports them, how capabilities depend on one another, and whether a capability is eligible for consideration in a proposed task plan.

## Architectural intent

ACAT is a federation, not a monolithic agent. Each satellite may provide a bounded capability: research, code hosting, deployment observation, structured state, documentation retrieval, browser execution, telemetry or domain-specific analysis. The capability graph makes those boundaries explicit and traceable.

The graph is a derived, versioned view. It is not a new memory database, task ledger, permission registry or runtime orchestrator. Existing domain systems remain authoritative for their own records.

## Graph model

- **Capability node:** stable ID, domain, owner satellite, version, lifecycle status, declared inputs and outputs.
- **Evidence node:** evidence ID, source contract, digest, observed time, verification status and optional expiry.
- **Dependency edge:** capability-to-capability prerequisite or evidence-to-capability support relation.
- **Provenance:** explicit origin, version and evidence references for every capability assertion.

Lifecycle states: `candidate`, `verified`, `stale`, `blocked`, `retired`. A capability without sufficient verified provenance cannot be considered verified.

## Eligibility rules

A capability is eligible for a proposed plan only when:
1. its lifecycle status is `verified`;
2. at least one supporting evidence record is present and verified;
3. the evidence digest is well formed and not expired;
4. all declared prerequisite capabilities are eligible;
5. no dependency cycle or duplicate identifier exists.

A stale, blocked, candidate or evidence-incomplete capability is visible but ineligible. Unknown evidence is never promoted to healthy by inference.

## Alternative routes

The graph may identify alternative capability paths for human consideration. It does not invoke satellites, dispatch tasks, select a privileged route, transfer credentials, or execute a fallback. A path is a proposal only; its cost and availability remain unknown unless supported by current evidence.

## Safety and governance

- Offline, deterministic, read-only graph analysis.
- No network, provider calls, credentials, customer data, database writes or production mutations.
- No authority, identity, permission, risk-budget or kill-switch transfer.
- No automatic skill copying, runtime registration, promotion or route execution.
- Capability quality and execution authority are separate dimensions.
- Evidence provenance is not equivalent to cryptographic provider attestation.
- Human review is required before any runtime integration.

## Acceptance

The validator rejects malformed identifiers, duplicate nodes, dangling edges, unsupported evidence sources, invalid digests and dependency cycles. Tests cover verified eligibility, stale and unverified evidence, missing provenance, blocked prerequisites, alternate paths and deterministic output.

CI success demonstrates only the offline graph contract. It does not establish that a third-party service is connected to deployed ACAT or that its evidence is authentic.

**Design principle:** capability without provenance is a claim; provenance without independent verification is not proof; verified capability does not confer authority.

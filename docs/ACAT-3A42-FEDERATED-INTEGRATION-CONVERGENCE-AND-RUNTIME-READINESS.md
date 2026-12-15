# ACAT 3A.42 — Federated Integration Convergence & Runtime Readiness

**Status:** Draft candidate; governance and evidence reconciliation only.
**Base:** PR #69 / 3A.41 trust continuity.
**Production impact:** None.

## Executive intent

ACAT has accumulated useful but parallel capability, governance, evidence and trust candidates. The next maturity step is not another adapter. It is convergence: make every candidate declare its lineage, contracts, overlapping paths, evidence state, CI head and runtime authority, then prevent ambiguous candidates from being promoted.

This stage establishes a machine-readable convergence manifest and a deterministic offline audit. It does not merge PRs, alter branch history, deploy services, or infer live connectivity from code.

## Current observed PR topology (2026-12-15)

| PR | Workstream | Base | Relationship / disposition |
|---|---|---|---|
| #55 | 3A.34 authorization provenance / RLS auditor | 3A.33 transaction coordinator | Parallel governance line; reconcile contracts before promotion |
| #65 | 3A.34 external capability ecosystem | 3A.33 drift reconciliation | Parallel capability line; overlapping stage number, not interchangeable |
| #56 | 3A.35 capability governance mesh | #55 line | Depends on authorization provenance line |
| #66 | 3A.35 live federation evidence reconciliation | #65 line | Depends on capability ecosystem line |
| #68 | 3A.41 semantic evidence graph | 3A.40 issuer trust | Parallel evidence interpretation candidate |
| #69 | 3A.41 trust continuity / revocation verification | 3A.40 issuer trust | Cryptographic trust continuity candidate |

This inventory is a point-in-time snapshot. Refresh PR metadata, exact head SHAs, changed paths and exact-head CI before every promotion decision.

## Convergence invariants

1. **One canonical contract per semantic concept.** Competing schema versions require an explicit compatibility map; stage labels do not establish compatibility.
2. **Lineage is explicit.** Every candidate records base branch, base SHA, head SHA, PR, parent candidates and supersession status.
3. **Path overlap is reviewed.** Overlapping changed files or schema identifiers require a conflict-resolution record.
4. **Evidence is exact-head bound.** CI, artifacts and provider observations must refer to the candidate's exact head SHA and remain within freshness policy.
5. **Unknown is not healthy.** Missing, stale, contradictory or unauthenticated evidence blocks promotion.
6. **Capabilities are not credentials.** Adapter manifests declare scopes, side effects, quota/cost class and approval requirements; secrets remain outside source control.
7. **Read-only before write.** Provider adapters start in read-only mode; write capability requires a separately reviewed effect contract and explicit authorization.
8. **No inferred production readiness.** A successful offline test or Pages preview does not establish production deployment, provider OAuth, webhook activation, data correctness or RLS safety.
9. **No automatic merge.** The convergence auditor emits findings only. It cannot merge, rebase, close, deploy or change provider permissions.

## Planes and control boundaries

- **Assistant Connector Plane:** discovers available tools and obtains only explicitly authorized observations.
- **Project Runtime Plane:** executes versioned adapters under narrow scopes and isolated environments.
- **Governance Plane:** owns approval, provenance, policy, revocation and audit decisions.

No plane may silently assume another plane's authority.

## Required convergence workflow

1. Snapshot open PR metadata and exact head/base SHAs.
2. Enumerate changed paths and schema/contract identifiers.
3. Build a dependency DAG; detect duplicate stage claims, divergent bases and cycles.
4. Bind exact-head CI and signed evidence; classify each signal as observed, stale, unavailable, contradictory or verified.
5. Compare contract compatibility and side-effect declarations.
6. Produce a deterministic report with blockers and explicit human review items.
7. Only after review, choose one canonical line and document superseded candidates. Never silently discard parallel work.

## Promotion gates

A candidate is eligible for human review only when:
- base and head are stable and recorded;
- exact-head required CI is green;
- no unresolved path/schema collision exists;
- evidence is fresh and cryptographically verified where required;
- authorization, revocation and side-effect boundaries are explicit;
- data privacy and tenant isolation tests pass;
- release owner approves the specific promotion.

Eligibility is not approval.

## 3A.42 implementation scope

This PR adds the convergence contract, inventory snapshot and offline manifest validator. It deliberately does not call GitHub or other provider APIs from the repository code. Provider observations must be gathered by an authorized control plane and supplied as sanitized evidence.

## ACAT engineering position

The system should improve through controlled collaboration with external services, not by granting them ambient authority. Exa can contribute research; TinyFish browser workflows; PostHog product telemetry; GitHub source and CI provenance; Cloudflare and Vercel runtime/deployment evidence; Supabase data and schema evidence; n8n and Apps Script orchestration; Telegram human notification; affiliate networks monetization events. Each is an interchangeable capability provider behind a contract, never a privileged system-of-record by default.

"Quantum replication" means parallel isolated Q-Branches with identical fixtures and comparative evaluation. Replicate verified contracts and tests, never credentials, personal data, model weights or production authority.

**Evolution is a verified result, not a claim.**

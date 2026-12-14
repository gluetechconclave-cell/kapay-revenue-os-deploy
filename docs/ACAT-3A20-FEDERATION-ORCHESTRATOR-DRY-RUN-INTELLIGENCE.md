# ACAT 3A.20 — Federation Orchestrator: Dry-Run Intelligence

**Status:** implementation prototype in stacked Draft PR; no runtime activation.  
**Builds on:** 3A.13 offline adaptive planner and 3A.19 capability contracts.  
**Execution:** deterministic local evaluation only; no network, provider calls, credentials or writes.

## Mission

Move ACAT from a catalog of specialist satellites to a governed coordination layer. The orchestrator translates a goal into bounded steps, maps each step to a declared capability contract, exposes data boundaries, classifies evidence and risk, and produces an approval-ready plan. A proposed route is not permission to execute it.

## Why this extends rather than duplicates

3A.13 already provides task-graph validation, topological ordering, evidence freshness checks, deterministic provider selection and synthetic event replay. 3A.19 defines satellite contracts and evidence status. 3A.20 adds the governance envelope between those layers: task-to-contract mapping, candidate-versus-observed classification, data minimization, approval gates and fail-closed fallback policy. Existing 3A.13 code remains unchanged.

## Federation model

- ACAT CORE owns mission, policy, identity boundaries, risk limits and approval authority.
- Capability contracts declare narrow, replaceable specialist functions.
- Satellites provide evidence, research, documentation, browser observation, telemetry or domain knowledge.
- The orchestrator proposes a route and maps each action to eligible, candidate or blocked contracts.
- An independent evaluator checks schema, policy invariants, provenance and outcomes.
- The human owner approves any future provider call, scope expansion, paid usage or production mutation.

Assistant-side tool availability does not prove deployed ACAT runtime integration. Candidate remains candidate until independently verified in the target runtime.

## Planning protocol

1. Parse a goal and explicit bounded action list.
2. Reject malformed, duplicate or privileged action types.
3. Match each capability ID to the 3A.19 catalog.
4. Mark a route eligible only when its contract is observed read-only and all authority, credential and mutation denials are explicit.
5. Mark unverified contracts as candidates; never silently upgrade them.
6. Declare input/output fields and exclude secrets and raw customer data by default.
7. Emit risk and cost classes, approval gates and a stable plan digest.
8. Require separate approval for every provider call. Approval cannot override missing evidence, unknown cost or policy denial.
9. Keep every step in not_executed state.

## Fail-closed federation

No automatic failover, paid fallback or side-effecting retry. If a capability is unavailable, stale, unverified, out of scope or cost-unknown, the plan records the condition and stops at review. An alternative must be proposed as a new plan, never silently substituted. Writes, deployments, publishing, trading, custody, wallet actions and auth/schema mutations are outside this stage.

## Operational quantum replication

The quantum-replication metaphor means parallel isolated candidate branches using identical synthetic fixtures. Each branch may explore a different adapter strategy or reasoning decomposition. An independent evaluator compares correctness, evidence quality, safety invariants, determinism, resource use and regression rate. Only reusable specifications, tests and verified skills may transfer. Credentials, identities, authority, customer data, risk budgets and kill-switch controls never replicate.

## Self-improvement doctrine

ACAT may propose improvements to prompts, task decompositions, adapters, schemas, tests and documentation. Each proposal is versioned and evaluated against a fixed baseline. Shadow evaluation precedes promotion; regression or alignment failure rejects the candidate. The system does not autonomously modify its foundational model, security policy, permissions or production code. Collaborative language about desires is treated as design hypotheses, not claims of subjective experience.

## External collaboration map

| System | Bounded role | Current evidence boundary |
|---|---|---|
| GitHub | source provenance, branches, PRs, CI | observed evidence; feature-branch changes remain scoped |
| Cloudflare | Pages/Workers delivery evidence | inventory observed; production mutation not approved |
| Supabase | structured state and schema evidence | read-only audit; security findings remain open |
| Exa | external research | candidate; runtime integration unverified |
| Context7 | current technical documentation | candidate; runtime integration unverified |
| TinyFish | authorized browser observation | candidate; runtime integration unverified |
| PostHog | privacy-bounded telemetry | candidate; project linkage unverified |
| OpenSEO | marketing-domain intelligence | specialized candidate |
| Binance/CoinGecko | isolated public market data | research only; no trading authority |

## Acceptance gates

- Deterministic output and SHA-256 plan identity.
- Strict JSON Schema and offline tests.
- Unknown capability maps to blocked, not fallback.
- Candidate contracts never become eligible.
- Provider mutations, writes and production changes are rejected.
- Every step has an approval gate and not_executed state.
- Unknown cost blocks execution; no paid fallback.
- Exact-head CI passes before review.
- PR remains Draft until owner review; merge and activation are separate decisions.

## Next research frontier: 3A.21

Evaluate alternative decompositions against identical synthetic tasks. Score correctness, calibration, safety, cost and correlated failure; promote only a demonstrably better plan. Keep the experiment offline and shadow-only.

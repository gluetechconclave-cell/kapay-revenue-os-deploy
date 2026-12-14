# ACAT 3A.19 — Cognitive Satellite Contracts & Federation

**Status:** implementation prototype in a stacked Draft PR; exact-head CI pending.  
**Mode:** contract registry and offline policy validation. No provider activation.

## Mission statement

ACAT should not become a pile of integrations. It should become a federation of bounded, replaceable specialist capabilities coordinated by a stable core. The core owns mission, policy, identity boundaries, risk limits, orchestration and promotion decisions. Satellites provide narrow services: evidence, research, documentation, browser observation, telemetry or domain knowledge.

The design principle is **many capabilities, one governance plane**. A satellite may improve the core's knowledge or execution quality, but it does not inherit the core's authority. No provider receives credentials, customer data, write permissions or production privileges merely because its capability is useful.

## Capability contract

Each satellite contract declares stable capability ID and provider; bounded role and explicit inputs/outputs; observed or candidate status; execution boundary; permission intent and network boundary; write prohibition and human-review requirement; cost status and owner; explicit denials for high-risk domains.

The catalog distinguishes **observed read-only** from **candidate unverified in runtime**. A connector available during an assistant session does not establish that the deployed ACAT application can call it. Provider access is not activated by this catalog.

## Initial federation map

| Satellite | Bounded responsibility | Contract status |
|---|---|---|
| GitHub | Source provenance, PR and CI evidence | Observed read-only |
| Cloudflare | Pages, Workers and deployment evidence | Observed read-only |
| Supabase | Project, schema, migration and function evidence | Observed read-only |
| Exa | Public research and source discovery | Candidate, runtime unverified |
| Context7 | Version-specific documentation | Candidate, runtime unverified |
| TinyFish | User-authorized browser observation | Candidate, runtime unverified |
| PostHog | Aggregated privacy-bounded telemetry | Candidate, runtime unverified |
| OpenSEO | Marketing research and search visibility | Candidate, runtime unverified |
| Binance / CoinGecko | Isolated public market data | Candidate, domain isolated |

## Safety invariants

1. Default authority is none.
2. Credentials and authority are never replicated.
3. Writes, provider mutations and production mutations are denied in this phase.
4. Human review is mandatory for scope expansion.
5. Unknown cost is not approval to execute.
6. Market-data access does not imply trading, wallet, custody or transfer capabilities.
7. Data inputs and outputs are declared before integration.
8. Each capability must be independently testable and replaceable.
9. Candidate status must not be represented as a live runtime integration.
10. Contract changes are versioned and tested before activation.

## Operational model

Discover → Contract → Scope → Test → Shadow → Review → Approve → Activate

The current implementation stops at Contract → Test. No activation or live connector calls occur. Future activation requires separate adapter implementation, provider-side authorization, least-privilege review, data-retention assessment, cost approval, sandbox tests and explicit owner approval.

## Replication doctrine

"Quantum replication" is an engineering metaphor for parallel isolated capability experiments. Candidate adapters may be prototyped independently against the same contract fixtures. An independent evaluator checks schema compatibility, safety invariants and task outcomes. Only the verified adapter specification, tests and reusable skill may be promoted. Never copy identity, credentials, risk budget, user data or permission grants.

## Next stage

3A.20 should introduce a **Federation Orchestrator in dry-run mode**: take a task specification, identify eligible capability contracts, produce a proposed execution plan with data-flow boundaries, risk and cost unknowns, and require review. It must not invoke providers or execute plans until separately approved.

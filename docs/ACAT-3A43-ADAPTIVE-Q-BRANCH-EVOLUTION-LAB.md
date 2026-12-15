# ACAT 3A.43 — Adaptive Q-Branch Evolution Lab

**Status:** Draft offline evaluator; synthetic candidate evidence only.  
**Base:** 3A.42 Cross-Satellite Benchmarking & Calibration.

## Purpose

A disciplined laboratory for exploring alternative cognitive strategies without uncontrolled self-modification. Q-Branches are isolated experiment records, not copies of the underlying model. Every candidate uses the same immutable benchmark digest, policy version and metric-suite digest.

## Candidate contract

Each candidate records unique branch and experiment IDs, artifact and environment digests, rollback reference, pinned benchmark and policy, measured budget, regression count and named metrics. Metric directions are explicit (maximize/minimize). Missing measurements produce `hold`; malformed identities, digest or policy mismatches, duplicate artifacts and budget overruns produce `quarantine`.

## Comparison

The evaluator computes a Pareto frontier across declared metrics, with regression count and measured budget as constraints. It reports all non-dominated candidates and never chooses a winner. Cost and latency are included only as measured metrics. Candidates must not be tuned on the held-out benchmark.

## Federated service roles

- **GitHub:** versioned experiment contracts, candidate artifacts, review and CI evidence.
- **Cloudflare Pages:** preview artifacts; Workers remain a separately scoped runtime until topology is resolved.
- **Supabase/PostgreSQL:** existing governed state and provenance; no new experiment database or migration.
- **Exa / Context7 / TinyFish:** source-attributed research with freshness and licensing checks.
- **PostHog:** minimized aggregate telemetry; exclude raw sensitive payloads.
- **OpenSEO:** attributed market signals, not ground truth.
- **CoinGecko / Binance:** read-only public market observations; no trading or wallet authority.
- **MCP adapters:** capability-scoped tools with explicit contracts, provenance, expiry, revocation and side-effect declarations.

These are target integration roles, not claims that every adapter is connected or executing in production.

## Safety and authority

No model-weight transfer, self-copying, credentials, identity, trust, permissions, budget allocation or execution authority transfer. No automatic winner selection, model update, skill promotion, route selection, provider dispatch, network access, database writes, production mutation, paid action or deployment. A valid report is eligible for comparative human review only. Artifact transfer requires a separate approval, provenance, compatibility tests and rollback.

## Evolution loop

Observe → Hypothesize → Specify → Prototype → Test → Shadow → Review → Promote → Observe.

Promotion is outside this evaluator and remains separately approved. Completion requires baseline, changed artifact, repeated measurements, safety checks, decision, changelog and next hypothesis.

## Limitations

Pareto dominance depends on declared metrics and measurement quality; it is not a ranking or proof of general intelligence. Shared benchmark lineage can create correlated errors. Synthetic tests validate evaluator behavior, not real-world model quality. “Quantum replication” is a metaphor for parallel hypothesis exploration and verified artifact transfer, not quantum computing or literal replication.

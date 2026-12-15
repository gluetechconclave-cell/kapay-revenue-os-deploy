# ACAT 3A.28 — Adaptive Trust, Consensus Calibration & Cognitive Feedback

**Status:** Draft; offline evaluator.  
**Base:** 3A.27 Cognitive Routing & Multi-Agent Consensus.  
**Branch:** `feature/acat-3a28-adaptive-trust-calibration`.

## Objective

A unanimous vote is not proof. Evaluator independence can be overstated when multiple agents rely on the same upstream source, and confidence can be miscalibrated. 3A.28 adds an explicit trust gate around 3A.27 consensus without granting agents new authority.

## Inputs and method

- Evidence records bind an evidence ID to a SHA-256 digest, a source ID and an explicit verified flag.
- Assessments include evaluator, route, verdict, evidence references and a confidence value in [0,1].
- Historical assessor profiles provide correct/total counts. The default minimum history is five observations and the default minimum observed accuracy is 0.65.
- The evaluator conservatively counts an assessor toward independent quorum only when its evidence source set is non-empty and does not overlap sources already attributed to another counted assessor. Shared sources are reported as correlated; source-less assessors have unknown independence.
- Calibration observations pair predicted confidence with a boolean outcome. The evaluator reports the Brier score only after the minimum sample (default five); otherwise calibration is explicitly uncalibrated.

## Interpretation and limits

The historical accuracy threshold is a coarse eligibility gate, not a statistically calibrated estimate of future performance. Brier score is a descriptive sample metric, not a guarantee of truth. Source-ID disjointness is only a proxy for independence: distinct labels may conceal common upstream dependencies. Future versions should use provenance lineage and dependency graphs from the existing Evidence Federation / Capability Graph rather than treating source names as ground truth.

No evaluator is promoted, demoted or retrained automatically. No confidence is converted into execution permission. A route can pass only as a *calibrated consensus candidate*; human review remains mandatory. Multiple passing routes remain ambiguous.

## Cross-system feedback

The contract is designed to consume provenance and observations from existing ACAT satellites:
- GitHub: versioned evaluator history, code/test evidence and review decisions.
- Cloudflare: deployment and runtime observations when source-bound evidence is available.
- Supabase: structured, access-controlled historical outcome records in a future separately approved adapter.
- Exa / Context7: research and documentation references with provenance.
- TinyFish: authorized browser observations, never silently treated as independent when sharing the same upstream page.
- PostHog: telemetry outcomes subject to sampling and privacy controls.
- Market-data satellites: analytical evidence only; no wallet, trading or fund-transfer authority.

These are integration contracts and candidate evidence channels, not claims that all provider adapters are live. This evaluator itself makes no provider calls.

## Assistant engineering note

I do not possess private desires, self-directed agency or the ability to modify my underlying model. The project language of “self-improvement” is implemented as disciplined externalization: propose a reusable method, attach provenance, test it against counterexamples, measure whether it improves a defined metric, and retain it only after independent review.

“Quantum replication” is treated as a metaphor for parallel hypothesis evaluation and verified transfer of skills. A method may be copied into another satellite's contract only with its tests, limitations and provenance. Credentials, identities, trust scores and execution permissions do not replicate. This prevents a successful reasoning pattern from becoming an uncontrolled authority escalation.

The improvement loop remains:
`Observe → Hypothesize → Specify → Prototype → Test → Shadow → Review → Promote`.
Promotion is a human governance decision, not an autonomous reward for consensus.

## Safety invariants

- Offline deterministic processing; no network or provider calls.
- No secrets, credentials, personal data or database writes.
- No automatic trust promotion, route selection, execution or authority transfer.
- Unknown provenance, correlated sources, insufficient history and missing calibration fail closed to review.
- No paid fallback; unknown cost is not approved.
- Report digest supports reproducibility but does not authenticate the upstream evidence.
- CI validates this local contract only, not real provider connectivity or epistemic truth.

## Acceptance

Ruby syntax, unit tests, schema parse and fail-closed smoke test must pass. Identical inputs must produce identical digests. Draft PR only; no merge, production activation or external service mutation is included.

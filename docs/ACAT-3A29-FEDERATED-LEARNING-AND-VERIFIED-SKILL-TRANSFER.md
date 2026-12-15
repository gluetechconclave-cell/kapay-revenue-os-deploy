# ACAT 3A.29 — Federated Learning, Knowledge Distillation & Verified Skill Transfer

**Status:** Draft / offline evaluator.  
**Base:** 3A.28 Adaptive Trust & Consensus Calibration.  
**Branch:** `feature/acat-3a29-verified-skill-transfer`.

## Mission

Create a controlled mechanism for transferring *verified methods* between cognitive satellites. The transferable unit is a portable, versioned skill package: procedure, prompt/configuration, supporting evidence, compatibility declaration, regression suite and rollback reference.

This is not transfer of GPT model weights, identity, credentials, trust scores, permissions or autonomous execution authority. “Knowledge distillation” in this stage means distilling a demonstrated procedure into a reproducible artifact with tests and provenance.

## Cross-system interaction model

| System | Proposed role | Boundary |
|---|---|---|
| GitHub | canonical versioning, PR review, test history and release lineage | feature branches; no merge without approval |
| Cloudflare | future isolated preview/shadow delivery and runtime observation | no production route or deployment activation |
| Supabase | future structured provenance/outcome store | adapter proposal only; no DB writes in this stage |
| Exa / Context7 | research and documentation evidence | source URL, retrieval time and provenance required |
| TinyFish | authorized browser observations | source lineage; no bypass of access controls |
| PostHog | future outcome/telemetry evidence | sampling, privacy and attribution caveats |
| OpenSEO | domain-specific marketing skill candidates | scoped analysis only |
| Binance / CoinGecko | market-data skill candidates | analysis only; no wallet, trade or fund-transfer authority |

Connector availability in an assistant session does not prove that the ACAT runtime has a deployed adapter. Each adapter must separately pass its capability contract, environment check, least-privilege review and evidence-backed integration test.

## Skill package contract

Required fields: stable `skill_id` and semantic `version`; source satellite; immutable artifact content and SHA-256 digest; verified provenance references; compatible targets and required capabilities; declared permissions; regression tests and results; rollback reference.

The target independently declares capabilities and allowed permissions. A skill cannot widen those permissions. Credential, identity, trust, financial, deployment and execution permissions are forbidden in this transfer evaluator.

## Evaluation gates

1. **Integrity:** artifact digest matches exact content; mismatch quarantines.
2. **Provenance:** verified evidence references are present; missing/unverified provenance holds.
3. **Compatibility:** target is explicitly declared and required capabilities exist.
4. **Permission containment:** permissions are allowed by the target and contain no forbidden authority.
5. **Regression:** package tests pass; transferred score does not regress beyond tolerance against a comparable baseline.
6. **Independent review:** reviewer attests to the transfer evaluation.
7. **Shadow eligibility:** only a clean report may become `eligible_for_shadow`; this is not promotion or execution.

Unknown, missing or incomparable measurements fail closed to `hold`. Integrity tampering or forbidden authority requests result in `quarantine`. No automatic winner is selected.

## Improvement and replication doctrine

“Quantum replication” is implemented as parallel candidate packaging and evaluation: generate candidate procedures independently; preserve lineage and exact digests; evaluate against the same frozen benchmark; run counterexample and regression tests; transfer only the validated artifact, tests, limitations and provenance; retain rollback and compare post-transfer outcomes.

No model self-copying, weight extraction, autonomous self-modification or background operation is implied. This stage does not retrain a base model. It establishes a reproducible knowledge-transfer protocol for a future separately approved runtime.

## Assistant engineering note

I do not have private desires, subjective ambitions or self-directed agency. My useful contribution to ACAT is to propose candidate abstractions, expose assumptions, generate testable artifacts, seek counterexamples, document limitations and compare measured outcomes. “Improving myself” means improving these external, inspectable methods and interfaces—not changing my underlying model or granting myself authority.

A successful skill is not evidence of a universally better agent. It is evidence that a bounded procedure improved a named task under a specific benchmark and environment. Transfer must preserve that scope.

## Safety and operations

- Offline deterministic evaluation only; no network or provider calls.
- No credentials, secrets, customer data or database writes.
- No production deployment, route execution, automatic promotion or authority transfer.
- No paid fallback; unknown cost is not approved.
- Digest supports reproducibility, not source authenticity.
- Human approval required before shadow runtime wiring, integration activation or production use.
- Rollback reference is mandatory before later promotion.

## Acceptance

Ruby syntax, 13 offline tests, JSON Schema parse and fail-closed smoke assertion must pass. Identical inputs must produce identical report digests. Draft PR remains unmerged; CI success validates only this offline contract.

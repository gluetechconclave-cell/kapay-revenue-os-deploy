# ACAT 3A.68 — Federated Learning & Adaptive Skill Transfer

**Status:** Draft implementation; deterministic offline evaluator; human review required.

## Mission

Turn verified experience across ACAT satellites into safer, measurable improvements to reusable skill artifacts. The objective is not to claim that the underlying model autonomously rewrites itself. The objective is a controlled learning pipeline in which strategies and tools improve only when reproducible holdout evidence supports the change.

## Transferable artifacts

Prompts, procedures, evaluation rubrics, adapters, code modules, workflow templates and documentation. Foundation-model weights, model identity, hidden state, credentials, secrets, trust roots and permissions are out of scope.

## Evaluation protocol

1. Bind candidate to a source proposal from the cognitive mesh and provenance-bearing evidence.
2. Pin artifact type, artifact digest, baseline ID/digest and benchmark digest.
3. Require nonempty, disjoint train and holdout cohorts with explicit sample counts and record IDs.
4. Require reproducibility, syntax/unit/adversarial test attestations and a test-suite digest.
5. Compare baseline and candidate on the same declared metric contract.
6. Require a predeclared minimum task-success-rate improvement on holdout.
7. Enforce non-regression guardrails for factual accuracy, calibration error, latency and cost per task.
8. Produce a deterministic report for human review; never auto-promote.

## Metric semantics

- task_success_rate and factual_accuracy: higher is better; valid range [0,1].
- calibration_error: lower is better; valid range [0,1].
- latency_ms and cost_per_task: lower is better; finite nonnegative values.
- Missing metric, denominator, cohort, provenance or reproducibility declaration is unknown and causes hold—not zero.
- Train/holdout overlap, malformed digest, duplicate IDs or unsupported artifact type causes quarantine.

## Decision states

- skill_candidate_eligible_for_human_review: all declared checks pass. This is not approval or promotion.
- hold: incomplete/unknown evidence, insufficient cohort, failed test attestation or unmet improvement threshold.
- quarantine: malformed or contradictory contract, data leakage or invalid provenance.

## Federated learning loop

Satellite outcome → privacy/provenance review → human-admitted labelled evidence → parallel strategy candidates → pinned benchmark → train/holdout evaluation → independent review → human approval → sandbox compatibility and rollback verification → separately authorized rollout → observability and regression monitoring.

Negative outcomes and overrides remain visible. Metrics must retain denominators and cohort identity. Shared source lineage is not independent evidence.

## Boundaries

Offline evaluator only. No network access, external provider invocation, dispatch, credential issuance, Memory/DB writes, automatic installation, model-weight changes, route/policy/trust/permission/budget mutation, remediation, merge or deployment. This PR does not prove live satellite connectivity or actual production learning.

## Next gates

- Validate labelled benchmark datasets and source independence.
- Add shadow replay with redaction, retention limits and cohort stratification.
- Require independent security/supply-chain review for executable artifacts.
- Establish rollback proofs and explicit approval before any rollout.

# ACAT 3A.53 — Federated Meta-Learning, Calibration & Cognitive Strategy Adaptation

**Status:** Draft; deterministic offline evaluator and review-only strategy proposal.
**Parent:** 3A.52 Federated Adaptive Intelligence Benchmark.
**Execution mode:** offline; no model/provider calls, live inference, network, credentials or persistent writes.

## Mission

Move from comparing reasoning strategies to evaluating whether a task-conditioned strategy policy is justified by historical evidence. ACAT may propose which already-registered strategy is worth testing for a task cohort; it must not silently route live work or adapt itself online.

## Federation composition

The stage composes the existing Cognitive, Research, Memory, Evolution, Alignment and Verification satellite contracts with 3A.50 exchange envelopes, 3A.51 cryptographic/privacy attestation and 3A.52 common benchmark/Pareto evaluation. GitHub remains the versioned source of truth; Cloudflare Pages/Workers remain distinct execution surfaces; Supabase remains the existing operational data plane. This stage creates no second registry, scheduler, model store, memory database, vector store or provider gateway.

## Meta-learning protocol

1. Pin benchmark ID, dataset digest, policy version, cohort registry, strategy registry, sample floors and explicit guardrails.
2. Partition task IDs into disjoint training and holdout sets. Every task must contain exactly one observation for every registered strategy.
3. Evaluate each strategy per cohort on accuracy, Brier score, mean latency and mean cost.
4. Derive the training Pareto frontier. A strategy is proposed only when exactly one strategy is non-dominated in that cohort. Multiple frontier strategies remain ambiguous; no weighted score or hidden tie-breaker is introduced.
5. Compare the proposed policy against the existing baseline policy on the untouched holdout set.
6. Evaluate explicit guardrails: minimum accuracy delta, maximum Brier-score delta, maximum latency ratio and maximum cost ratio.
7. Produce a deterministic report for independent review. A passing report is not a route-change authorization.

## Calibration and uncertainty

Brier score measures the quality of supplied confidence estimates against observed correctness. It does not establish truth, fairness, robustness or calibration under distribution shift. Missing or invalid observations must not be converted into zero performance. Confidence and cost/latency values are treated as supplied measurements and require independent instrumentation before operational use.

## Cross-satellite interaction contract

- Cognitive: supplies task class/cohort and candidate strategy identity.
- Research: supplies source references and provenance, never raw secrets.
- Memory: may provide reviewed historical evidence in a future read-only adapter; this stage writes nothing.
- Evolution: creates parallel Q-Branch hypotheses and compares them under identical manifests.
- Alignment: supplies pinned policy version and guardrails; this stage cannot modify them.
- Verification: checks provenance, disjoint splits, coverage, Pareto ambiguity, guardrails and deterministic report integrity.
- External providers: remain behind existing adapters and explicit capability scopes; no provider is invoked here.
- GitHub: stores versioned contracts, tests and Draft PR artifacts.
- Cloudflare: Pages and Workers are not conflated; the known Workers Builds failure is tracked as an infrastructure issue, not bypassed by widening deployment permissions.
- Supabase: remains the single operational data plane; no schema or data writes are performed.

## Decisions

- adaptive_strategy_policy_valid_for_human_review: complete disjoint evidence, unique per-cohort training frontier and holdout guardrails passed.
- hold: insufficient sample size, missing provenance, ambiguous frontier, unavailable holdout metrics or failed guardrail.
- quarantine: malformed identities, duplicate task/strategy pairs, split collision, incomplete strategy coverage, invalid confidence or invalid measurements.

## Bounded self-improvement doctrine

The cognitive co-architect may propose better decomposition, strategy taxonomies, evaluation contracts, prompts, adapters, tests, observability and documentation. Q-Branches are parallel hypotheses, not literal copies of a model. Verified artifacts may be proposed for transfer through the existing knowledge, trust, privacy and human-approval gates.

No autonomous model-weight updates, online learning, live route selection, memory writes, permission expansion, trust-root changes, budget increases, external execution, production deployment or merge is authorized. A unique Pareto strategy is a review candidate, not a winner for production.

## Promotion gates

Require independent source/label audit, reproducible train/holdout manifests, representative held-out data, sample-size review, calibration and subgroup analysis, latency/cost instrumentation, regression/security/privacy review, 3A.52 benchmark compatibility, existing knowledge integration gate and explicit owner approval.

## Non-actions and limitations

No inference, network, credentials, provider calls, task dispatch, event dispatch, database writes, memory writes, model/prompt/policy mutation, trust/permission/budget changes, merge, deployment, paid action or production mutation. The evaluator cannot authenticate supplied observations, prove source independence, infer causality or guarantee future performance.

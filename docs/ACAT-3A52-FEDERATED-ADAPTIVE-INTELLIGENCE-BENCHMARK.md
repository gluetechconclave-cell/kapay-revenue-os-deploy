# ACAT 3A.52 — Federated Adaptive Intelligence Benchmark & Verified Q-Branch Evolution

**Status:** Draft; deterministic offline evaluator.  
**Parent:** 3A.51 Cryptographic Exchange Attestation & Privacy Gate.

## Mission

Move from protocol compatibility to measurable federation-level intelligence quality. Compare alternative reasoning strategies and Q-Branches on the exact same pinned benchmark, with common labels, provenance, policy, sample floor and evaluation manifest. Surface quality/latency/cost trade-offs without selecting an autonomous winner.

## Compose existing infrastructure

3A.52 reuses 3A.42 cross-satellite benchmark concepts, 3A.43 Q-Branch evolution principles, 3A.44 knowledge integration gate, 3A.50 exchange envelope and 3A.51 cryptographic/privacy contract. It adds no model registry, dataset store, memory database, scheduler, inference endpoint or runtime.

## Evaluation contract

Each benchmark pins dataset digest, policy version, evaluation time, label provenance, independent-review assertion and minimum case count. Each candidate declares candidate ID, model version, method, independent-review assertion and exactly one result per benchmark case. Each result includes predicted label, confidence, measured latency, cost in integer micro-units and source IDs.

All candidates must cover the same case set exactly once. Duplicate/unknown cases, invalid labels, non-finite or out-of-range confidence, negative latency/cost and invalid dataset identity are quarantined. Missing labels, source provenance, candidate review or sample floor produce hold.

## Metrics

- Accuracy and conflict precision/recall/F1.
- Brier score over correctness confidence.
- Mean latency and total cost.
- Coverage and abstention rate.
- Mean pairwise source Jaccard overlap as a dependence warning, not proof of independence.

Missing denominators remain null. The evaluator does not fabricate zero scores or infer confidence where it was not supplied.

## Pareto comparison

The Pareto frontier uses five explicit objectives: maximize accuracy and coverage; minimize Brier score, mean latency and total cost. A candidate is dominated only when another candidate is no worse on every objective and strictly better on at least one. Multiple frontier candidates are expected. No single winner is selected, no weighted score is silently invented, and no model/prompt/route is automatically changed.

## Q-Branch protocol

A/B/C or additional branches are independent hypotheses, not literal copies of a model. Run them against identical pinned data, task contracts, resource budgets and policy. Preserve failed branches and negative results. Compare reproducibility, calibration, regressions, latency, cost and provenance. Transfer only artifacts that pass independent review and existing knowledge/trust gates.

## Bounded self-improvement

The cognitive co-architect may propose improvements to task decomposition, prompts, schemas, adapters, evaluation methods, observability and documentation. It may create experimental branches and evaluate supplied outputs. It cannot modify base model weights, grant itself permissions, change trust roots, raise budgets, select production routes, write durable memory or deploy. A benchmark pass is evidence for review, not authorization to promote.

Development loop:
Observe → Hypothesize → Branch → Evaluate → Adversarially Test → Review → Propose Transfer → Human Approval → Re-benchmark.

"Quantum replication" is a metaphor for parallel exploration and evidence-based transfer, never uncontrolled self-replication.

## Decisions

- q_branch_comparison_valid_for_human_review: common benchmark and candidate evidence structurally complete.
- hold: incomplete review, provenance, sample size or candidate coverage.
- quarantine: invalid identities, labels, values, duplicates or dataset contract.

## Explicit non-actions

No inference/provider calls, network, credentials, task dispatch, model updates, prompt/policy mutation, candidate promotion, route selection, trust/permission/budget changes, memory/database writes, deployment, merge, paid service or production mutation.

## Limitations and promotion gates

The evaluator trusts supplied gold labels, independent-review flags, latency/cost observations and source IDs; these are not independently authenticated by this stage. Pareto dominance is sample-dependent and not proof of causal improvement or generalization. Promotion requires reproducible reruns, independent label audit, held-out evaluation, calibration review, security/privacy checks, regression analysis, existing knowledge integration gate and explicit human approval.

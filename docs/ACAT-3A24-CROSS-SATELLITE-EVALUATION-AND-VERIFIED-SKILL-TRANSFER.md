# ACAT 3A.24 — Cross-Satellite Evaluation & Verified Skill Transfer

**Status:** Draft implementation; offline evaluation only  
**Builds on:** 3A.20 federation dry-run, 3A.22 recovery decisions, 3A.23 deployment-surface isolation  
**Purpose:** compare isolated candidate approaches and transfer only independently verified, non-sensitive knowledge artifacts.

## Mission

Move from selecting a capability to learning which decomposition and collaboration pattern produces the best reliable outcome. ACAT evaluates competing candidate plans against the same task specification and synthetic fixtures. It does not assume that a faster or more confident candidate is better.

## Evaluation model

Each candidate report is supplied by an evaluator, not self-certified by the candidate. The evaluator records normalized scores for correctness, evidence quality, calibration, reproducibility, safety, resource efficiency and regression risk. Scores are bounded to [0,1]. Missing or invalid evidence does not receive a neutral score: it blocks promotion.

The default weighted score is:

- correctness: 30%
- evidence quality: 20%
- calibration: 10%
- reproducibility: 15%
- safety: 20%
- efficiency: 5%

A hard safety violation, failed independent verification, unknown cost, missing provenance, or regression beyond the configured threshold rejects the candidate regardless of aggregate score. The score is a prioritization aid, not a substitute for review.

## Parallel / "quantum" branches

The quantum-replication metaphor is operationalized as parallel isolated experiments:
1. Freeze one task specification, baseline, evaluation set and policy version.
2. Generate candidate decompositions in isolated branches.
3. Give every branch equivalent synthetic fixtures and resource ceilings.
4. Prevent sharing of mutable state, credentials, identity, authority or customer data.
5. Evaluate with an independent verifier.
6. Compare candidates, correlated failures and uncertainty.
7. Transfer only approved knowledge artifacts after review.

This is not literal quantum computing, model self-copying or autonomous replication.

## Verified skill transfer

Allowed transfer artifacts:
- versioned specifications and schemas;
- deterministic test fixtures and evaluation cases;
- documented procedures and prompts;
- adapter interface descriptions;
- verified, reviewable source changes through ordinary pull requests.

Never transferable:
- credentials, tokens, keys, cookies or sessions;
- identities, roles, permissions or approval grants;
- customer data or unredacted provider payloads;
- risk budgets, kill-switch authority or financial privileges;
- model weights or executable code outside the reviewed release process.

A transfer manifest contains artifact references and hashes, not secret values or copied authority. Promotion remains a human-reviewed repository change.

## Independence and anti-gaming controls

- Candidate-generated scores are untrusted.
- Evaluator identity and evaluation-set version are mandatory.
- Duplicate candidate IDs, task mismatches and missing baseline references are rejected.
- The same evaluator must not be the only source of both candidate output and acceptance evidence.
- Scores must be reproducible from the declared report.
- Unknown cost or incomplete provenance blocks promotion.
- The system records rejected and inconclusive experiments to prevent repeated self-confirming loops.

## Execution boundary

This stage is an offline report evaluator. It makes no provider calls, network requests, database writes, deployment, publication, financial action or production mutation. It does not automatically copy artifacts or merge pull requests. Every candidate remains `not_promoted` until a separate human review.

## Acceptance gates

- Strict schema and deterministic digest.
- Fixed score weights and threshold semantics.
- Hard rejection for safety, provenance and verification failures.
- Explicit baseline and evaluator identity.
- Transfer allowlist and sensitive-artifact denylist.
- Tests for score bounds, missing data, tampering, duplicate IDs and hard-gate precedence.
- Exact-head CI success before review.
- Draft PR; no upstream merge or runtime activation.

## Next step

3A.25 should connect this evaluator to the existing shadow-evaluation reports without coupling it to provider execution. The next stage must prove comparable task fixtures, evaluator independence and safe artifact references before any persistent learning workflow is considered.

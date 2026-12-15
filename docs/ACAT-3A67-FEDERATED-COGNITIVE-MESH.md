# ACAT 3A.67 — Federated Cognitive Mesh & Distributed Decision Intelligence

**Status:** Draft implementation; offline evaluator only. Human review required.

## Executive intent

Move ACAT from federated adapters and orchestrators to a composable cognitive mesh. Multiple satellites independently explore a task through parallel Q-Branches, bind claims to provenance-bearing evidence, and submit proposals to independent reviewers. The output is a transparent decision proposal with alternatives, uncertainty, conflicts and limitations.

This is not autonomous AGI, a live service mesh, a majority-vote truth engine or a self-replicating model. It is a verifiable coordination contract.

## Architecture

1. Task frame: stable task ID, classification ceiling, policy digest and bounded resource envelope.
2. Q-Branches: two or more proposal branches owned by distinct satellite identities.
3. Evidence binding: claims reference evidence IDs; evidence has source, provenance digest, timestamp, classification and relation.
4. Independent review: reviewers differ from authors and carry explicit independence groups.
5. Conflict preservation: unresolved contradictions remain visible and force hold.
6. Decision proposal: deterministic report with rationale, branch coverage, review coverage, uncertainty and risk.

## Decision semantics

- decision_proposal_ready_for_human_review: structurally eligible for human decision only.
- hold: missing/stale evidence, insufficient independent review, unresolved conflict or unknown metadata.
- quarantine: malformed schema, duplicate identities, invalid digest/confidence/relation or classification escalation.

No score or majority can override quarantine. Confidence is not evidence. Missing values remain unknown.

## Safe Q-Branch / quantum replication interpretation

Q-Branches are parallel hypothesis and method branches, not quantum computing or literal model cloning. Replication means transferring reviewed skill artifacts (prompts, procedures, rubrics, adapters, code and workflow templates) with provenance and tests. Never copy model identity, hidden state, credentials, secrets, trust roots or permissions.

## External systems

GitHub remains source of truth for code, PR lineage and CI. Cloudflare Pages and Workers remain distinct deployment surfaces. Supabase remains the existing operational datastore. External AI, research and browser providers are replaceable satellites behind capability, classification, cost and provenance contracts. Registry presence is not proof of live connectivity. This stage creates no duplicate infrastructure.

## Verification

Run Ruby syntax validation and the dedicated adversarial test suite. Tests cover duplicate IDs, malformed digest, missing/stale evidence, reviewer dependence, author self-review, unresolved conflict, invalid confidence and classification escalation.

## Explicit non-goals

No network calls, provider dispatch, credentials, Memory/DB writes, route/policy/trust/permission/budget mutation, remediation, merge or deployment. All decision proposals require human review.

## Next evolution gates

1. Validate real adapter evidence without converting declarations into live-health claims.
2. Add benchmarked calibration and source-dependence analysis using labelled datasets.
3. Add shadow-only replay with redacted traces and bounded retention.
4. Independently review policy, security and execution contracts.
5. Promote only after acceptance thresholds, rollback proof and explicit human approval.

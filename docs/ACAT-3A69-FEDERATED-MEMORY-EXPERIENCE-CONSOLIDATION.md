# ACAT 3A.69 — Federated Cognitive Memory & Verified Experience Consolidation

**Status:** Draft; deterministic offline graph evaluator; human review required.

## Purpose

Create a governed experience layer across ACAT satellites. Memory is an inspectable evidence graph, not a mutable pile of summaries or a vote-based truth engine. This stage prepares consolidation proposals and does not write to persistent Memory.

## Record model

Supported types: observation, claim, hypothesis, decision, strategy, outcome and correction. Each record declares a unique ID, source satellite, event/capture timestamps, provenance digest, evidence references, classification, confidence, validity interval, and optional supersession/conflict links.

## Graph checks

- Unique record IDs and valid record types/classification.
- Valid timestamps and non-inverted validity intervals.
- Provenance digest and nonempty evidence references.
- Confidence in [0,1]; unknown confidence is held, not assumed.
- Supersession and contradiction references must resolve to existing records.
- Contradictions are retained and reported; no majority vote or recency-only truth promotion.
- Expired records are stale, not deleted; superseded records remain addressable.
- Source lineage overlap is not independent corroboration.

## Decisions

- `memory_consolidation_proposal_ready_for_human_review`: structural/provenance checks pass and no unresolved conflict remains.
- `hold`: incomplete evidence, unknown freshness/retention, unresolved contradictions or missing privacy review.
- `quarantine`: malformed IDs/digests, duplicate IDs, unsupported classification/type, invalid timestamps or broken references.

## Lifecycle

Capture → classify → provenance-check → deduplicate → link evidence → detect contradiction/supersession → evaluate freshness/retention → human review → versioned admission → monitor → correct/expire.

Corrections append a new version; source records are not silently overwritten. Any persistent admission requires separate privacy/retention review, explicit human approval, versioned snapshot and rollback proof.

## Boundaries

Offline evaluator only. No network access, provider invocation, dispatch, Memory/DB/vector-store writes, automatic deletion, fact promotion, route/policy/trust/permission/budget mutation, remediation, merge or deployment. The synthetic fixture demonstrates evaluator behavior, not live memory integration.

## Next gates

- Define privacy classes, retention periods and access policy with project owner.
- Add source-independence scoring and provenance lineage graph.
- Integrate read-only Memory snapshots in a separately reviewed adapter.
- Add human-admission workflow, immutable event journal and rollback verification before any write path.

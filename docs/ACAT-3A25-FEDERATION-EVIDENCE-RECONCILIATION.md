# ACAT 3A.25 — Federation Evidence Reconciliation Gate

**Status:** Draft; deterministic offline reconciler  
**Base:** 3A.24 Cross-Satellite Evaluation & Verified Skill Transfer  
**Purpose:** reconcile evidence envelopes from existing task ledger, transactional outbox, runtime recovery and cross-satellite evaluation without introducing a second ledger or persistent store.

## Why this stage exists

ACAT already has separate candidate contracts for task lifecycle, transactional outbox, runtime recovery and candidate evaluation. Their separation is intentional. The missing capability is a common, read-only decision gate that determines whether their evidence describes the same task, revision and outcome.

3A.25 does not replace or duplicate the task ledger, outbox, runtime recovery engine, or evaluation reports. It consumes compact evidence summaries from those components and produces a reconciliation decision.

## Inputs

Each observation declares:
- source: `task_ledger`, `transactional_outbox`, `runtime_recovery`, or `cross_satellite_evaluation`;
- task ID and correlation ID;
- task revision;
- normalized state;
- evidence digest;
- evidence verification status.

The envelope declares a reconciliation ID and a minimum required source set. Raw provider payloads, credentials, personal data and executable instructions are not accepted as inputs.

## Decisions

- `coherent`: all required source types are present exactly once, task identity and revision agree, evidence digests are well-formed, and each observation is marked verified.
- `hold`: evidence is incomplete, stale, unverified or insufficient to establish a coherent state. This is not a healthy result.
- `quarantine`: contradictory task identity, correlation, revision or state; duplicate source claims; invalid evidence digest; or unsupported source is detected.

The reconciler never repairs upstream evidence, retries tasks, dispatches events, updates the ledger or changes a provider state.

## Boundaries and invariants

- Read-only, offline, deterministic.
- No network, provider calls, credentials, database writes or production mutations.
- Existing task ledger remains the lifecycle source of truth.
- Existing transactional outbox remains the event-delivery intent source.
- Runtime recovery remains the source of recovery decisions.
- Cross-satellite evaluator remains the source of candidate comparison.
- A reconciliation report is a derived view, not a new authoritative ledger.
- Unknown or missing evidence is never silently interpreted as success.
- Contradictions quarantine the derived report and require investigation at the owning source.
- No automatic promotion, remediation, replay or merge.

## Integration model

`Task Ledger ─┐`
`Outbox ──────┼─> Evidence envelopes ─> Reconciliation Gate ─> coherent / hold / quarantine`
`Recovery ────┤`
`Evaluation ──┘`

The integration boundary is contract-level only. Runtime wiring and persistent storage require separate review, ownership mapping, security assessment and approval.

## Tests and acceptance

Synthetic tests cover coherent evidence, missing source, unverified evidence, duplicate source, task mismatch, revision conflict, invalid digest and deterministic output. CI validates Ruby syntax, tests and schema parsing. A successful CI run proves the offline reconciler only; it does not prove live provider integration or database durability.

## Engineering rationale

A federation should not trust the loudest or newest component. It should reconcile independent, attributable observations and preserve disagreement as evidence. The correct response to uncertainty is a visible hold; the correct response to contradiction is quarantine—not an automatic guess.

**Design principle:** one source of truth per domain, one derived reconciliation view across domains, and no hidden authority in the integration layer.

# ACAT 3A.65 — Federated Intelligence Observatory

## Purpose

Provide a shared, evidence-bound operational picture across ACAT satellites and existing service surfaces. The observatory correlates health, task outcomes, calibration, regressions, latency, cost, evidence freshness and mission-alignment signals without becoming an execution authority.

## Federation scope

- Cognitive: task decomposition and reasoning outcome quality.
- Research: source provenance, evidence coverage and unresolved conflicts.
- Memory: admission/retrieval integrity, provenance and conflict status.
- Evolution: experiment reproducibility, holdout performance and regressions.
- Alignment: mission-policy version/digest consistency and review findings.
- Verification: test, attestation and evidence-gate outcomes.
- Orchestration: route-proposal quality, ambiguity and budget compliance.
- Infrastructure: GitHub CI/PR, Cloudflare Pages/Workers and existing Supabase surfaces.

## Contract and evaluation

Each snapshot has a unique snapshot ID, observation time, policy version/digest, declared reporting window and satellite records. Each satellite record carries a stable identity, status, capability reference, evidence digest references, freshness and bounded operational metrics. Duplicate identities, malformed digests, impossible metric ranges, unknown required fields and classification escalation are quarantined. Missing or stale observations, degraded/unavailable satellites, policy drift, unresolved incidents and breached guardrails produce hold.

The evaluator computes deterministic health summaries and a SHA-256 report digest over canonical JSON. It preserves source-level evidence and never converts a metric aggregate into a truth verdict. Missing measurements remain null/unknown, never silently zero. No majority vote resolves contradictory evidence.

## Operational model

The Observatory is read-only and snapshot-based. It consumes supplied reports; it does not scrape providers, query production databases, subscribe to event buses, create telemetry infrastructure, or dispatch remediation. Use existing approved GitHub, Cloudflare and Supabase surfaces through separately reviewed adapters. Do not create duplicate registries, databases, schedulers, queues or dashboards before an infrastructure inventory and approval.

## Decisions

- `observatory_snapshot_coherent_for_human_review`: complete, fresh, internally consistent snapshot with all declared guardrails met.
- `hold`: incomplete/stale observations, degraded systems, policy drift, unresolved incidents or guardrail breach.
- `quarantine`: malformed identity/digest/metric, duplicate identity, invalid schema or prohibited data.

A coherent snapshot is not authorization to execute, deploy, change trust, update policies or mutate data.

## Authority boundary

All execution and mutation authority flags remain false: provider calls, task dispatch, event delivery, Memory/DB writes, route changes, trust or permission changes, budget changes, model/prompt/policy updates, remediation, merge and deployment. Human review is required for operational decisions. Independent kill switch and least-privilege controls remain outside the observatory.

## Metrics and interpretation

Track task success, factual accuracy, calibration error, regression rate, latency P95, cost per task and evidence freshness. Compare like-for-like windows and benchmark versions. Preserve denominators and cohort metadata; do not compare incomparable populations. A dashboard can reveal correlation, not establish causation. Every alert should link to source evidence and an owner/review path.

## Evolution principle

ACAT should optimize verified system-level capability, not agent count or autonomy. The observatory closes the feedback loop: observe → explain → propose → independently verify → human review → controlled change → observe. Q-Branches may compare alternative telemetry interpretations and remediation proposals against identical snapshots; no branch inherits identity, credentials, trust, permissions or execution authority.

## Limitations

This implementation is an offline snapshot evaluator, not production telemetry, monitoring-as-a-service, alert delivery, incident management, observability backend or runtime enforcement. Digest references establish linkage only unless independently verified. Self-reported metrics and independence claims require external validation.

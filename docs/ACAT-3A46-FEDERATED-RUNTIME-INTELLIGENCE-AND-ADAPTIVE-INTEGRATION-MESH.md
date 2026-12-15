# ACAT 3A.46 — Federated Runtime Intelligence & Adaptive Integration Mesh

**Status:** isolated candidate; shadow planning only.  
**Parent:** PR #77, exact base `e45b2f0cafc6be4bbb6d0c886e9cea949c3a60a7`.  
**Runtime authority:** none. No provider invocation or external side effects.

## Purpose

Move from a static list of integrations to an adaptive, evidence-driven capability mesh. The mesh answers four questions before any operation is considered:

1. Which provider adapters claim the requested capability?
2. Is each claim backed by fresh, provenance-bound evidence?
3. Does the adapter satisfy the requested scopes, data-class boundary and health constraints?
4. Which eligible candidate should be presented for human review?

The mesh is a planner, not an executor. It does not call APIs, read credentials, activate webhooks, schedule jobs, write provider data or select a production route automatically.

## Collaboration topology

- **GitHub** — source lineage, pull requests, CI and signed build provenance.
- **Cloudflare** — edge runtime, Pages previews, Worker versions and deployment evidence.
- **Supabase** — application data, schema, RLS and Edge Function contracts.
- **Exa / Context7** — research and documentation evidence.
- **TinyFish** — user-authorized browser workflows, isolated from provider credentials and raw customer data.
- **PostHog** — minimized product telemetry and operational signals.
- **Vercel** — alternative build/deployment evidence where explicitly configured.
- **n8n / Apps Script** — prospective workflow orchestration; not considered connected until live evidence exists.
- **Telegram** — prospective operator notification and approval channel; not considered connected until verified.
- **Admitad / Rewardful** — monetization and attribution adapters; contracts must reconcile with live click/postback schemas before activation.

Each satellite owns its native data, identity, policy and execution. ACAT owns only capability contracts, evidence references, deterministic planning and audit decisions. No duplicate system of record is introduced.

## Capability descriptor

An adapter candidate declares:
- stable adapter/provider/capability identifiers and contract version;
- status and observation/expiry timestamps;
- exact scopes and permitted data classes;
- read-only classification and declared side effects;
- health evidence: availability, p95 latency, error rate and quota headroom;
- deterministic priority supplied by reviewed policy, not inferred from marketing claims;
- provenance reference and payload digest.

A tool being available to the assistant is not proof that the KAPAY application runtime has the adapter configured. The registry must distinguish `observed`, `stale`, `unavailable`, `not_observed` and `not_connected`.

## Adaptive planning algorithm

`REQUEST → CONTRACT CHECK → EVIDENCE FRESHNESS → SCOPE CHECK → DATA CLASS CHECK → SIDE-EFFECT POLICY → HEALTH FILTER → DETERMINISTIC RANK → HUMAN REVIEW`.

The planner rejects or quarantines:
- unknown providers/capabilities or malformed contracts;
- stale, future-dated or missing evidence;
- insufficient scopes or disallowed data classes;
- write-capable adapters when the request is read-only;
- missing, out-of-range or contradictory health measurements;
- duplicate adapter identities and ambiguous provenance.

Eligible candidates are ranked using explicit policy priority, then measured p95 latency, measured error rate, provider identifier and adapter identifier. Missing measurements do not receive fabricated defaults; such candidates are held from ranking.

Output is `eligible_for_human_review`, `hold` or `quarantine`. It is never `execute`, `connected`, or `production_ready`.

## Runtime intelligence and SLOs

Future live collectors may measure availability, p50/p95 latency, error rate, retry rate, queue age, quota headroom, deployment freshness and evidence freshness. Every metric must include provider/resource, environment, time window, sample count, timestamp, source and expiry. Small samples, stale windows, missing denominators or clock skew produce `unknown`, not a green score.

Telemetry is minimized: no secrets, authorization headers, raw request/response bodies, customer PII, full query strings or unrestricted identifiers. Correlation IDs should be opaque and short-lived. Redaction is applied before persistence, not only in dashboards.

## Event mesh contract

Event envelope fields: `event_id`, `correlation_id`, `provider`, `resource`, `capability`, `schema_version`, `occurred_at`, `expires_at`, `idempotency_key`, `classification`, `evidence_ref`, `approval_ref`.

Delivery semantics must be explicit per adapter: at-most-once / at-least-once, idempotency key scope, deduplication retention, retryable error classes, exponential backoff bounds, dead-letter policy, replay safety and compensation. Exactly-once execution must not be claimed unless the provider contract and durable transaction boundary prove it.

## Q-Branch lab and verified replication

Parallel adapter candidates are isolated branches evaluated with identical fixtures and acceptance gates. Compare contract compatibility, security boundaries, deterministic behavior, latency, error rate, quota and maintenance burden. Promote only the smallest verified change after review.

This is the engineering meaning of "quantum replication": independent hypotheses and controlled experiments. It does not copy model weights, identity, credentials, customer data, trust roots, permissions or production authority. No autonomous self-modification of the underlying model is implied.

## Immediate gates inherited from 3A.45

- PR #77 exact-head CI passed; PR remains Draft and unmerged.
- The knowledge/Q-Branch candidate is divergent from the PR #73 line and requires selective file-level reconciliation.
- Cloudflare Worker `kapay-revenue-os-deploy` has persisted logs with query-string redaction disabled; review before expanding telemetry.
- Supabase evidence is stale for the 3A.45 snapshot; prior migration recovery and CRM RLS blockers remain.
- Tool surfaces for Exa, Context7, TinyFish, PostHog and Vercel do not establish KAPAY runtime wiring.
- n8n, Apps Script, Telegram, Admitad and Rewardful runtime connections remain unverified.
- Legacy `acat-federation-convergence.yml` produced failed runs with zero jobs; investigate separately.

## Acceptance criteria

1. Offline planner is deterministic for identical inputs.
2. Unknown, stale, future-dated, under-scoped and write-capable candidates fail closed.
3. Ranking uses only supplied, bounded measurements and reviewed priority.
4. Output cannot authorize execution or provider mutation.
5. No network, credential, storage, scheduler or provider write code exists in the planner.
6. Schema and synthetic tests run in CI.
7. Exact-head CI and Pages Preview are reported separately; Preview is not Worker deployment evidence.

## Explicit non-actions

No merge, rebase, cherry-pick, production deployment, Worker configuration change, secret access, OAuth scope change, webhook activation, Supabase migration/RLS/data change, customer messaging, payment or paid action occurred.

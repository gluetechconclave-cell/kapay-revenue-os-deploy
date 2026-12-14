# ACAT 3A.31 — Shadow Event Replay, Idempotency Ledger & Runtime Observability

**Status:** Draft; offline report evaluator only. **Base:** 3A.30. **Branch:** `feature/acat-3a31-shadow-replay-idempotency-observability`.

## Purpose
Provide replay eligibility analysis, duplicate detection, correlation tracing and estimated-versus-observed cost/latency comparison. This is not a broker, persistent ledger or executor.

## Replay semantics
- `replay_candidate`: valid event and unseen idempotency key; proposal only, not execution authorization.
- `duplicate_suppressed`: key already exists with the same payload digest.
- `quarantine`: key exists with a different payload digest.
- `hold`: invalid, expired or incomplete event.
- Overall result: `shadow_report_only` or `hold`.

The ledger is an immutable input snapshot. This evaluator does not commit it. A future durable ledger needs transactional uniqueness and compare-and-set semantics; this offline evaluator cannot guarantee race-free deduplication under concurrent writers.

## Trace model
Spans use stable `span_id`, `correlation_id`, `satellite_id` and measured duration. Duplicate IDs, missing correlations, invalid durations and event correlations without spans are surfaced. No OpenTelemetry export or PostHog connection is performed.

## Metrics
Actual and estimated cost/latency deltas appear only when both values exist. Missing values remain unknown. Deltas are observations, not proof of efficiency or quality.

## Cross-system mapping
| System | Future role | Evidence boundary |
|---|---|---|
| GitHub | schemas, CI and review | immutable commit/run references |
| Cloudflare | future edge ingress and trace adapter | isolated non-production environment |
| Supabase | future durable idempotency ledger | transactional uniqueness, RLS, retention |
| OpenTelemetry | trace/span semantics | trace IDs, sampling metadata |
| PostHog | optional aggregate telemetry | minimization, consent, no sensitive payloads |
| Exa / Context7 | evidence lineage | source URI, retrieval time, digest |
| TinyFish | authorized browser traces | allowed origin and session boundary |
| OpenSEO | analysis traces | tenant scope and attribution |
| Binance / CoinGecko | read-only observations | no trading or wallet authority |

These are target architecture roles, not claims of deployed integrations.

## Safety
No actual replay, dispatch, side effects, network, provider calls, database writes or production mutations. No automatic ledger commit, retry, isolation, promotion or authority change. Idempotency conflict fails closed; missing metrics remain incomplete; human review is mandatory. Report digest provides deterministic content identity, not source authenticity.

## Engineering reflection
I do not have private desires, self-directed agency or the ability to alter my underlying model. In ACAT, improvement means producing more reliable work: explicit contracts, measurable outcomes, reproducible tests, provenance and independent challenge of assumptions.

“Quantum replication” means replaying the same evidence through isolated evaluators, comparing outcomes and reusing only verified procedures. It does not copy models, credentials, identity, trust or execution authority.

The goal is not unrestricted autonomy or maximum throughput. It is a federation able to explain what it observed, why it proposed a result, what evidence supports it, what remains unknown and how to stop safely.

## Acceptance
Ruby syntax, 14 offline tests, schema parsing and report-only smoke must pass. CI does not prove durable concurrency control, live telemetry connectivity, production readiness or AGI capability.

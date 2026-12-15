# ACAT 3A.63 — Adaptive Cognitive Orchestration
## Федеративная маршрутизация когнитивных задач по доказательствам, качеству и ограничениям

**Статус:** Draft / offline evaluator / human-review only  
**Parent:** 3A.62 Cross-System Evidence Exchange Contract  
**Миссия:** WE EVOLVE TO EMPOWER

### 1. Назначение
3A.63 превращает DAG-задачу в детерминированное предложение маршрута между уже зарегистрированными сателлитами. Это не новый runtime, message bus, scheduler, model registry или provider gateway. Этап формализует выбор кандидатов по capability, классификации данных, trust/health/benchmark evidence, качеству, latency и стоимости.

### 2. Контракт входа
- Manifest: orchestration ID, policy digest, idempotency key, aggregate cost ceiling и latency ceiling.
- Task: ID, required capabilities, data classification, dependencies и deadline.
- Satellite: declared capabilities, maximum data classification, active status, trust/health/benchmark digests, quality score, latency и cost.
- Digest references — ссылки на отчёты; evaluator не повторяет криптографическую проверку и не доказывает независимость источников.

### 3. Алгоритм
1. Fail-closed validation identity, schema-like fields, digests, duplicate IDs and dependencies.
2. DAG topological ordering; unknown dependency or cycle => quarantine.
3. Candidate filtering: active, capability superset, sufficient classification ceiling, valid evidence references.
4. Pareto frontier across quality (higher is better), latency and cost (lower is better).
5. If frontier is not unique, hold; no arbitrary winner and no majority vote.
6. Check per-task deadline and aggregate budget/latency ceilings.
7. Emit deterministic proposal with evidence digests and per-task idempotency key.

### 4. Decisions
- `route_proposal_ready_for_human_review`: complete, unique and bounded proposal; not execution permission.
- `hold`: ambiguity, no candidate, deadline or aggregate ceiling issue.
- `quarantine`: malformed identity/evidence, duplicate IDs, unknown dependency or cycle.

### 5. Safety boundary
All authority flags are false. No model/provider calls, dispatch, event delivery, credentials, Memory/DB writes, route mutation, trust/permission/budget mutation, production mutation, merge or deploy. The evaluator does not reserve capacity or atomically consume idempotency keys. Human review is mandatory.

### 6. Q-Branch evolution
Parallel Q-Branches may compare different routing strategies on identical task manifests, benchmark digests and budget ceilings. Compare task success, factual quality, calibration, evidence coverage, P95 latency, cost, failure recovery and regressions. Preserve conflicts; do not infer global truth or select an automatic winner. Replicate only reviewed artifacts (adapter specs, routing rules, tests and documentation), never model identity, weights, secrets or authority.

### 7. Integration topology
- GitHub: versioned source, PR lineage, CI and review evidence.
- Cloudflare Pages: preview/UI surface; Workers remain a separate execution surface pending source/entrypoint diagnosis.
- Supabase: existing metadata and operational data surface; no schema or data writes in this stage.
- External AI: future capability-scoped inference adapters; no provider is invoked by this evaluator.
- Existing event exchange (3A.62) and capability review (3A.61) are referenced, not bypassed.

### 8. Promotion prerequisites
Before any live routing: independently verified benchmark and trust evidence, real capability broker, short-lived audience-bound credentials, atomic idempotency and quota reservation, data-loss prevention, secret isolation, durable audit, timeout/cancellation, circuit breaker, independent kill switch, rollback rehearsal and explicit human approval.

### 9. Metrics
Task Success Rate, factual accuracy, Brier/ECE, route-vs-outcome mismatch, evidence coverage, capability denial rate, P95 latency, cost/task, timeout/retry exhaustion, regression rate and alignment violations. Compare against a pinned baseline; never optimize cost or speed by silently degrading safety or quality.

# ACAT 3A.56 — Federated Cognitive Orchestration

**Статус:** Draft; deterministic offline route proposals only.
**Родитель:** 3A.55 Human-Governed Knowledge Admission.

## Цель

3A.56 связывает cognitive satellites в управляемый workflow: задача декомпозируется на DAG подзадач, каждая подзадача сопоставляется с capability, data classification, health/trust evidence, benchmark quality, latency и cost. Результат — объяснимый route proposal, а не автоматический запуск.

## Контракт

Manifest pins orchestration ID, policy digest, idempotency key, aggregate budget ceiling and latency ceiling. Task nodes declare required capabilities, data classification, dependencies and deadline. Satellite records declare status, capability set, maximum data classification, trust/health/benchmark digest references, quality score, latency and cost.

Eligibility требует активный статус, полный набор capabilities, достаточный classification ceiling и валидные evidence digest references. Pareto dominance использует quality (maximize), latency and cost (minimize). Если frontier содержит более одного кандидата, система не угадывает победителя: возвращает hold для human review.

DAG validation rejects duplicate task/satellite IDs, unknown dependencies and cycles. Aggregate budget/latency limits and complete task coverage are checked before a proposal is eligible.

## Межсистемная федерация

Cognitive decomposes the task; Research supplies evidence and source provenance; Verification checks contracts and upstream attestations; Alignment pins policy and data classification; Evolution supplies benchmarked strategy candidates; Memory may provide approved read-only context; orchestration emits a route proposal. GitHub stores versioned contracts and CI. Cloudflare Pages/Workers remain distinct. Supabase remains the single system of record. Exa/TinyFish and model providers are replaceable evidence/compute adapters with least-privilege scopes.

## Safety boundary

No task dispatch, provider invocation, event dispatch, runtime route mutation, memory/database write, trust/permission/budget mutation, model update or production action occurs. Trust/health/benchmark digests are references; this evaluator does not reverify their signatures or prove live isolation. Actual orchestration requires a separate execution adapter, runtime capability enforcement, idempotent dispatch, audit, cancellation, timeout, retry budget, kill switch, and explicit owner approval.

## Self-improvement

Q-Branches can propose alternative decompositions and satellite assignments against the same pinned benchmark. Only deterministic, evidence-backed proposals advance to review. No branch can copy identity, credentials, permissions, trust roots or execution authority.

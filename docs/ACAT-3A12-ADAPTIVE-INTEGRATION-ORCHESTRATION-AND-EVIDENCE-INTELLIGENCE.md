# ACAT 3A.12 — Adaptive Integration Orchestration & Evidence Intelligence

**Дата:** 2026-12-14  
**Режим:** read-only provider inventory + architecture/documentation + offline-first orchestration contract.  
**Цель:** объединить существующие системы и сателлиты через проверяемые capabilities, а не через общий набор credentials или неограниченный API proxy.  
**Production mutations:** none.  
**Release status:** design + evidence contract; runtime orchestration is not deployed.

## 1. Архитектурное решение

ACAT становится адаптивным интеграционным control plane над уже существующими системами. Он не заменяет GitHub, Cloudflare, Supabase, внешние API или их собственные системы истины. Он координирует ограниченные операции между ними, используя versioned capability contracts, policy checks, evidence и явное управление состоянием.

**Принцип:** один бизнес-факт — один владелец данных; одна интеграция — минимальный набор полномочий; каждое внешнее действие — проверяемое доказательство и audit trail.

Три плоскости остаются изолированными:

1. **Assistant Control Plane** — intent decomposition, capability planning, выбор инструментов, сравнение вариантов, формирование тестов и документации.
2. **Project Runtime Plane** — реальные API adapters, webhooks, Workers, Edge Functions, очереди и бизнес-операции.
3. **Governance Plane** — scopes, data classification, tenant boundaries, approvals, budgets, audit, release gates и rollback authority.

Assistant не получает автоматического доступа к секретам или production runtime. Runtime не может расширять собственные scopes. Governance может блокировать действие независимо от того, насколько уверенно его предлагает planner.

## 2. Целевая схема взаимодействия

```text
USER / BUSINESS INTENT
        |
        v
CAPABILITY PLANNER
  intent -> capabilities -> dependency graph
        |
        v
POLICY GUARDIAN <------ Registry / scopes / approvals / budgets
        |
        v
PROVIDER ROUTER
  GitHub | Cloudflare | Supabase | AI | Research | Messaging
        |
        v
VERSIONED ADAPTER CONTRACTS
        |
        v
EVENT / JOB ORCHESTRATION
  validate -> authn -> authz -> dedupe -> route -> execute
        |
        v
EVIDENCE NORMALIZER (3A.11)
        |
        v
EVALUATOR + AUDIT
  correctness | freshness | security | cost | latency | provenance
        |
        v
APPROVAL GATE -> PREVIEW / STAGING -> CONTROLLED RELEASE
```

Это логическая схема. Она не означает, что все перечисленные runtime компоненты уже развёрнуты или связаны между собой.

## 3. Capability-first provider mesh

Бизнес-модули запрашивают capability, а не конкретный бренд API. Router выбирает адаптер по среде, scopes, свежести evidence, доступности, стоимости и требованиям к данным.

| Capability | Candidate providers / existing systems | Preferred boundary |
|---|---|---|
| source_control_and_ci | GitHub | branch/PR/workflow evidence; writes только в разрешённую feature branch |
| edge_compute_and_preview | Cloudflare Pages / Workers | preview-first; отдельные Worker ownership и bindings |
| system_of_record_and_auth | Supabase | Postgres/Auth/Edge Functions; DB policy остаётся authoritative |
| external_research | Exa / TinyFish | read-only research; source URL, timestamp, confidence |
| workflow_automation | n8n / Apps Script | reuse existing instance first; no duplicate runtime |
| owner_notifications | Telegram Bot API | allowlisted chats; минимальные данные; approval deep-link |
| reporting_and_operator_views | Google Sheets / Drive | derived/export view only; Supabase remains source of truth |
| model_execution | connected AI providers / assistant tools | task-based routing; budget caps; no paid silent fallback |
| affiliate_network_sync | Admitad / Rewardful candidates | disabled until signed auth, replay, idempotency and staging evidence |
| financial_event_ingestion | provider webhooks -> Supabase | provider-specific signature + durable idempotency + atomic DB write |

Provider availability is not a connection claim. The registry remains the source of truth for observed status and evidence.

## 4. Adaptive planner and routing policy

Planner builds a directed acyclic dependency graph for each requested business outcome. Each node declares:

- capability and contract version;
- provider candidates and required scopes;
- input/output schema and data classification;
- environment and tenant/direction boundary;
- timeout, rate limit and bounded retry policy;
- idempotency key strategy;
- evidence freshness requirement;
- estimated cost class and fallback policy;
- rollback or compensating action where applicable.

Candidate selection order:

1. reuse an already connected and policy-compliant provider;
2. prefer read-only or narrowest possible capability;
3. prefer existing free-tier capacity within known quotas;
4. prefer the provider with the freshest verified evidence and strongest contract coverage;
5. use a fallback only if its data boundary and semantics are equivalent;
6. otherwise stop and request approval or report a blocked dependency.

The router must not silently switch providers when doing so changes data residency, privacy, financial semantics, retention, cost or authorization.

## 5. Shared event and job envelope

The 3A.11 evidence envelope remains the canonical observation record. Runtime events/jobs use the Registry event contract and additionally require:

- immutable event_id and schema_version;
- source and destination capability identifiers;
- occurred_at / received_at;
- correlation_id and causation_id;
- idempotency_key;
- actor and delegated authority reference;
- tenant/workspace/direction reference where applicable;
- sensitivity classification;
- approval_state and execution_mode;
- bounded retry metadata and dead-letter reason.

The envelope carries references and minimal metadata, not secrets or full customer payloads by default. Large or sensitive payloads stay in their owning system and are fetched only through a separately authorized adapter.

Delivery semantics are at-least-once unless a transaction boundary proves otherwise. Duplicate events are idempotently acknowledged; same key with different payload digest is quarantined as a conflict. Financial actions require durable idempotency and atomic transaction evidence.

## 6. Reliability and feedback control

Each adapter exposes a common operational surface:

- health_check — bounded, read-only and environment-specific;
- validate — schema, source authenticity, scopes and policy;
- execute — explicit capability call with timeout and idempotency context;
- normalize_error — stable error taxonomy without secrets;
- evidence — provenance, timestamps, provider request/correlation IDs where safe.

Required resilience patterns:

- bounded retries only for transient errors;
- exponential backoff with jitter and provider Retry-After respect;
- circuit breaker per provider/capability/environment;
- rate-limit budget and concurrency caps;
- dead-letter/quarantine for invalid or conflicting events;
- reconciliation jobs for delayed or uncertain outcomes;
- freshness TTL by evidence type; expired evidence becomes stale, not silently reused;
- redaction before logs, traces, telemetry and support exports.

No automatic retry of non-idempotent financial or external-send operations without a verified idempotency contract.

## 7. Evidence intelligence and drift detection

The 3A.11 normalizer supplies deterministic allowlisted snapshots. 3A.12 defines the next consumer-side rules:

- compare current evidence with last accepted snapshot by provider/resource;
- distinguish configuration drift, contract drift, health degradation and evidence expiry;
- retain evidence digest, observation time, source reference, adapter version and evaluator decision;
- show what changed, why it matters, blast radius and affected capabilities;
- never auto-upgrade lifecycle state based on a digest or successful HTTP response;
- open a review candidate when drift affects permissions, schema, endpoint, routing, cost or data classification.

Evidence statuses: `observed`, `stale`, `drifted`, `tested`, `blocked`. These describe evidence, not provider permissions. The integration lifecycle remains separate: DISCOVERED -> OBSERVED -> CONFIGURED -> CONNECTED -> TESTED -> PRODUCTION_APPROVED.

## 8. Assistant collaboration layer — operational role

В этой архитектуре моя роль — координационный интеллектуальный слой, а не самостоятельный владелец инфраструктуры:

- переводить бизнес-намерение в граф capabilities и зависимостей;
- искать наиболее подходящие API/tool surfaces и актуальные официальные контракты;
- сопоставлять схемы, версии, лимиты, scopes и ограничения провайдеров;
- предлагать provider-neutral adapters и contract tests;
- строить synthetic fixtures и сравнивать альтернативные реализации;
- оценивать корректность, безопасность, приватность, стоимость, задержку и устойчивость;
- формировать evidence-backed release recommendations;
- вести документацию, change log и lessons learned.

«Улучшение себя» здесь означает улучшение внешнего рабочего контура: точности маршрутизации инструментов, качества адаптеров, тестовых наборов, схем, redaction, evaluation и runbooks. Это не означает изменения базовой модели, самостоятельных желаний или доступа к аккаунтам вне предоставленных инструментов и разрешений.

## 9. Quantum replication / Q-Branch Lab

«Квантовый формат» формализуется как параллельное исследование взаимоисключающих вариантов в изолированных ветках:

- **A — Lean:** минимальный адаптер, минимальные scopes и стоимость;
- **B — Resilient:** retry, reconciliation, circuit breaker, наблюдаемость;
- **C — Scale:** многоконтурность, version negotiation, расширяемость и пакетная репликация.

Все варианты получают одинаковые fixtures, threat model и acceptance suite. Сравнение проводится по единой матрице: correctness, security, privacy, latency, cost, operability, reversibility. Победивший вариант переносится только через review и CI. Никакие credentials, customer data, production state или полномочия не клонируются.

## 10. Security, privacy and approval matrix

| Action class | Default | Gate |
|---|---|---|
| Read-only metadata | allowed within connected scope | evidence + redaction |
| Synthetic/offline tests | allowed | isolated fixtures |
| Preview deployment | candidate only | CI + exact SHA; no production route |
| Staging writes | disabled by default | explicit staging approval + rollback |
| Production schema/RLS/Auth | blocked | explicit owner approval + migration provenance + negative tests |
| Worker routes/bindings/secrets/cron | blocked | ownership + contract + security review + explicit approval |
| OAuth scopes/webhooks/provider activation | blocked | minimum scopes + signed contract + staging replay |
| Financial conversion/payout | blocked | signature + durable idempotency + atomicity + reconciliation + explicit approval |
| External publishing/messages | blocked by default | recipient/content policy + explicit send approval |
| Paid services or paid fallback | blocked | explicit cost disclosure and approval |

Critical actions are not inferred from broad requests for “maximum automation”. Approval must be specific to resource, environment, operation and expected impact.

## 11. Current runtime constraints — revalidated 2026-12-14

- GitHub repository and documentation branch are accessible through the connected integration; PR #22 remains Draft/open/unmerged.
- Supabase project `oliyosohbvroweyywzhf` is `ACTIVE_HEALTHY`, PostgreSQL 17.12.
- Live Edge Functions remain `affiliate-click` v1 and `affiliate-postback` v2, both `verify_jwt=false`; this is not an endorsement of public exposure.
- Migration ledger currently returns 20 entries; development branch `main` remains `MIGRATIONS_FAILED` per prior inspection. Eight original migration source gaps remain unresolved.
- CRM accounts/contacts RLS ownership gap remains a production blocker.
- Cloudflare has four previously inspected Workers with distinct ownership/binding boundaries; no cross-worker application call path is proven.
- Admitad, Rewardful, Telegram, Google Workspace, n8n/Apps Script and unified AI provider gateway remain unverified candidates unless a fresh authenticated handshake and contract evidence says otherwise.

No production SQL, Auth/RLS, Edge Function, Worker, binding, route, cron, secret, OAuth, webhook or paid-resource mutation was performed in 3A.12.

## 12. Implementation sequence

1. **3A.12 (this stage):** architecture, policy model, provider capability matrix, evidence/drift contract and documented runtime constraints.
2. **3A.13:** offline orchestrator prototype: DAG planner, provider scoring, policy simulator and synthetic event routing. No network or credentials.
3. **3A.14:** read-only evidence collector per provider, with freshness TTL, digest history and drift reports. Provider APIs remain in authorized tools/control plane.
4. **3A.15:** preview-only synthetic event relay and dead-letter/replay tests.
5. **3A.16:** isolated staging adapters for one low-risk capability at a time, after confirming existing staging resources and free-tier cost.
6. **Production promotion:** separate resource-specific approval only after security review, negative tests, rollback plan and exact release evidence.

## 13. Acceptance criteria

- Existing provider systems remain the source of truth; no duplicate CRM, database or scheduler is created.
- Every capability has owner, contract version, scope, environment, data classification, timeout, retry and idempotency policy.
- Provider routing is deterministic and explainable for a fixed evidence snapshot.
- Stale or conflicting evidence blocks unsafe routing.
- Secrets and sensitive payloads never enter normalized evidence or logs.
- Synthetic event replay is deterministic and idempotent.
- No paid fallback or production action can occur implicitly.
- CI and preview evidence are tied to an exact commit SHA.
- All unresolved blockers remain visible and cannot be promoted by documentation alone.

## 14. Engineering position

**Connect capabilities, not credentials. Reuse before create. Evidence before confidence. Preview before production. Approval before authority.**

The objective is not maximum number of integrations. It is maximum useful interoperability per unit of risk, cost and operational complexity.

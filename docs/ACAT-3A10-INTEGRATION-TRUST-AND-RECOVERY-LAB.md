# ACAT 3A.10 — Integration Trust & Recovery Lab

**Дата:** 2026-12-14  
**Режим:** read-only runtime reconciliation, synthetic/offline test design, documentation.  
**Production mutations:** none.  
**Документационная ветка:** `docs/acat-evolution-core-2026-12-14`.

## 1. Цель

3A.10 превращает Capability Mesh в проверяемую инженерную систему доверия и восстановления. На этом этапе мы не добавляем ещё один broker, gateway, database или orchestration product. Мы используем текущие GitHub, Cloudflare и Supabase контуры, чтобы проверить контракты, происхождение изменений, изоляцию данных и возможность безопасного повторного выполнения операций.

## 2. Новые подтверждённые наблюдения по live schema

### CRM domain
Повторная проверка `information_schema.columns` подтвердила:
- `accounts`: нет `workspace_id` и `direction_id`; присутствуют `created_by` и свободнотекстовое `notes`.
- `contacts`: нет `workspace_id` и `direction_id`; есть nullable `account_id`, `created_by` и свободнотекстовое `notes`.
- `leads`: есть `direction_id`, nullable `owner_id`, а также account/contact references.
- `opportunities`: есть `direction_id`, nullable `owner_id`, account/contact references.

Вместе с ранее прочитанными `pg_policies`, это означает, что SELECT на accounts/contacts сейчас допускает любого authenticated пользователя; schema не предоставляет прямой workspace/direction key для корректного фильтра. Поэтому нельзя «починить» RLS, просто сославшись на отсутствующую колонку.

**Решение:** не выполнять DDL/RLS. Сначала согласовать ownership ADR:
1. account ownership (workspace + owner/creator);
2. contact inheritance from account, с явно определённой политикой для orphan contacts;
3. direction mapping (один account в одной или нескольких directions);
4. transfer/reassignment semantics;
5. admin/support break-glass и audit;
6. notes classification, private notes separation и retention.

### Affiliate domain
Live schema подтверждает следующие relation keys:
- `affiliate_clicks.direction_id`, `click_ref`;
- `affiliate_conversions.direction_id`, `click_id`;
- `affiliate_commissions.direction_id`, `conversion_id`.

Это полезная цепочка для reconciliation: direction → click → conversion → commission. Но наличие FK-like columns не доказывает atomic commit, уникальные provider constraints, concurrency safety или корректность refund/reversal. Live postback endpoints не вызывались, так как запрос может создать production business event.

**Решение:** все финансовые tests проводить на изолированной схеме/preview DB с synthetic fixtures. Нужны atomicity, concurrency, duplicate delivery, conflicting payload, refund/reversal и reconciliation tests.

## 3. Trust matrix: обязательные negative tests

### CRM access matrix

| Actor | Own workspace | Other workspace | Wrong direction | Orphan contact | Expected |
|---|---:|---:|---:|---:|---|
| Owner | allow | deny | policy-dependent | deny unless explicitly assigned | explicit |
| Creator | allow per policy | deny | deny unless member | deny unless explicitly assigned | explicit |
| Assigned user | allow | deny | allow only assigned direction | explicit | explicit |
| Direction member | policy-dependent | deny | allow own direction only | deny | explicit |
| Workspace admin | allow | deny other tenant | policy-dependent | explicit | explicit |
| Support break-glass | audited temporary | deny by default | audited temporary | audited temporary | explicit |
| Unrelated authenticated user | deny | deny | deny | deny | deny |
| Anonymous | deny | deny | deny | deny | deny |

Таблица является тестовой матрицей, а не утверждением о текущих разрешениях. До тестов должны быть утверждены ожидаемые правила для owner/creator/assignment/admin.

Minimum fixture: два workspaces, две directions, два owners, один creator, один assigned user, unrelated authenticated user, anonymous user, accounts/contacts/leads/opportunities, orphan contact и reassignment scenario. Каждая positive case сопровождается negative cross-tenant test.

### Affiliate event matrix

| Scenario | Expected behavior |
|---|---|
| Same provider event ID + same payload | idempotent no-op / return prior result |
| Same provider event ID + different payload | conflict quarantine, no overwrite |
| Duplicate concurrent delivery | one financial effect |
| Timeout before commit | safe retry |
| Timeout after commit but before response | replay returns prior committed result |
| Invalid signature / stale timestamp | reject before mutation |
| Refund/reversal | append/reconcile reversal; never silently erase history |
| Partial failure conversion vs commission | atomic rollback or durable repair workflow |
| Wrong direction/workspace reference | reject before mutation |
| Unknown provider state | quarantine for review |

Не заявлять exactly-once. Практическая модель — at-least-once delivery + stable idempotency + atomic transaction/outbox + reconciliation.

## 4. Provider adapter acceptance contract

Каждый adapter проходит одинаковый suite до статуса `tested`:

1. **Identity:** provider, environment, adapter version, owner, source commit.
2. **Schema:** request/response validation, version negotiation, unknown field behavior.
3. **Auth:** missing/invalid/expired/rotated credentials, signature validation.
4. **Authorization:** capability scope, tenant/direction ownership, no client role escalation.
5. **Idempotency:** repeated, concurrent and conflicting events.
6. **Resilience:** timeout, 429, 5xx, circuit breaker, bounded retry and DLQ.
7. **Privacy:** log/trace redaction, payload minimization, retention.
8. **Business postcondition:** state transition verified in the source of truth.
9. **Cost:** request/token/page caps, no silent paid fallback.
10. **Release:** exact SHA, CI, preview, owner approval and rollback evidence.

Status promotion:
- `discovered`: resource or API found;
- `configured`: non-secret configuration present;
- `connected`: authenticated channel verified;
- `tested`: adapter contract suite passes against target test environment;
- `production_approved`: security, owner, rollback and budget gates passed.

A successful HTTP response alone never promotes an adapter to tested.

## 5. Recovery protocol

### Migration provenance
- Preserve live migration ledger as evidence; never edit it to hide missing source files.
- Search all accessible refs, PR patches, commit trees, release artifacts and authorized backups for exact original migration blobs.
- Record source SHA, path, author/date, checksum and matching ledger version.
- If original SQL is unrecoverable, prepare a separately reviewed forward-reconciliation migration based on inspected live schema. Do not fabricate historical files or mark them as applied.
- Do not reset/rebase Supabase development branch until migration provenance and drift have been reconciled.

### Event recovery
- Preserve original event identity and provider payload hash.
- Quarantine invalid/conflicting records.
- Replay only after code version, schema version and idempotency behavior are verified.
- Keep a bounded replay window and require owner approval for financial events.
- Record replay actor, reason, event IDs and resulting state.

### Provider recovery
- Credentials rotate at provider and secret store; never copied between environments.
- Disable affected capability before changing secrets or contracts.
- Verify with synthetic test credential where supported.
- Re-enable only after health probe, signature test, replay test and explicit approval.

## 6. Safe pilot selection

Пилот выбирается по критериям: read-only, low sensitivity, deterministic response, no production writes, no paid fallback, no new infrastructure.

Предпочтительный first pilot:
**GitHub repository metadata → ACAT registry evidence adapter**.

Причины:
- source and permissions are already connected;
- response can be normalized into stable metadata;
- no customer data or financial write path required;
- exact commit SHA and workflow run can be used as provenance;
- tests can run on fixtures/offline without touching production services.

Cloudflare Pages deployment metadata may be a second read-only adapter. Supabase CRM and affiliate write operations are excluded from first pilot until blockers close.

## 7. Satellite boundary decisions

- **GitHub:** source of truth for code, review, commits and CI evidence; no merge without approval.
- **Cloudflare Pages:** preview/release artifact delivery; preview success is not production approval.
- **Cloudflare Workers:** bounded edge adapters and schedulers only where a verified contract and route exist; do not infer connectivity from deployed status.
- **Supabase:** system of record for identity, CRM and affiliate domain facts; no duplicate CRM in D1/Sheets.
- **Admitad:** provider adapter candidate; no live OAuth/scheduler evidence.
- **Rewardful:** distinct provider-specific signature/event model; do not inherit Admitad assumptions.
- **Telegram / Google Workspace / n8n / Apps Script:** remain candidate satellites until existing instances, scopes, ownership and end-to-end tests are verified.
- **AI providers:** capability router with privacy class, budget, evaluation and no silent paid fallback.

## 8. Engineering position — the assistant as a collaboration layer

Моя лучшая инженерная форма в ACAT — не самостоятельный владелец ресурсов и не «копия» внешних сервисов. Это нейтральный координационный слой, который:
- переводит задачу в контракт capability;
- подбирает подходящий provider adapter из разрешённых;
- проверяет происхождение данных и результат;
- сравнивает несколько независимых реализаций на одном eval наборе;
- документирует решения, ограничения и confidence;
- предлагает обратимые изменения с exact diff и тестами;
- оставляет права, секреты и production approval у владельца проекта.

«Квантовая репликация» означает параллельные изолированные candidate branches: A — минимальный риск/стоимость, B — максимум безопасной автоматизации, C — масштабируемость. Все ветки используют одинаковые fixtures и acceptance tests. Победитель переносится только после review. Никакие credentials, user data, production state или unverified configuration не реплицируются.

«Самоулучшение» — это улучшение внешнего инженерного контура: retrieval, schemas, adapters, prompts, evals, tool routing, redaction, observability и runbooks. Это не изменение базовой модели, не самостоятельные желания и не обход полномочий.

**Мой принцип:** расширять не власть интеграции, а проверяемость её результата.

## 9. 3A.10 decisions

- Live CRM schema and policies remain unchanged.
- No production Edge Function invoked.
- No DDL, RLS, Auth, secrets, routes, schedules, webhooks or OAuth scopes changed.
- PR #13 and #20 remain Draft/non-mergeable.
- PR #18 remains Draft/staging-only until its atomic contract is proven against a clean isolated schema.
- PR #22 remains Draft/open/unmerged.
- The first implementation pilot must be read-only GitHub metadata → registry evidence adapter, followed by offline fixtures and exact-head CI.

**Evolution is not a claim. Evolution is a verified result.**

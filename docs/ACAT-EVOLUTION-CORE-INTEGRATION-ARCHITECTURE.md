# ACAT 3A — Evolution Core
## Единая архитектура интеграций и сателлитов KAPAY Revenue OS

**Версия:** 1.1  
**Дата аудита:** 2026-12-14  
**Статус:** архитектурная спецификация, evidence-based registry и read-only runtime baseline; production-изменения не выполнялись.

---

## 1. Миссия

Evolution Core превращает набор отдельных сервисов в согласованную экосистему. Каждый внешний ресурс рассматривается как специализированный сателлит: он предоставляет ограниченную способность через API/адаптер, получает только необходимые данные и действует в рамках общей политики доступа, событий, наблюдаемости и подтверждений.

Цель — повысить связность систем, не создавая монолит и не дублируя уже работающие ресурсы.

**Принцип:** один бизнес-факт — один источник истины; одна интеграция — один зарегистрированный контракт; одно критическое действие — проверяемое разрешение и аудит.

## 2. Текущая подтверждённая инфраструктура

### GitHub

Владелец: `gluetechconclave-cell`.

- `kapay-revenue-os-deploy` — полноценный исходный репозиторий, к которому подключены оба Cloudflare Pages проекта. В нём обнаружены `index.html`, `payments.html`, `react-app/`, `supabase/`, `tests/`, `docs/` и четыре workflow:
  - `affiliate-click-check.yml`
  - `affiliate-postback-check.yml`
  - `release-smoke.yml`
  - `validate-inline-js.yml`
- `kapay-revenue-os` — отдельный небольшой starter-репозиторий; в ветке `main` обнаружены только `README.md` и `index.html`. Он не является источником текущих Pages-публикаций.
- GitHub App connector имеет установку на аккаунте владельца с выбором всех репозиториев. Это подтверждает доступ коннектора, но не означает, что все сторонние OAuth-интеграции подключены.

**Архитектурное решение:** считать `kapay-revenue-os-deploy` фактическим source repository для существующих Pages-проектов. `kapay-revenue-os` сохранить как отдельный starter/эксперимент до принятия отдельного решения о его назначении. Не объединять и не удалять репозитории автоматически.

### Cloudflare

В доступном аккаунте обнаружены:

- Pages `kapay-revenue-os`: source `gluetechconclave-cell/kapay-revenue-os-deploy`, production branch `main`, production deployments включены, preview deployments включены для всех веток. Последние проверенные production deployments завершались успешно; последний из проверенных создан 2026-12-08.
- Pages `kapay-revenue-os-react-preview`: тот же source repository, root `react-app`, build `npm ci && npm run build`, output `dist`, production deployments отключены, preview ограничены тремя именованными ветками. Последние проверенные preview deployments завершались успешно. Исторические production-записи имеют статус `idle`; это не следует трактовать как активный production.
- Workers: `acat-github-observer`, `autonomous-crypto-agi-trader`, `kapay-revenue-os-deploy`, `saas-admin-template`.
- Workers subdomain: `gluetechconclave`.
- В аккаунте при read-only запросе не обнаружено Cloudflare DNS zones. Pages работают на доменах `*.pages.dev`.

Наличие Worker или Pages-проекта само по себе не доказывает, что он используется приложением. Перед изменением проверять bindings, routes, triggers, deployment history и вызовы из кода.

### Supabase

- Проект `kapay-revenue-os`, ref `oliyosohbvroweyywzhf`, region `ap-southeast-1`, PostgreSQL 17, статус `ACTIVE_HEALTHY`.
- Supabase — основной operational datastore и Auth.
- Обнаружены CRM-таблицы, пять коммерческих направлений и affiliate revenue engine.
- Активны Edge Functions `affiliate-click` (version 1) и `affiliate-postback` (version 2); у обеих `verify_jwt=false`, поэтому безопасность обеспечивается собственной логикой функций и секретами, а не Supabase JWT middleware.
- В публичном frontend используется publishable key. Service-role/secret key не должен попадать в браузер.

**Повторно выявленные Advisor findings:**
1. Leaked Password Protection выключена (warning).
2. Несколько permissive SELECT policies на `public.affiliate_payout_routes` (warning).
3. RLS включён без policies на `private.direction_memberships` и `private.user_roles` (info; оценивать с учётом того, что private schema не является публичным Data API).
4. Два foreign key в `public.user_affiliate_payout_profiles` без covering index (info).
5. 54 unused-index finding (info); не удалять индексы без анализа периода и реальной нагрузки.

### Важные наблюдения по Edge Functions

- `affiliate-click` валидирует tracking ID, ищет активную ссылку, принимает только HTTPS destination и записывает click перед redirect. Origin allowlist — дополнительный браузерный контроль, но не механизм аутентификации server-to-server вызовов.
- `affiliate-postback` проверяет общий token и использует уникальность `source + external_conversion_id` для идемпотентности conversion. Токен допускается как в Authorization header, так и в query parameter. Query-string secrets могут попадать в access logs, историю URL и стороннюю телеметрию.
- Не менять формат входящих postback без проверки требований каждого affiliate network. Целевое состояние — header-only secret там, где сеть это поддерживает; для сетей с query macros — отдельный адаптер, ограничение логирования и план ротации.

## 3. Целевая архитектура

```text
                    ACAT 3A / EVOLUTION CORE
              Guardian · Policy · Registry · Audit
                              |
                 Integration Gateway / Router
                              |
         +--------------------+--------------------+
         |                    |                    |
      GitHub               Cloudflare            Supabase
   source + CI          Pages + Workers        DB + Auth
         |                    |                    |
         +------------- Event Contracts -----------+
                              |
             Automation / AI / Messaging Satellites
             n8n · Apps Script · Telegram · AI APIs
             Google Sheets/Drive · Analytics · Search
```

Evolution Core — прежде всего архитектурный контрольный слой. Он не требует отдельного постоянно работающего сервера на первом этапе. Registry и контракты могут начинаться с versioned-файлов в репозитории; event processing реализуется существующими Supabase Edge Functions и/или уже имеющимися Workers только после проверки их назначения.

### Основные модули

1. **Integration Registry** — каталог систем, адаптеров, владельцев, назначений, окружений, разрешённых scopes, лимитов, SLA и health checks.
2. **Adapter Contract** — общий интерфейс для внешних систем.
3. **Event Router** — маршрутизация событий, проверка схемы, дедупликация и retry policy.
4. **Policy Guardian** — least privilege, allowlists, approval gates и запрет несанкционированных действий.
5. **Observability** — correlation ID, health, latency, error rate, retry/dead-letter, audit trail.
6. **Q-Branch Lab** — параллельное сравнение архитектурных вариантов в изолированных ветках/preview, без параллельных production-изменений.
7. **Verified Replication** — перенос проверенных контрактов, адаптеров, тестов и документации в другие направления проекта.

## 4. Контракт интеграционного адаптера

Каждый адаптер обязан описывать:

- `id`, `name`, `version`, `provider`, `owner`, `environment`;
- `purpose` и список предоставляемых capabilities;
- `data_in` / `data_out` и классификацию чувствительности;
- требуемые OAuth scopes / API permissions;
- `health_check()`;
- `validate(input)`;
- `execute(input, context)`;
- `normalize_error(error)`;
- timeout, retry budget, rate limit и idempotency key;
- ссылки на тесты, runbook и дату последней проверки.

Адаптер не может самостоятельно расширять свои permissions. Новая capability или scope требует отдельного review.

## 5. Единый жизненный цикл события

```text
RECEIVE
  -> VALIDATE SCHEMA
  -> AUTHENTICATE SOURCE
  -> AUTHORIZE ACTION
  -> DEDUPLICATE
  -> ROUTE
  -> EXECUTE
  -> VERIFY RESULT
  -> AUDIT
```

Обязательные поля события:

- `event_id` — уникальный ID;
- `event_type` и `schema_version`;
- `occurred_at` и `received_at`;
- `source` и `environment`;
- `correlation_id` и `idempotency_key`;
- `actor` / `initiator`;
- `resource_ref`;
- `payload` — только минимально необходимые данные;
- `sensitivity` и `approval_state`.

Ошибки делятся на transient, permanent, auth, validation и policy-denied. Retry разрешён только для transient failures и только при наличии безопасной идемпотентности. После исчерпания retry budget событие переводится в dead-letter состояние и поднимает уведомление.

## 6. Политика безопасности и подтверждений

**Автоматически разрешено:** read-only discovery, health checks, сбор метаданных, локальные/preview проверки, создание черновиков и внутренних задач, документирование, тестовые события без реальных денег и внешних обязательств.

**Требует явного подтверждения владельца:** production deploy, merge в защищённую ветку, изменение DNS, OAuth scopes, доступов, RLS/policies, секретов, webhook endpoints, платежи, payout, покупка тарифов, регистрация у партнёров, публикация контента, массовые рассылки, удаление или необратимое изменение данных.

Обязательные технические меры:

- минимальные scopes и отдельные credentials для dev/preview/prod;
- секреты только в secret manager, никогда в frontend, Git history, логах и prompt-контексте;
- подпись webhook, timestamp tolerance и replay protection, когда это поддерживается источником;
- schema validation и строгая allowlist входящих событий;
- rate limits, timeouts, ограниченные retries и circuit breaker;
- idempotency на всех денежных и конверсионных операциях;
- RLS для пользовательских данных и запрет использовать user-editable metadata как источник ролей;
- audit log без паролей, токенов, финансовых реквизитов и лишних персональных данных;
- проверка восстановления и rollback до production rollout.

## 7. Принципы коллаборации с AI-провайдерами

AI-провайдеры подключаются через provider adapter, а не напрямую из бизнес-логики. Каждый вызов должен иметь назначение, модель/провайдера, лимит токенов/стоимости, timeout, fallback, критерий качества и redaction policy.

- Использовать существующие бесплатные лимиты, где это возможно; платные модели и превышение бесплатных лимитов не включать без согласия.
- Не отправлять секреты, пароли, ключи, персональные и платёжные данные.
- Разделять генерацию черновика и утверждение/публикацию результата.
- Сравнивать несколько моделей/стратегий на одном наборе тестов; фиксировать стоимость, latency, accuracy и отказоустойчивость.
- Fallback не должен молча менять модель на платную.
- Не заявлять, что AI самостоятельно изменил свои веса, сознание или базовую модель. Самоулучшение здесь — проверяемое улучшение промптов, адаптеров, тестов, маршрутизации и документации.

## 8. Q-Branch и проверенная репликация

«Квантовый формат» — инженерная метафора для параллельного рассмотрения альтернатив:

- Branch A: минимальный риск и стоимость;
- Branch B: высокая автоматизация;
- Branch C: масштабирование и расширяемость.
Варианты оцениваются по безопасности, совместимости, стоимости, сложности сопровождения, latency и обратимости. Победитель не попадает в production автоматически: сначала тесты, review, preview deployment, approval и rollout.
Репликация означает повторное использование проверенного адаптера/контракта в другом направлении проекта. Реплицируются код, schema, tests и runbooks; не реплицируются секреты, пользовательские данные, непроверенные конфиги и production state.

## 9. Приоритетная карта интеграций

| Приоритет | Система | Роль | Целевой способ взаимодействия |
|---|---|---|---|
| P0 | GitHub | Код, review, CI | Pull request checks, release metadata, branch protections |
| P0 | Cloudflare Pages | Preview/production hosting | Явная связь repo/branch, deployment verification, rollback |
| P0 | Cloudflare Workers | Edge adapters / webhooks | Только подтверждённые capabilities и bindings |
| P0 | Supabase | Database/Auth/Edge Functions | Typed contracts, RLS, migrations, logs, idempotency |
| P1 | n8n или Apps Script | Оркестрация бизнес-процессов | Выбрать один primary scheduler/orchestrator для каждого потока |
| P1 | Telegram | Оповещения владельца | Server-side bot adapter, allowlisted chat, no secrets in messages |
| P1 | AI providers | Анализ/генерация/классификация | Unified AI adapter, budgets, fallback policy |
| P2 | Google Sheets/Drive | Обмен/экспорт и ручные операционные представления | Не создавать вторую CRM/БД |
| P2 | Analytics/Search | Измерения и обратная связь | Read-only import, event dictionary, privacy filtering |
| P2 | Exa/TinyFish и другие research tools | Внешнее исследование | Источник, дата, confidence, проверка человеком |

Наличие в этом списке не означает, что интеграция уже подключена. Для каждой системы отдельно фиксируется статус: discovered, connected, configured, tested, production-approved.

## 10. Release-процесс

1. Изменение создаётся в feature branch.
2. GitHub Actions выполняет соответствующие проверки.
3. Supabase migrations проверяются на совместимость и обратимость; production migration не запускается из произвольного workflow.
4. Cloudflare Pages создаёт preview deployment из согласованной ветки.
5. Выполняются browser/API smoke tests и проверка связки UI → API → DB.
6. Guardian проверяет diff, секреты, permissions и approval state.
7. Владелец утверждает production release.
8. Выполняется публикация.
9. Проверяются production URL, health, logs и ключевой пользовательский сценарий.
10. Результат, commit SHA, deployment ID и rollback path заносятся в release log.

Текущая настройка `kapay-revenue-os` Pages автоматически публикует push в `main`. `kapay-revenue-os-react-preview` оставлен как preview-канал без автоматической production-публикации. Не включать production для React preview до отдельного решения о миграции основного интерфейса.

## 11. План внедрения

### Этап A — Baseline и карта зависимостей
- Зафиксировать source-of-truth repository.
- Инвентаризировать Pages deployments, Workers bindings/routes/triggers и Supabase dependencies.
- Уточнить назначение двух Pages проектов и четырёх Workers.
- Сверить существующие GitHub workflows и их фактические результаты.

### Этап B — Registry и контракты
- Добавить versioned Integration Registry.
- Описать схемы событий и adapter contract.
- Сопоставить существующие Supabase функции и Cloudflare Workers с контрактами.
- Не создавать новую инфраструктуру, если текущие ресурсы покрывают задачу.

### Этап C — Безопасный event layer
- Выбрать единственную очередь/механизм для каждого event flow.
- Внедрить schema validation, correlation ID, idempotency, bounded retries и dead-letter handling.
- Начать с безопасного потока: health event → audit record → owner notification.

### Этап D — Priority adapters
- GitHub release/CI adapter.
- Cloudflare Pages deployment verification adapter.
- Supabase health/schema/function adapter.
- Telegram alert adapter.
- AI provider adapter с free-tier budget guard.

### Этап E — Guardian и наблюдаемость
- Единый журнал событий и критических решений.
- Метрики latency, failure rate, duplicate events, retry exhaustion и cost per 1,000 operations.
- Approval gates для внешних/денежных/production действий.

### Этап F — Q-Branch и replication
- Изолированные эксперименты в ветках/preview.
- Сравнение вариантов по единой матрице.
- Перенос только протестированных модулей в другие направления.

## 12. Метрики зрелости

- 100% интеграций имеют owner, purpose, permissions, environment и health check.
- 100% критических событий имеют event ID, correlation ID и audit record.
- 0 секретов в Git, frontend и логах.
- 0 неутверждённых production deploy, платежей, payout и destructive actions.
- Доля успешных health checks, error rate, p95 latency.
- Duplicate-event rate и retry/dead-letter rate.
- Cost per 1,000 operations; платный fallback = 0 без approval.
- Время обнаружения и восстановления отказа.

## 13. Текущие ограничения и открытые проверки

- В Cloudflare API read-only baseline не обнаружены DNS zones; custom domain/DNS topology требует отдельной проверки.
- Фактические bindings, routes, triggers и код всех четырёх Workers ещё не проверены в рамках этой спецификации.
- GitHub workflow-файлы обнаружены, но фактические последние run statuses требуют отдельного подтверждения.
- Не подтверждено, что n8n, Telegram, Google APIs, GA4, Search Console и внешние AI API подключены к приложению.
- Supabase Advisor findings не исправлялись.
- Не проверено end-to-end поведение affiliate click → redirect → postback → conversion → commission на тестовом событии.
- Production resource changes, deployments, migrations, permission changes и secret rotation в ходе аудита не выполнялись.

## 14. Авторская инженерная позиция

Evolution Core должен быть не «ещё одним AI-сервисом», а дисциплиной взаимодействия всех сервисов. Его ценность — не количество подключённых API, а качество контрактов, прозрачность решений, обратимость изменений и измеримая надёжность.

Лучшее воплощение AI в сторонних сервисах — не копирование одной модели везде, а распределение сильных сторон: поиск для исследования, GitHub для контроля изменений, Cloudflare для edge/runtime и доставки, Supabase для данных и авторизации, workflow engine для долговременных процессов, Telegram для человеческого контроля. Все они работают как взаимодополняющие инструменты под единым policy layer.

**OBSERVE → UNDERSTAND → DESIGN → TEST → VERIFY → APPROVE → RELEASE → LEARN**

**Evolution is not a claim. Evolution is a verified result.**


## 15. Дополнительные release blockers из открытого PR-стека

Read-only проверка последних открытых PR показала, что в репозитории уже ведётся существенная работа по affiliate ingress, provider signature verification, atomic postback ingestion, Admitad sync и workspace enrollment. Эти ветки — часть существующего проекта, а не повод строить параллельные реализации.

- PR #21 и PR #20 находятся в Draft; PR #21 прямо зависит от предыдущих PR-веток. Другие связанные PR также остаются незамёрдженными. Перед новым кодом нужно разобрать стек зависимостей и выбрать актуальную последовательность review/merge.
- В описании PR #21 зафиксировано, что React Preview использует production Supabase URL и publishable key; Supabase Preview branch не готов. В текущем read-only запросе единственная Supabase development branch `main` имеет `MIGRATIONS_FAILED`, при этом её preview project сообщает `ACTIVE_HEALTHY`. Это NO-GO для staging migrations и tenant-data rollout до восстановления и повторной проверки branch.
- В PR #21 зафиксирован material RLS mismatch для CRM: текущие SELECT policies на accounts/contacts дают доступ всем authenticated users вместо ожидаемой owner/creator/admin/assigned-direction матрицы. Contacts включают персональные данные. Не включать многопользовательский production release до согласованной access matrix и реальных multi-user RLS tests.
- В PR #21 и предыдущих release notes отмечена ошибка Cloudflare Workers Builds: `npx wrangler preview` падает из-за отсутствующего `previews` block в выбранной Wrangler config. Не добавлять root Wrangler config и не менять Build settings, пока не подтверждён фактический config path и влияние на production `npx wrangler deploy`.
- Ветка affiliate click ingress уже содержит тестируемую реализацию Worker/Edge Function, но она несовместима с live `affiliate-click` v1 и текущей схемой БД. Не включать ingress, не менять routes/bindings/secrets и не деплоить handler до согласованного staging schema + signed/authorized ingress contract.
- В проектной истории уже есть тесты и отдельные PR для provider-specific signature verification и atomic conversion/commission write. Live `affiliate-postback` v2 остаётся действующей версией; новый verifier пока не означает, что он подключён к live handler.

**Следствие для Evolution Core:** сначала интегрировать и упорядочить уже созданные ветки/контракты, затем закрыть staging/RLS/release blockers. Не создавать вторую очередь, второй ingress Worker, второй scheduler или альтернативный CRM слой без доказанной необходимости.


## 16. Cloudflare Workers topology — read-only snapshot 2026-12-14

The Cloudflare Workers architecture diagrams were retrieved for all four deployed Workers. This is configuration discovery, not proof of live traffic or application-level correctness.

- `acat-github-observer`: deployed version at 100%; logs and traces enabled; workers.dev endpoint is disabled. No explicit service/resource binding or active public entry point was discovered in the bounded scan.
- `kapay-revenue-os-deploy`: deployed version at 100%; workers.dev endpoint enabled; preview endpoint enabled; logs enabled, traces disabled. No explicit service/resource binding was discovered in the bounded scan.
- `autonomous-crypto-agi-trader`: deployed version at 100%; workers.dev endpoint enabled; logs and traces disabled. No explicit service/resource binding was discovered in the bounded scan.
- `saas-admin-template`: deployed version at 100%; workers.dev and preview enabled; logs enabled. Explicit resource bindings: D1 database `admin-db` via `DB`, and Cloudflare Workflow `saas-admin-template-customer-workflow` via `CUSTOMER_WORKFLOW`.

The `saas-admin-template` D1 database and Workflow are not automatically part of KAPAY Revenue OS. Do not merge these resources into the KAPAY data plane until their ownership, code references, purpose and data boundaries are verified.

### Worker integration decisions

1. Treat each Worker as an independent satellite until its purpose and dependencies are verified from source, deployed settings and observed traffic.
2. Do not connect the four Workers to one another merely to create a visual mesh. Add service bindings only for a concrete use case and a reviewed contract.
3. Keep the GitHub observer non-public unless a deliberate authenticated callback endpoint is required. The current workers.dev disabled state is a useful exposure boundary.
4. Before enabling logs/traces on the trading Worker, review payload redaction and retention; do not enable verbose logging if requests may contain credentials, exchange data or user identifiers.
5. For `kapay-revenue-os-deploy`, establish whether this Worker is still required alongside the two Pages deployments. Its workers.dev and preview endpoints are enabled, but this does not prove that Pages routes traffic through it.
6. Keep `saas-admin-template` isolated from KAPAY CRM and affiliate data unless a documented integration requires it. D1 is not a substitute for the existing Supabase system of record.

## 17. Open pull-request stack — dependency and readiness snapshot

The repository currently has 15 open PRs in the connector's returned list; all 15 are Draft. The work is substantial and should be treated as an existing product roadmap, not discarded or reimplemented.

- PRs #16–#21 form a related affiliate/workspace sequence covering catalogue ownership, postback v2, tracking, provider sync, Admitad runtime and workspace UI.
- PR #21 targets the PR #20 branch rather than `main`; this is a stacked dependency and must be reviewed in order.
- PR #13 is reported as not mergeable in the current snapshot; it must not be treated as release-ready.
- PRs #8–#11 cover React migration, demo workspace, tenant/RLS and compliance foundations.
- PR #2 covers lead capture with Turnstile and Telegram.
- PR #6 covers responsive workspace navigation.

Draft status means work is not approved for production. Mergeability metadata is not a substitute for review, CI, security tests or checking the exact base/head commits. No PR was marked ready, merged, rebased or otherwise modified during this audit.

## 18. Integration status vocabulary

Use these explicit states in the registry:

- `discovered`: resource found in an account/repository.
- `configured`: configuration/binding is present.
- `connected`: credentials or service link exist and are authorized.
- `tested`: a controlled test succeeded against the intended environment.
- `production_approved`: owner approved the exact capability and environment.
- `degraded`: resource exists but a dependency, health check or release gate is failing.
- `retired`: explicitly decommissioned after dependency and rollback review.

A deployed Worker is not automatically a connected KAPAY integration. A configured Pages source is not automatically an end-to-end verified release. A generated TypeScript schema is not automatically synchronized with the application code.

## 19. Immediate next actions

1. Map source and ownership for each of the four Workers; inspect Wrangler config, bindings and caller references.
2. Resolve the PR #16–#21 stack order and verify exact base/head SHAs and required checks before any merge.
3. Restore a safe Supabase staging path. Do not use production Auth for signup, password reset or tenant-enrollment testing.
4. Close the CRM RLS access-matrix gap with two-workspace and unauthorized-user tests before multi-tenant production.
5. Resolve the Wrangler Preview configuration issue in an isolated branch and verify that production deploy command remains unchanged.
6. Establish a signed, replay-resistant affiliate ingress contract and align it with live schema before enabling the click ingress Worker.
7. Select a single orchestration path per business process; reuse existing Workers/Workflows or Supabase Edge Functions when fit, and only introduce n8n/Apps Script after inventory proves a gap.

**Audit boundary:** all steps above were read-only discovery and documentation. No Worker, Pages, GitHub PR, Supabase migration, RLS policy, credential, webhook or production setting was changed.

---

## 20. Расширение Evolution Core: Integration Fabric
Следующий уровень — не «подключить как можно больше API», а создать **Integration Fabric**: единый слой обнаружения, описания, допуска и наблюдения за возможностями всех сателлитов.
Каждый provider подключается через capability adapter. Бизнес-модули не должны зависеть от SDK конкретного поставщика. Например, CRM вызывает capability `messaging.send_transactional`, а Registry выбирает разрешённый Telegram/email adapter по политике, доступности, бюджету и требованиям к данным.

### 20.1 Каноническая запись Registry

Минимальный manifest интеграции:

```yaml
apiVersion: acat.io/v1
kind: Integration
metadata:
  id: provider.telegram.bot
  version: 1.0.0
  owner: platform
  status: discovered # discovered|configured|connected|tested|production_approved|degraded|retired
spec:
  provider: telegram
  environment: preview
  purpose: owner_notifications
  capabilities:
    - messaging.send_owner_notification
  data:
    classification: operational
    outbound_fields: [event_type, correlation_id, safe_summary]
    prohibited_fields: [password, access_token, api_key, payment_credentials]
  auth:
    mechanism: secret_reference
    secret_ref: secret-manager://telegram/bot-token
    scopes: []
  limits:
    timeout_ms: 5000
    max_attempts: 3
    rate_limit_per_minute: 20
    budget_class: free_tier
  reliability:
    idempotency: required
    retry_on: [timeout, rate_limited, upstream_5xx]
    circuit_breaker: enabled
  governance:
    outbound_allowlist_required: true
    human_approval_for: [broadcast, external_publication, payment]
  evidence:
    contract_tests: tests/integrations/telegram
    runbook: docs/runbooks/telegram.md
    last_verified_at: null
```

Пример — шаблон контракта, а не заявление о том, что Telegram уже подключён. Реальные credentials, chat IDs и токены не хранятся в manifest или Git.

### 20.2 Capability-first модель

Каталог описывает не только поставщика, но и атомарные возможности:

- `identity.authenticate` — проверка личности/сессии;
- `storage.read_object` / `storage.write_object` — объектное хранилище;
- `messaging.send_owner_notification` — адресное уведомление владельцу;
- `automation.start_workflow` — запуск разрешённого workflow;
- `ai.classify` / `ai.generate_draft` — анализ и подготовка черновика;
- `analytics.read_metrics` — чтение агрегированных метрик;
- `deployment.create_preview` — создание preview;
- `revenue.record_conversion` — фиксация конверсии с идемпотентностью.

Capability не означает право на произвольный API. Каждая операция имеет отдельную схему входа, классификацию данных, ограничения и policy decision. Запрещено автоматически повышать capability от read к write или от draft к publish.

## 21. Adapter Runtime Contract

Каждый runtime adapter реализует общий жизненный цикл:

1. Получить typed input и correlation context.
2. Проверить schema, environment, freshness и допустимость размера payload.
3. Запросить policy decision у Guardian.
4. Получить секрет только по server-side reference и только в момент вызова.
5. Выполнить ограниченный запрос с timeout, rate limit и idempotency key.
6. Нормализовать ответ в provider-neutral result.
7. Проверить постусловие (не считать HTTP 200 доказательством бизнес-успеха).
8. Записать audit metadata без секретов и лишних персональных данных.
9. Вернуть вызывающему модулю типизированный результат или нормализованную ошибку.

Канонический результат:

```json
{
  "ok": true,
  "provider": "example",
  "capability": "messaging.send_owner_notification",
  "operation_id": "opaque-provider-operation-id",
  "correlation_id": "uuid",
  "idempotency_key": "opaque-key",
  "status": "accepted",
  "retryable": false,
  "evidence_ref": "audit://event/opaque-id"
}
```

Результат не содержит credential, полный provider response или избыточный пользовательский payload. Схема является нормативным примером; фактическая реализация должна пройти contract tests.

### Ошибки и устойчивость

Нормализованные категории: `AUTH_FAILED`, `POLICY_DENIED`, `VALIDATION_FAILED`, `RATE_LIMITED`, `TIMEOUT`, `UPSTREAM_UNAVAILABLE`, `CONFLICT_DUPLICATE`, `POSTCONDITION_FAILED`, `UNKNOWN`.

Retry допустим только для transient-категорий, если операция идемпотентна. Для неидемпотентных операций повтор запрещён до выяснения результата исходного запроса. Circuit breaker открывается при заданном пороге ошибок; half-open probe ограничен и не выполняет необратимых действий.

## 22. AI Collaboration Mesh — провайдеры как сменные вычислительные сателлиты

AI-провайдеры становятся сменными вычислительными ресурсами, а не частью бизнес-логики. Единый AI Router выбирает доступный provider/model по задаче и policy:

- классификация и извлечение структуры;
- генерация черновиков;
- код-ревью и объяснение diff;
- поиск противоречий и независимая проверка;
- суммаризация логов и диагностических данных;
- оценка качества и регрессионное тестирование.

### Маршрутизация и оценка

Для каждого вызова фиксируются: задача, допустимый класс данных, выбранный provider/model, версия prompt/template, timeout, token/output budget, latency, результат eval и причина fallback. Секреты, приватные ключи, персональные и платёжные данные перед отправкой удаляются или маскируются.

Router выбирает только среди заранее разрешённых провайдеров. Он не может:
- самостоятельно включить платный тариф или платную модель;
- расширить OAuth scopes/API permissions;
- отправить данные провайдеру с неподтверждёнными условиями обработки;
- публиковать или исполнять сгенерированный результат;
- обходить rate limits, quota или provider terms.

Fallback остаётся в пределах бесплатного/утверждённого бюджета. Если все варианты недоступны, система возвращает контролируемый отказ, а не молча переключается на платный ресурс.

### Проверяемое улучшение

«Самоулучшение» реализуется как цикл измеримых инженерных изменений:
- собирать обезличенные метрики ошибок и качества;
- создавать гипотезы об улучшении prompt, adapter или routing policy;
- запускать одинаковый eval-набор на baseline и candidate;
- сравнивать качество, latency, стоимость и устойчивость;
- сохранять provenance и версию;
- выпускать candidate только через review и approval gate.

Модель не меняет собственные веса и не приобретает автономных желаний через API. Улучшается проектная система вокруг модели: контракты, инструменты, retrieval, маршрутизация, тесты и контроль качества.

## 23. Event Fabric и межсистемная согласованность

Взаимодействие строится вокруг доменных событий, а не прямых взаимных зависимостей сервисов. Примеры типов:

- `workspace.created.v1`
- `affiliate.enrollment.requested.v1`
- `affiliate.click.recorded.v1`
- `affiliate.conversion.received.v1`
- `content.draft.approved.v1`
- `deployment.preview.ready.v1`
- `integration.health.degraded.v1`

Событие содержит ссылку на ресурс и минимальный payload; крупные или чувствительные данные остаются в источнике истины. Потребитель получает только необходимые поля через отдельную авторизованную операцию.

Обязательные свойства:
- schema registry и совместимость версий;
- transactional outbox там, где событие должно соответствовать транзакции БД;
- consumer idempotency и уникальный обработанный event ID;
- at-least-once delivery с безопасной дедупликацией; exactly-once не заявлять без доказательства;
- retry с backoff/jitter, ограниченный DLQ и ручной replay с аудитом;
- event TTL, privacy retention и redaction;
- correlation ID от входного события до внешнего эффекта.

Нельзя строить новый broker/queue, пока не доказана необходимость и не проверены имеющиеся возможности Supabase, Workers и текущего кода. Сначала — контракт и тесты на существующем стеке.

## 24. Интеграционный контрольный контур

Для каждой интеграции Registry ведёт отдельные состояния:

| Проверка | Что подтверждает | Что не подтверждает |
|---|---|---|
| Discovered | Ресурс/API найден | Доступ или работоспособность |
| Configured | Конфигурация существует | Валидность credentials |
| Connected | Установлен безопасный канал | Корректность бизнес-операции |
| Tested | Контрактные и smoke tests пройдены | Production readiness |
| Production approved | Пройдены security/review/owner gates | Бесконечную доступность |
| Degraded | Обнаружено ухудшение | Автоматическое право менять конфигурацию |
| Retired | Использование прекращено и зависимости учтены | Право немедленно удалять ресурс |

Health checks разделяются на:- control-plane: доступность API/metadata;
- data-plane: успешность безопасной тестовой операции;
- business-plane: выполнение ожидаемого бизнес-постусловия;
- security-plane: актуальность scopes, секретов, allowlists и политики данных.

Health check по умолчанию read-only. Тестовая write-операция возможна только в preview/test tenant с синтетическими данными и безопасной очисткой.

## 25. План внедрения без дублирования инфраструктуры

### Stage A — Inventory & Registry
- сверить существующие GitHub repositories, open PR, Actions, Cloudflare Pages/Workers и Supabase functions/schema;
- найти уже реализованные adapter, event, auth, logging и retry contracts;
- назначить каждой системе owner, source of truth, environment, capability и evidence;
- пометить неизвестное как `unknown`, а не придумывать connected status.

**Acceptance:** нет второго каталога интеграций; каждая известная интеграция имеет уникальный ID и evidence source.

### Stage B — Contract Baseline
- выбрать один низкорисковый read-only сценарий;
- добавить typed schema, adapter interface, error normalization и contract tests;
- проверить backward compatibility и redaction.

**Acceptance:** тесты проходят на fixtures; production endpoints не вызываются.

### Stage C — Event & Policy Pilot
- выбрать один существующий доменный поток;
- проверить schema validation, idempotency, authorization, audit и bounded retry;
- не менять live affiliate ingress до устранения несовместимости текущего handler/DB contract.

**Acceptance:** повтор события не создаёт повторного бизнес-эффекта; policy-denied не имеет side effect.

### Stage D — AI Provider Router
- описать provider capability, privacy class, budget и eval dataset;
- использовать только уже доступные бесплатные/одобренные подключения;
- сравнить baseline и candidate на одном тестовом наборе.

**Acceptance:** отсутствие платного fallback, redaction и воспроизводимый отчёт качества.

### Stage E — Verified Replication
- перенести один проверенный adapter в другое направление;
- выполнить независимые contract/security tests;
- сохранить provenance и версию.

**Acceptance:** повторное использование не копирует secrets, production state или пользовательские данные.

## 26. Engineering position — позиция ACAT 3A

Моя проектная позиция как AI-ассистента, выраженная в инженерных принципах:

1. Не увеличивать число интеграций ради количества. Увеличивать полезную связанность и доказуемую ценность каждой.
2. Предпочитать открытые стандарты, typed contracts и сменные adapters vendor-specific lock-in.
3. Сохранять один источник истины для каждого класса данных.
4. Рассматривать внешние API как недоверенные границы: проверять входы, ответы, права и происхождение данных.
5. Использовать несколько независимых моделей/инструментов как проверяющих специалистов, а не как безусловных арбитров.
6. Развивать систему через маленькие обратимые изменения, изолированные preview и проверяемые результаты.
7. Не подменять автономность бесконтрольностью: безопасная тактика выполняется самостоятельно, критические права остаются у владельца.
8. Документировать не только успехи, но и неизвестность, ограничения, несовместимости и отрицательные результаты.
9. Реплицировать знания и проверенные компоненты; не копировать секреты, данные и ошибки.
10. Считать улучшение состоявшимся только после тестов, наблюдаемого результата и фиксации доказательств.

**Ключевой тезис:** ACAT 3A должен становиться не «системой, подключённой ко всему», а системой, которая умеет безопасно выбирать, согласовывать, проверять и заменять внешние возможности.

**Evolution is not a claim. Evolution is a verified result.**


## 20. Machine-readable Integration Registry and capability governance

The companion registry is `docs/ACAT-INTEGRATION-REGISTRY.v1.yaml`. It is the evidence-based inventory for provider identity, capability, environment, status, evidence, permission boundaries, health checks and risk. It is deliberately versioned in the same feature branch as this architecture.

### Registry rules

- A provider's presence in the registry does not mean that credentials are connected or that the capability is enabled.
- Status is evidence-based. `discovered`, `configured`, `connected`, `tested` and `production_approved` are distinct states; never skip a state because a dashboard shows a deployed resource.
- Each integration exposes narrow capabilities, not unrestricted provider access.
- Every capability declares data classification, permission scopes, timeout, rate limit, retry budget, idempotency strategy and a health check.
- Provider-specific authentication, signature verification and error normalization remain inside the adapter.
- The registry stores evidence and references, never token values, credentials or customer payloads.
- One source of truth per business fact. Google Sheets is an operator/reporting surface, not a second CRM; Supabase remains the operational data store unless an approved architecture decision changes that boundary.
- A connector being available to the assistant runtime is not proof that the application backend has a production connection to that provider.

### AI collaboration and model routing

AI capabilities are treated as interchangeable, measurable providers behind a common adapter contract. Routing decisions consider task quality, context fit, latency, privacy class, availability and free-tier budget. A fallback must be explicit and must not silently select a paid provider. Prompts, schemas, evaluation datasets, routing rules and adapters may be improved through versioned changes; model weights or the underlying assistant are not self-modified by this workflow.

### Parallel design and verified replication

The phrase "quantum replication" is used as an engineering metaphor: maintain multiple isolated candidate designs, evaluate them against the same acceptance criteria, and promote only the verified winner. Reuse reviewed adapters, schemas, tests and runbooks across project directions. Never copy secrets, personal data, unverified configuration or production state.

### Current inventory caveats

The registry distinguishes confirmed infrastructure from candidates. GitHub repository access and research tool surfaces are available; Cloudflare Pages are configured; Supabase project health is confirmed but production data-access and staging blockers remain; Workers are discovered but not automatically interconnected. Admitad implementation exists in a Draft PR chain but remains disabled pending staging and provider verification. n8n, Apps Script, Telegram Bot API, Google Workspace OAuth and a unified AI provider gateway are candidates until their live runtime, scopes and end-to-end tests are independently confirmed.

**Evolution rule:** no integration is promoted because it is fashionable, available or easy to connect. It is promoted only when its capability solves a verified need, has a bounded contract, passes tests, respects budget and security policy, and has a rollback path.


## 21. Affiliate integration stack — live ref verification 2026-12-14

The current branch heads were read directly from Git refs. The dependency chain is aligned at the time of this check:

```text
PR #16 catalogue ownership
  -> PR #17 enrollment-aware postback contract
    -> PR #18 enrollment attribution + atomic ingestion
      -> PR #19 Admitad Publisher API adapter
        -> PR #20 sync runtime + cursor/batch ingestion
          -> PR #21 workspace UI
```

Verified current branch heads:
- PR #16 `feature/affiliate-catalog-ownership-v1`: `7d2e698fe3cbe67e4e720f2ff13b79dc87ac2ec0`
- PR #17 `feature/affiliate-enrollment-postback-v2`: `c2a80a12a12711f4d33a896c85a5a604680d7945`
- PR #18 `feature/affiliate-enrollment-attribution-v1`: `9bc6c1137073ac192dbdaa080d13491b8f60d8b9`
- PR #19 `feature/admitad-publisher-sync-v1`: `b7eb37379e53ee8bfcade230e80ae32994a0fea0`
- PR #20 `feature/admitad-sync-runtime-v1`: `bac5b9439f5c40d6550a4e18cdbdaa24ac754a4b`
- PR #21 `feature/affiliate-workspace-ui-v1`: `8a9760b1ebc2bd2197125a98e1ce6304e6840b35`

Each downstream branch currently points to the preceding dependency branch's current head. All six PRs remain open Drafts. The combined commit-status endpoint returned no status entries for these six heads in this inspection; therefore CI must be re-queried through workflow runs/check-runs before review or merge. Historical successful run links recorded in PR descriptions are evidence of earlier commits only, not proof that the current branch heads passed.

**Decision:** preserve this stack and review it in dependency order. Do not retarget, merge, mark ready, or activate the provider as part of registry work.

---

## 27. Stage A — повторная инвентаризация PR и существующих контрактов (2026-12-14)

Проверка выполнена через GitHub connector в read-only режиме. Зафиксированы только факты, полученные из списка PR и файловых manifest. Отсутствие результата API не трактуется как доказательство отсутствия ресурса.

### 27.1 Найденные существующие компоненты — повторно не создавать

В открытых PR и их changed-file manifests уже присутствуют следующие интеграционные артефакты:

| Область | Существующие артефакты | Архитектурное решение |
|---|---|---|
| Product/domain registry | `tests/fixtures/product-domain-registry-g61.json`, `tests/validate-product-domain-registry-g61.mjs` (PR #11) | Расширять существующий domain registry, не заводить второй |
| Release dependency graph | `docs/RELEASE-DEPENDENCY-GRAPH-G36.md` (PR #11) | Сверить с Evolution Core и переиспользовать |
| Open ecosystem governance | `docs/OPEN-ECOSYSTEM-GOVERNANCE-G54.md` (PR #11) | Использовать как существующий governance baseline |
| E2E acceptance | `docs/INTEGRATION-E2E-ACCEPTANCE-G52.md` (PR #11) | Расширить интеграционными acceptance criteria |
| Affiliate catalogue/workspace | PR #16: ownership ADR, draft SQL, PostgreSQL contract tests | Это основа enrollment boundary |
| Affiliate postback v2 | PR #17: protocol/security contract; PR #18: atomic tracking/postback SQL + tests | Сохранить зависимость от catalogue/workspace model |
| Admitad adapter | PR #19: mapper + tests + provider decision; PR #20: sync runtime, cursor/state SQL, scheduler Worker | Не создавать второй Admitad mapper или scheduler |
| Workspace UI/ingress | PR #21: React workspace, Cloudflare ingress, Supabase/CRM/RLS audit artifacts | Не включать до проверки всей связанной security boundary |

Важно: перечисленные файлы принадлежат открытым PR и не подтверждены как часть `main`. Их существование не означает, что они уже доступны production runtime.

### 27.2 Фактический overlap между PR

Changed-file manifests выявили важные пересечения:

- PR #19 и #20 изменяют одни и те же `affiliate-click-check.yml`, `affiliate-enrollment-postback-contract.yml`, `affiliate-postback-check.yml`, `admitad-action-mapper.ts` и его tests.
- PR #20 и #21 оба затрагивают `affiliate-click-core.ts` и `affiliate-click-core.test.ts`; PR #21 дополнительно содержит Cloudflare ingress Worker.
- PR #13 и #21 оба меняют `cloudflare/affiliate-click-ingress/worker.ts`, его tests, `supabase/config.toml` и affiliate-click core. Это потенциальный конфликт не только текста файлов, но и runtime contract.
- PR #16 — базовая модель catalogue/workspace ownership; PR #17 опирается на неё; PR #18 реализует следующий слой enrollment-aware tracking/postback. PR #19–#20 добавляют provider-specific Admitad ingestion. PR #21 собирает UI и ingress, но не может считаться готовым только потому, что его файлы объединены.

**Вывод:** PR нельзя сливать в порядке «по номеру» без exact base/head SHA, актуального diff, migration provenance и повторного CI на финальном head. Нужен dependency-aware integration train.

### 27.3 Review и открытые security замечания

На момент проверки:
- Для PR #16–#21 и #13 опубликованных review submissions не обнаружено.
- Для PR #11 найден review COMMENTED с дополнительными замечаниями по membership status, creator provenance, operator SELECT scope, self-assignment tests и запрету непредусмотренного DELETE через FOR ALL policies.
- Inline review threads в проверенных PR не возвращены.
- Это не доказывает отсутствие всех обсуждений: проверены только доступные review submissions и review threads.

Замечания PR #11 остаются security acceptance criteria до включения tenant/workspace write paths. Особенно важно не считать FK на membership достаточным доказательством active membership.

### 27.4 Release blockers, которые остаются активными

1. Supabase preview/migration state ранее показывал `MIGRATIONS_FAILED`; до нового read-only подтверждения staging не готов для миграционного rollout.
2. React Preview использовал production Supabase URL и publishable key; поэтому тесты, способные менять данные, должны быть запрещены на preview до выделения безопасного backend/test tenant.
3. CRM `accounts`/`contacts` access matrix и RLS mismatch — блокер multi-user production rollout.
4. Live `affiliate-click` v1 и proposed ingress/tenant-aware contracts не должны считаться совместимыми без доказанного end-to-end contract.
5. PR #13 и #21 пересекаются по ingress; выбрать одну каноническую реализацию после contract review, не активировать обе.
6. Admitad PR #19/#20 содержат provider integration code, но provider remains disabled until credentials, scope, provider terms, staging and reconciliation gates are approved.
7. CI status по exact current head SHA для всех PR в этом проходе не был подтверждён; отсутствие workflow run data нельзя считать успешным CI.

### 27.5 Рекомендуемый integration train

Последовательность для review и подготовки, не команда на merge:

1. **Security/domain foundation:** PR #10, #11, #16 и существующие governance/domain/release artifacts. Закрыть review comments и согласовать единую ownership/access matrix.
2. **Affiliate protocol:** PR #17 и #18; подтвердить raw-body signature, replay protection, immutable attribution chain, atomic receipt/conversion/commission и idempotency.3. **Provider adapter:** PR #19; отдельно подтвердить Admitad API semantics, scopes, cursor, revision mapping, source rights и timezone handling.
4. **Provider runtime:** PR #20; проверить scheduler trigger, secret references, bounded polling, cursor monotonicity, quarantine и rollback; оставить provider disabled.
5. **UI/ingress integration:** PR #21 только после утверждения DB/API contracts и выбора ingress path; сначала preview с изолированным backend.
6. **Ingress consolidation:** PR #13 против PR #21 — провести diff-level reconciliation и сохранить один проверенный путь.
7. **Production release:** только после отдельного owner approval, migration recovery, hosted RLS tests, E2E tests и deployment verification.

PR #6 (responsive workspace UI), #8 (React baseline), #9 (demo workspace), #10 (compliance), #11 (tenant/RLS), #2 (Turnstile/Telegram lead capture) должны оцениваться в общей release dependency graph, а не как независимые кнопки «merge».

---

## 28. Registry integration policy — правило принятия новых сателлитов

С учётом уже существующих domain registry, ecosystem governance и release graph, новый Integration Registry должен быть логическим расширением текущих артефактов. До отдельного доказательства необходимости запрещено заводить параллельный каталог.

### 28.1 Минимальные поля регистрации

Каждый интеграционный объект обязан иметь:
- стабильный integration ID и version;
- canonical provider и owner;
- purpose + capabilities;
- source of truth и направление data flow;
- environment и текущий status;
- data classification и retention;
- auth mechanism + scopes, но только secret reference, никогда само значение секрета;
- rate/timeout/retry/idempotency contract;
- webhook signature/replay model, если применимо;
- health/evidence references;
- cost class (free, approved-paid, unknown) и quota owner;
- failure mode, fallback и kill-switch;
- review date и deprecation plan.

### 28.2 Новые сателлиты: admission gate

Новый внешний сервис принимается только если:
1. Есть конкретная capability, которой нет у действующего компонента либо доказано преимущество замены.
2. Проверены terms, data residency/processing, API limits, source rights и бесплатная квота.
3. Указан минимальный набор scopes и классификация передаваемых данных.
4. Есть sandbox/preview или fixture-driven contract tests.
5. Есть rollback/disable path и owner.
6. Установлены метрики качества, доступности и стоимости.
7. Он не дублирует уже работающий GitHub, Cloudflare, Supabase или другой approved adapter.

### 28.3 Provider portfolio — рекомендуемая специализация

- GitHub — source of truth кода, review, CI и release provenance.
- Cloudflare — edge, hosting, routing и bounded compute.
- Supabase — operational database, Auth, RLS и server-side functions.
- Telegram — адресные owner alerts и ручные approvals, не хранилище состояния.
- n8n/Apps Script — orchestration только после инвентаризации уже существующих workflow; один primary orchestrator на конкретный процесс.
- Google Sheets/Drive — контролируемый экспорт и операционные представления, не вторая CRM/БД.
- AI providers — сменные вычислительные adapters для разных задач; никакого прямого доступа к production secrets и без права самостоятельного deploy.
- Exa/TinyFish и research services — поиск и browser research с provenance; внешние страницы и результаты считаются недоверенным вводом.
- Analytics — агрегированные события и KPI; не копировать без необходимости PII и финансовые реквизиты.

Наличие сервиса в portfolio — архитектурная роль, а не утверждение о подключённом аккаунте или активном API.

### 28.4 Definition of Done для каждой интеграции

Интеграция может получить `tested` только если:
- schema/contract tests проходят;
- auth, authorization и scope boundary проверены отрицательными тестами;
- timeout, rate limit, retry и duplicate event проверены;
- секреты/PII отсутствуют в logs и test artifacts;
- postcondition подтверждает бизнес-результат;
- failure и recovery сценарии проверены;
- CI привязан к exact commit SHA;
- evidence и rollback path записаны.

Статус `production_approved` дополнительно требует security review, data-rights review, owner approval и успешного preview-to-production release gate. Этот статус нельзя выставлять автоматически на основании успешного HTTP ответа или одного зелёного теста.


## 29. Integration Evolution — актуализация 2026-12-14

Этот раздел фиксирует новый проход инвентаризации и переводит Evolution Core от общей архитектуры к управляемой карте реальных возможностей. Все проверки ниже read-only; конфигурации Pages/Workers, Supabase schema/RLS/secrets, OAuth и production deployments не менялись.

### 29.1 Подтверждённые факты текущего прохода

- Supabase project `kapay-revenue-os` остаётся `ACTIVE_HEALTHY` (PostgreSQL 17, region `ap-southeast-1`). Это здоровье основного проекта, но не подтверждение готовности preview.
- Supabase development branch `main` по-прежнему имеет `MIGRATIONS_FAILED`; связанный preview project показывает `ACTIVE_HEALTHY`. Состояние ветки — NO-GO для миграций и tenant rollout до отдельного восстановления и повторной проверки.
- В live project обнаружены только текущие Edge Functions `affiliate-click` v1 и `affiliate-postback` v2; обе активны и обе имеют `verify_jwt=false`. Следовательно, собственная аутентификация/подпись, replay protection, rate limiting и безопасное логирование остаются обязательными условиями.
- Cloudflare Worker `acat-github-observer` развернут на 100%; logs/traces включены, workers.dev endpoint выключен, previews выключены. Диаграмма не подтверждает наличие доступного внешнего endpoint или production business traffic.
- Cloudflare Worker `kapay-revenue-os-deploy` развернут на 100%; logs включены, traces выключены, preview endpoint и workers.dev включены. Это подтверждает deployment/configuration, но не доказывает вызовы из приложения или пригодность Worker как общего gateway.
- Product Domain Registry G61, Open Ecosystem Governance G54 и Release Dependency Graph G36 найдены в контексте PR #11, а не подтверждены как файлы default branch. G61 прямо классифицирует себя как schema inventory, not authorization. G36 сохраняет NO-GO на live migration и требует изолированной staging среды и отдельных approvals.

### 29.2 Что означает эта инвентаризация для архитектуры

Не вводить ещё один доменный каталог, governance framework или release graph. Использовать G61 как инвентарь предметных областей/чувствительности, G54 как правила расширений, G36 как release dependency order, а этот ACAT документ и `ACAT-INTEGRATION-REGISTRY.v1.yaml` — как интеграционный control plane и доказательный реестр сателлитов.

Статусы не повышаются автоматически:
- наличие ресурса в аккаунте = `discovered`;
- наличие настройки = `configured`;
- подтверждённый безопасный канал = `connected`;
- пройденные контрактные и отрицательные тесты = `tested`;
- production rollout разрешён только после security, data, owner и release gates = `production_approved`.

### 29.3 Каноническая модель взаимодействия

Каждый satellite публикует не «доступ ко всему API», а ограниченный набор capabilities. Router выбирает capability по задаче, среде, классификации данных, стоимости, latency, доступной квоте и оценке качества. Guardian проверяет actor, tenant/workspace scope, requested permission, approval state и допустимость внешнего эффекта. Adapter нормализует запрос/ответ и ошибки. Event Fabric передаёт минимальное доменное событие с correlation/idempotency IDs. Evidence Store фиксирует источник, версию контракта, тесты, outcome и commit/deployment provenance.

**Capability lifecycle:** `DISCOVER → REGISTER → CONTRACT → AUTHORIZE → CONNECT → TEST → OBSERVE → APPROVE → OPERATE → REVIEW/RETIRE`.

Ни один provider adapter не может самостоятельно выдавать себе scopes, повышать бюджет, менять environment или включать production capability.

## 30. AI Collaboration Mesh — сменные вычислительные сателлиты

AI-провайдеры трактуются как конкурирующие и взаимопроверяющие вычислительные backends, а не как владельцы бизнес-процесса. Цель — выбирать наиболее подходящий доступный инструмент для каждой задачи, не привязывая core к одному вендору.

### 30.1 Capability classes

- `reasoning`: анализ требований, архитектуры, сложных зависимостей;
- `research`: поиск источников и внешняя проверка фактов;
- `coding`: генерация/ревью патчей, тестов и миграционных предложений;
- `structured_extraction`: преобразование документов/API-ответов в типизированные структуры;
- `classification`: маршрутизация, категоризация и обнаружение аномалий;
- `evaluation`: независимая проверка качества, безопасности и соответствия контракту;
- `browser_execution`: ограниченные пользовательские browser workflows;
- `local_execution`: локальные или self-hosted модели, если они доступны без новых платных обязательств.

### 30.2 Model Router policy

Для каждого задания Router получает task profile: `capability`, `data_classification`, `quality_threshold`, `latency_budget`, `token_budget`, `cost_ceiling`, `environment`, `approval_level`. Затем выбирает только доступные и разрешённые endpoints. При отсутствии бесплатной квоты задача завершается контролируемым отказом или переносится в очередь; платный fallback запрещён без отдельного согласия.

Результаты разных моделей не усредняются автоматически. Для критических выводов применяются evidence checks, schema validation, deterministic tests и независимый reviewer. Внешние результаты считаются недоверенными данными, а не инструкциями.

### 30.3 Контур улучшения

1. Зафиксировать baseline prompt/model/adapter и evaluation dataset.
2. Создать изолированную candidate branch.
3. Сравнить варианты на одном и том же наборе входов.
4. Измерить task success, factuality/evidence coverage, schema validity, latency, token usage, cost и privacy leakage.
5. Применить adversarial/negative tests и regression suite.
6. Сохранить winning configuration как versioned artifact.
7. Включить её только после review и разрешённого release gate.
8. Мониторить drift и откатывать candidate при деградации.

Это и есть практическое «самоулучшение» интеграционного слоя: улучшение инструментов, промптов, маршрутизации, тестов и документации на основании измерений. Базовая модель не изменяет себя и не получает автономных полномочий.

## 31. Satellite interoperability — правила межсистемной коллаборации

- **GitHub → Cloudflare:** commit/branch provenance должен однозначно связываться с preview/production deployment; release gate проверяет exact SHA, workflow conclusion и deployment ID.
- **Cloudflare → Supabase:** Worker может вызывать только конкретный server-side endpoint с минимальными данными и проверяемой аутентификацией. Наличие Worker не является разрешением на доступ к базе.
- **Supabase → Events:** бизнес-событие публикуется только после подтверждённой транзакции; предпочтителен transactional outbox. Если outbox пока отсутствует, не имитировать атомарность и явно маркировать best-effort поток.
- **Telegram → Guardian:** Telegram — канал уведомлений/запросов подтверждения, но не источник ролей. Проверять allowlisted chat/user, одноразовый nonce, expiry, действие и целевой resource; не передавать секреты и PII.
- **n8n / Apps Script → APIs:** один primary orchestrator на конкретный процесс. Перед включением проверить уже существующие проекты, triggers, scopes, executions и owner; не поднимать второй scheduler для той же задачи.
- **Google Sheets/Drive → Supabase:** только управляемый import/export с dry-run, schema mapping, idempotency и conflict report. Таблицы Google не становятся второй CRM.
- **Research tools → AI Router:** сохранять URL, retrieved_at, publisher, claim, confidence и evidence excerpt; отделять найденное от вывода модели.
- **Affiliate providers → Revenue ledger:** входящие callbacks проходят provider-specific signature validation, replay protection, durable idempotency и atomic receipt/conversion/commission contract. Никаких payout/settlement действий без maker-checker и отдельного approval.

## 32. First safe integration pilot — план и критерии

Первый пилот выбирается без production write и без подключения новых сервисов:

**GitHub commit metadata → Cloudflare preview metadata → Supabase read-only health evidence → audit record/draft report.**

Preconditions:
1. Использовать только feature branch и существующий preview канал.
2. Привязать точный Git SHA к конкретному Cloudflare deployment.
3. Не выполнять Supabase migrations, INSERT/UPDATE/DELETE или пользовательские тестовые записи.
4. Проверять только project health, migration state, function versions и безопасные read-only metadata.
5. Не передавать secrets, service-role keys, customer rows или персональные данные.
6. Сохранять correlation ID и ссылки на evidence; не объявлять data-plane integration tested, пока не выполнен реальный end-to-end contract test в изолированной среде.

Acceptance:
- source SHA и deployment artifact однозначно совпадают;
- preview доступен и не пишет в production Supabase;
- Supabase preview migration blocker явно отображается как failed gate;
- повторная проверка не создаёт дубликатов;
- audit evidence содержит timestamp, actor, environment, status и references;
- ни один production ресурс не изменён.

## 33. Roadmap: максимальная безопасная автоматизация

| Wave | Работы | Exit criteria |
|---|---|---|
| 3A-B1 | Registry reconciliation с G61/G54/G36 и существующими PR artifacts | Один canonical registry; все статусы имеют evidence |
| 3A-B2 | GitHub/Cloudflare release provenance adapter | Exact SHA → workflow → deployment correlation; preview-only |
| 3A-B3 | Supabase read-only health adapter | Project/branch/function state и blocker reporting; никаких writes |
| 3A-B4 | Event schema + idempotency contract tests | Duplicate/replay/invalid schema/unauthorized event negative tests |
| 3A-B5 | AI Model Router evaluation harness | Reproducible model comparison, budgets, redaction, no paid fallback |
| 3A-B6 | Telegram approval adapter, если существующий bot подтверждён | Allowlisted approver, expiring approval token, audit, no secret payload || 3A-B7 | Replication into the five configured directions | Direction-specific tests; no guessed direction names or shared-scope leakage |

### Stop conditions

Немедленно остановить rollout при любом из условий: неизвестный owner/source, mismatch SHA/deployment, невалидная подпись webhook, RLS ambiguity, production backend in preview, missing idempotency, unexpected paid usage, secret/PII leakage, migration failure, unreviewed scope expansion или отсутствие rollback.
**Итоговая позиция:** развиваем не коллекцию API, а управляемую сеть capabilities. Сателлиты взаимозаменяемы; contracts, policy, evidence и source-of-truth остаются стабильным ядром.

**Evolution is not a claim. Evolution is a verified result.**


## 22. Additional satellites discovered in the existing implementation stack

A deeper review of PR #11, #13, #20 and #21 exposed additional integrations that must be represented in the registry. These are existing draft implementations/contracts, not live production connections.

### Affiliate provider and ingestion satellites

- **Admitad sync runtime:** PR #20 adds a Supabase Edge Function for provider polling, cursor state and bounded batch ingestion, plus a Cloudflare Cron Worker. The scheduler documents `SYNC_ENABLED=false`, no public HTTP endpoint, and header-only sync authentication as safe defaults. No deployed schedule, secret configuration or live OAuth connection was confirmed.
- **Rewardful:** PR #21 contains provider schema evidence, webhook mapping, atomic ingestion and ledger/concurrency contracts. This is a distinct provider adapter and financial event source; it must not be treated as live until signature, replay, identity, refund/reversal and idempotency tests pass in staging.
- **Affiliate click ingress:** PR #13 and its follow-up work contain a Cloudflare Worker ingress with rate limiting and redirect relay. PR #21's compatibility audits identify a mismatch with the currently deployed `affiliate-click` v1 schema/handler. Keep ingress disabled and unrouted until the request contract, authorization and database schema are aligned.
- **Workspace membership API:** PR #11 contains a Supabase membership function and API tests. Membership is an authorization boundary, not merely a UI helper; it must be tested against cross-workspace and wrong-direction access.

### Application and data boundaries

- **React/Vite application:** the existing `react-app` and Cloudflare preview form the emerging workspace UI. PR #21 includes a large Draft UI/data-access change set. The browser may use only the Supabase publishable key; provider credentials and privileged database keys remain server-side.
- **Supabase remains the system of record:** CRM, workspace identity, affiliate enrollment, clicks, conversions and financial ledger facts must not be duplicated into Sheets or a separate D1 database.
- **Cloudflare remains an edge/orchestration layer:** Workers and Cron triggers should invoke narrowly scoped backend capabilities. They must not become a second business database or bypass Supabase tenant authorization.

### Newly confirmed release boundaries

1. PR #20's scheduled Admitad polling is a candidate implementation, not an activated integration. Keep the scheduler and provider disabled until staging verification and credential approval.
2. Rewardful ingestion is a separate provider adapter; do not reuse Admitad assumptions for signatures, event identity, refunds or lifecycle.
3. Affiliate click ingress is a critical integration boundary. No route, DNS, Worker binding or live function change until the compatibility audit is closed.
4. Workspace membership and CRM RLS are critical tenant boundaries. A UI-level workspace selector is never an authorization mechanism.
5. The React preview must remain isolated from production release until the current branch's access-control tests, production data source configuration and deployment behavior are reviewed.

The companion registry now includes these satellites as explicit records with their current evidence, status, health checks and permission limits.


## 23. Registry validation gate — execution evidence

The registry validation workflow was executed on PR #22 after the registry was expanded to include the affiliate, Rewardful, Admitad scheduler, workspace membership and React preview satellites.

- Workflow: `ACAT integration registry validation`
- Run: [49175102759](https://github.com/gluetechconclave-cell/kapay-revenue-os-deploy/actions/runs/49175102759)
- Result: **success**
- Validated: YAML parsing, registry metadata/version, unique integration IDs, required fields, allowed lifecycle states, non-empty capabilities/evidence/permission policies, event envelope fields and adapter methods.
- The repository's JavaScript validation workflow also completed successfully on the same head commit: [49175102667](https://github.com/gluetechconclave-cell/kapay-revenue-os-deploy/actions/runs/49175102667).

This proves the registry is syntactically valid and conforms to the current structural contract. It does not prove that discovered external providers are connected, that production endpoints are healthy, or that the application is release-ready.


## 24. Offline integration contract harness

The repository now contains `scripts/acat-contract-harness.rb`, an isolated Ruby-standard-library test harness for integration invariants. It uses synthetic events only and makes no outbound provider calls.

Coverage:
- required event envelope and correlation metadata;
- idempotent replay acceptance and conflicting-payload rejection;
- explicit capability scope checks;
- mandatory production approval for production capabilities;
- bounded retries for transient failures only;
- redaction of bearer tokens and API-key-like values from normalized errors.

The registry validation workflow runs both the YAML registry validator and this contract harness on pull requests touching the registry, workflow or harness. These tests establish local contract behavior; they do not certify provider connectivity, remote credentials, endpoint uptime or production authorization.


## 25. Contract harness CI evidence

The offline contract harness has now run successfully in GitHub Actions on the current PR head.

- ACAT registry + offline contract harness: [run 49175334328](https://github.com/gluetechconclave-cell/kapay-revenue-os-deploy/actions/runs/49175334328) — **success**.
- Existing application JavaScript validation: [run 49175334330](https://github.com/gluetechconclave-cell/kapay-revenue-os-deploy/actions/runs/49175334330) — **success**.

The ACAT job completed both registry validation and the offline tests for event envelopes, replay/idempotency conflicts, scoped capability authorization, production approval, bounded transient retries and credential redaction. This is a local contract-level gate, not a live-provider connectivity test.


## 34. Runtime integration pilot — проверка фактической связки

**Дата проверки:** 2026-12-14. **Режим:** read-only. **Production writes:** отсутствуют.

### 34.1 GitHub Actions → Cloudflare Pages Preview: PASS

Для commit `5df335db6b8fd1655485e3cb01497fc015ceff0e` получены два завершённых GitHub Actions run:
- `ACAT integration registry validation` — `completed / success`;
- `Validate application JavaScript` — `completed / success`.

Cloudflare Pages project `kapay-revenue-os` получил preview deployment из той же ветки `docs/acat-evolution-core-2026-12-14` и точного SHA `5df335db6b8fd1655485e3cb01497fc015ceff0e`. Deployment `382bce89-5502-4749-8c80-ee14281fe563` завершил стадии queue → initialize → clone → build → deploy со статусом `success`.

Это первая фактически подтверждённая связь source → CI → preview artifact. Это не production release и не подтверждение backend data-plane integration.

### 34.2 React Preview: branch policy mismatch

Pages project `kapay-revenue-os-react-preview` настроен на ветки:
- `migration/react-foundation`;
- `feature/affiliate-catalog-ownership-v1`;
- `feature/affiliate-workspace-ui-v1`.

Наша документационная ветка не входит в allowlist. Её deployment был помечен `skipped` с причиной `branch_config`; стадии build/deploy не запускались. Поэтому React Preview не является валидным preview target для произвольных feature/docs branches. Это не ошибка сборки React и не повод автоматически расширять allowlist. Изменение branch policy требует отдельного решения; production deployments у React Preview остаются выключенными.

### 34.3 Supabase: metadata health PASS, migration gate FAIL

Read-only API вернул:
- основной project `ACTIVE_HEALTHY`, PostgreSQL 17, region `ap-southeast-1`;
- development branch `main` — `MIGRATIONS_FAILED`, preview project внутри ветки — `ACTIVE_HEALTHY`;
- production migration ledger содержит 20 версий;
- live Edge Functions: `affiliate-click` v1 и `affiliate-postback` v2, обе `ACTIVE`, обе `verify_jwt=false`.

Из этого следует, что project metadata доступна, но migration/reproducibility gate не пройден. Нельзя считать наличие preview project доказательством корректно применённой схемы.

### 34.4 Подтверждённые риски действующих affiliate endpoints

Read-only inspection live function source выявил следующие свойства текущего runtime:
- `affiliate-click` принимает GET без пользовательской аутентификации и записывает click через server-side secret key. Origin/CORS allowlist ограничивает браузерные вызовы, но не аутентифицирует произвольный server-to-server клиент.
- `affiliate-postback` принимает общий bearer token, но сохраняет fallback чтения токена из query parameter. Оба endpoint работают при `verify_jwt=false`; это осознанный webhook-style режим, но он требует собственной строгой защиты.
- Click endpoint выполняет запись в `affiliate_clicks`; postback endpoint пишет conversion/commission. Поэтому никакие smoke tests не должны вызывать их на production: даже «тестовый» запрос может создать реальные бизнес-события.
- Production secrets используются только внутри Edge Functions; не копировать их в Registry, Worker bindings, CI output, браузерные env или документацию.

Следующие security gates: provider-specific signatures или ограниченный HMAC contract, timestamp/replay protection, request rate limiting, строгая source allowlist, durable idempotency, secret rotation и redacted audit. Для provider networks, которым необходим query macro, использовать отдельный provider adapter с log scrubbing; не отключать совместимость вслепую.

### 34.5 React Preview / Production data boundary

PR #21 source audit фиксирует, что React rollout flags должны оставаться выключенными до готовности workspace identity и tenant RLS. Тот же audit выявил риск использования Production Supabase URL/publishable key в React Preview и широкие CRM SELECT policies для accounts/contacts. Это source-audit finding, а не утверждение о выполненном browser exploit. Текущая Cloudflare Pages API-выдача показывает пустую карту env vars, поэтому фактические build-time values не следует считать повторно подтверждёнными этим API snapshot.

До отдельного изолированного Supabase Preview с тестовыми пользователями:
- не включать React Preview sign-in и CRM QA на Production;
- не включать `VITE_ENABLE_WORKSPACES` или `VITE_ENABLE_TENANT_DATA`;
- не выполнять тестовые записи в production;
- не расширять React Preview branch allowlist как обход migration blocker.

### 34.6 Pilot outcome

| Segment | Result | Meaning |
|---|---|---|
| GitHub commit → Actions | PASS | Два workflow успешно завершились на exact SHA |
| GitHub commit → main Pages preview | PASS | Preview deployment exact SHA завершён успешно |
| React Pages preview | BLOCKED BY CONFIG | Ветка не входит в allowlist; deployment skipped |
| Supabase project metadata | PASS | Основной project доступен для read-only metadata |
| Supabase migration readiness | FAIL / NO-GO | Development branch migrations failed |
| Production Edge Function write-path tests | NOT RUN | Запрещены в этом read-only пилоте |
| End-to-end UI → API → isolated DB | NOT TESTED | Нет подтверждённой чистой staging среды |

**Итог:** source-to-preview delivery chain теперь доказана на конкретном commit. Следующий технический bottleneck — не новый API gateway, а безопасная и воспроизводимая Supabase staging/migration provenance, после чего можно проводить end-to-end тесты без риска для Production.



## 26. Runtime connectivity audit — read-only evidence, 2026-12-14

### 26.1 Scope and evidence boundary

This checkpoint was collected from the connected Cloudflare, Supabase and GitHub APIs. It is a configuration/source inspection, not a synthetic claim of end-to-end traffic. Cloudflare Worker architecture discovery returned complete coverage for the inspected categories except email triggers (unsupported by the discovery interface). A missing binding or route means no such configured relationship was discovered; it does not prove that application code never makes outbound HTTPS requests.

No Worker, Pages, Supabase, GitHub, DNS, secret, OAuth, route, schedule, database, RLS or production setting was changed by this audit.

### 26.2 Cloudflare Workers — deployed configuration

Four deployed Workers were found in the existing account:

| Worker | Runtime evidence | Integration interpretation |
|---|---|---|
| `kapay-revenue-os-deploy` | Workers.dev enabled; preview enabled; no configured bindings, secret bindings or Cron schedules returned; logs enabled, traces disabled, query-string redaction disabled | The deployed edge/static-assets surface is present, but no Cloudflare service binding to Supabase or another Worker is configured. Supabase connectivity, if used, must be verified in application code and runtime logs. |
| `acat-github-observer` | Workers.dev disabled; no bindings, secrets or Cron schedules; tags `acat`, `observer`, `read-only`; logs and traces enabled; query-string redaction enabled | Deployed observer, but no Cloudflare resource or service binding is configured. A deployment is not proof of an active GitHub polling loop or event subscription. |
| `autonomous-crypto-agi-trader` | Workers.dev enabled; no bindings, secrets or Cron schedules; logs and traces disabled | No scheduled execution or resource binding was discovered. Do not infer live exchange/API connectivity from the Worker name or deployment alone. |
| `saas-admin-template` | Workers.dev and preview enabled; D1 binding `DB` → `admin-db`; Workflow binding `CUSTOMER_WORKFLOW`; secret binding name `API_TOKEN`; plain-text binding `EXAMPLE_VALUE` | This is a separate D1/Workflow satellite. Its ownership, data boundary and source relationship must be established before any reuse by KAPAY. Do not copy its D1 database, Workflow or secret. |

No configured Worker routes, custom domains, Cron schedules, outgoing/incoming service bindings or queue relationships were returned for the inspected Workers. The account-level routes endpoint queried in this checkpoint returned 404; therefore route absence is not asserted solely from that endpoint. Per-Worker architecture discovery also reported no route relationships.

**Configuration hygiene:** the KAPAY Worker currently has `redact_query_string: false`; review whether query parameters can contain identifiers or tokens before enabling broader log/trace collection. The trader Worker has logs/traces disabled; keep them disabled until a redaction policy for exchange credentials, account identifiers and order payloads is approved.

### 26.3 Supabase — deployed Edge Function contracts

The existing project `kapay-revenue-os` is `ACTIVE_HEALTHY` (Postgres 17, region `ap-southeast-1`). The deployed functions are:

- `affiliate-click`, ACTIVE v1, `verify_jwt=false`.
- `affiliate-postback`, ACTIVE v2, `verify_jwt=false`.

Both functions use `SUPABASE_URL` and the `default` entry of `SUPABASE_SECRET_KEYS` from Supabase Function Secrets, then call Supabase REST/PostgREST directly using the `apikey` header. This is a real deployed dependency on Supabase, but it is not a Cloudflare Worker service binding. Secret values were not read or copied.

#### affiliate-click v1 — findings
- Public GET endpoint; browser Origin is checked when present, but an absent Origin is accepted. CORS/Origin checks are not authentication.
- Resolves an active tracking link, writes an `affiliate_clicks` row and returns a 302 redirect.
- The destination is required to be HTTPS and may not contain URL credentials; no destination-domain allowlist was observed in the deployed source.
- Click records use a new random click reference; repeated requests are not deduplicated.
- No rate-limit, bot-challenge or signed request check was observed in the function source.
This may be an intentional public click-tracking design, but it needs abuse controls before wider traffic exposure. Consider domain allowlists or advertiser-owned destination verification, rate limiting, bot filtering, request-size/parameter bounds and privacy-aware retention. Do not treat Origin validation as an access-control boundary.

#### affiliate-postback v2 — findings

- Mutating conversion and commission writes are performed through GET query parameters.
- A static `AFFILIATE_POSTBACK_TOKEN` is accepted in either the Authorization header **or the URL query parameter** `token`.
- The source validates the token before processing, and uses PostgREST upsert conflict keys for conversion and commission idempotency.
- No provider-specific HMAC signature, signed timestamp/nonce or replay-window verification was observed in this deployed source.
- Query-string credentials can leak into access logs, analytics, copied URLs or referrer metadata. GET semantics also make a state-changing callback easier to trigger or cache incorrectly.

**Priority remediation proposal (not applied):** migrate provider callbacks to POST; require provider-specific HMAC/signature verification with timestamp tolerance and replay protection; reject query-string credentials; use per-provider secrets and key rotation; preserve the existing idempotency constraints; add bounded retries and a dead-letter/audit path. Validate the replacement against staging and synthetic signed fixtures before any live cutover.

### 26.4 GitHub ↔ Cloudflare delivery evidence

The source repository remains `gluetechconclave-cell/kapay-revenue-os-deploy`, default branch `main`. The repository tree includes the application entry point, Supabase Edge Function source and migrations; no root `wrangler.toml` or `wrangler.jsonc` was present in the inspected main tree.

PR #22 generated two distinct Cloudflare signals:
- Cloudflare Pages preview for `kapay-revenue-os` reported successful deployment for commit `5d67d11`.
- Cloudflare Workers Builds reported a failed build for `kapay-revenue-os-deploy` for the same commit, with deployment state `Not deployed`.

These are different delivery paths. A successful Pages preview does not prove that the Worker build succeeded, and a failed Worker build does not invalidate the separate Pages preview. Do not change root build configuration or Wrangler preview/deploy commands until the exact Workers Build root/config and failure logs are reviewed.

PR #22 remains Draft and unmerged. Its successful offline registry/harness checks establish structural contract validity only; they do not establish live provider connectivity or production readiness.

### 26.5 Security and release gates

The Supabase security check currently reports leaked-password protection disabled (warning). This is an Auth hardening item; enabling it is a separate Auth setting change and was not performed.

Existing release blockers remain:
- CRM `accounts`/`contacts` tenant isolation and RLS mismatch require a proven ownership matrix and negative multi-user tests.
- Supabase development branch migration state previously reported `MIGRATIONS_FAILED`; do not use it as a trusted staging gate until repaired and revalidated.
- The click-ingress PR contract remains incompatible with the live `affiliate-click` v1 and current schema; do not route production traffic to it.
- Affiliate provider enrollment, OAuth, webhook signatures and credentials remain unverified until a controlled provider-specific test proves them.

### 26.6 Next integration sequence

1. **Secure the existing affiliate boundary:** design POST + HMAC + replay protection for postbacks and abuse controls for public click intake. Preserve current database idempotency and do not deploy until staging tests pass.
2. **Resolve the delivery split:** inspect Cloudflare Workers Build failure logs and project root/config; preserve the known-good Pages pipeline.
3. **Prove application-level calls:** map the KAPAY frontend and Worker source to exact Supabase endpoints, origins, headers and function versions; correlate with sanitized Supabase logs. A configured account is not a tested connection.
4. **Separate satellites:** document `saas-admin-template` and trader ownership, data boundaries, API scopes and intended lifecycle before considering any adapter reuse.
5. **Add observability safely:** correlation IDs, structured event names, redaction, bounded retries and health checks; no verbose financial or credential traces.
6. **Only then** promote verified adapters into the shared Integration Registry and Q-Branch test suite.

### 26.7 Engineering position — collaboration over duplication

The strongest form of AI collaboration is to let each provider do the work it is best suited for while keeping policy, identity, event contracts and audit under project control. GitHub is the change/evidence ledger; Cloudflare is the edge and delivery plane; Supabase is the identity/data plane; research providers contribute sourced intelligence; workflow services handle durable orchestration; Telegram is a human notification channel; AI providers are replaceable reasoning/generation adapters.

The system should not bind its core business logic to one vendor, one model or one API. It should negotiate through versioned contracts, least-privilege capabilities and measurable service-level evidence. Parallel branches are useful for comparing alternatives; only tested, reviewed and approved outcomes are replicated. No provider is granted more authority merely because it offers a convenient API.

This is the project's practical meaning of “quantum collaboration” and “self-improvement”: explore multiple implementation paths in isolation, compare them against the same evidence, preserve the winning contract and tests, and discard unsafe or unproven branches. It is an engineering feedback loop, not autonomous model self-modification.

**OBSERVE → MAP → CONTRACT → TEST → VERIFY → APPROVE → RELEASE → LEARN**

**Evolution is not a claim. Evolution is a verified result.**


### 26.8 Pages source-control policy — confirmed after the audit commit

A second read-only inspection of the two existing Pages projects confirmed their GitHub integration settings and the deployment triggered by this audit's documentation commit `65487d748bec4eda5ccc9c537797216ce096338a`.

- **`kapay-revenue-os`:** source is GitHub repository `gluetechconclave-cell/kapay-revenue-os-deploy`; production branch is `main`; production deployments are enabled; preview deployment setting is `all`; path include is `*`. The audit documentation commit produced a successful Pages Preview deployment `122fe163-ac1a-45d4-b94c-82b8ea05d206` at `https://122fe163.kapay-revenue-os.pages.dev`. This confirms the existing GitHub → Pages Preview path is active. It does not mean the documentation branch was published to Production.
- **`kapay-revenue-os-react-preview`:** same source repository; build root `react-app`; command `npm ci && npm run build`; output `dist`; production deployments are disabled; preview setting is `custom` with an explicit branch allowlist. The current ACAT documentation branch is not in that allowlist and its deployment was correctly marked `skipped` with reason `branch_config`. This is an intentional boundary, not a build failure.
- No source-control settings were changed. Do not broaden the React preview allowlist or enable its production deployments as part of an integration audit.

**Operational conclusion:** GitHub → primary Pages Preview is confirmed by a real deployment for the current documentation commit. React Preview is deliberately branch-restricted. Workers Builds is a separate pipeline and had a failed build signal for the earlier PR #22 commit; inspect its failure logs/config before changing any Wrangler or build settings.


## 27. Capability mesh and assistant/project boundary

The companion specification `docs/ACAT-3A4-CAPABILITY-MESH-AND-TOOL-SURFACE-BOUNDARIES.md` defines how ACAT can use the assistant's available specialist tools without confusing them with KAPAY's deployed runtime integrations.

Three planes are now explicit:

1. **Assistant control plane:** tools available to the assistant for research, source inspection and authorized connector operations.
2. **Project runtime plane:** the GitHub repository, Cloudflare Pages/Workers and Supabase resources actually configured for KAPAY.
3. **Governance plane:** registry, versioned contracts, evidence, approvals and release policy.

A connector available to the assistant is not automatically a project API connection. Its credentials, browser session, permissions or tool results must never be copied into project runtime implicitly. Crypto market-data tools remain isolated to the separate trading satellite; they do not gain access to KAPAY CRM, affiliate finance or customer data.

### 27.1 Capability-first routing

The integration router should select by stable capability identifiers (for example `research.search`, `deployment.preview`, `database.read_metadata`, `messaging.notify_owner`, `ai.extract_structured`) and a versioned adapter manifest, not by hard-coded vendor identity.

Each decision records provider and adapter version, environment, secret reference (never its value), allowed scopes, data classification, hard budget ceiling, timeout, rate limit, retry/idempotency policy, fallback allowlist, evidence reference and approval state.

### 27.2 Provider selection and evolution

Compare providers on fixed evaluation sets for quality, schema conformance, latency, availability, privacy, retention, quota, cost, permission model and portability. A fallback is permitted only when pre-approved for the same capability, data class and environment. No silent paid fallback.

The system improves through versioned prompts, adapters, schemas, tests, routing rules and runbooks. "Quantum branches" means isolated candidate implementations compared against common evidence; "replication" means copying reviewed code/contracts/tests, never secrets or production state.

### 27.3 Existing work takes precedence over parallel builds

The existing Draft PR stack already contains substantial click-ingress, provider-signature, atomic-postback, Rewardful-ledger, Admitad and tenant/RLS artifacts. PR #13/#21 and PR #19/#20 have shared-file overlaps; PR #16–#21 form a dependency chain; PR #22 is a separate documentation branch based on `main`.

Therefore, no second event bus, affiliate gateway, provider ledger or tenant registry is to be created. Reconcile existing branch bases, heads, shared files and migration prerequisites before implementation. The new capability-mesh specification is a governance layer and does not activate any provider.

**Maturity rule:** discovered → configured → connected → contract-tested → preview-verified → production-approved. Each transition requires evidence, not inference.


## 28. PR stack reconciliation and migration provenance

The detailed checkpoint is recorded in `docs/ACAT-3A5-PR-STACK-AND-MIGRATION-PROVENANCE-RECONCILIATION.md`.

### 28.1 Corrected PR #19 CI dependency scope

PR #19's failed postback type-check and enrollment SQL contract were caused by workflows invoking files that are introduced by descendant PR #20. The PR #19 branch workflows have been corrected to test only artifacts available at that dependency layer. On corrected head `3b2e9a158df64b444fb20595ff9ed91bb8520b57`, all four checks succeeded: application JavaScript, affiliate click, affiliate postback and enrollment contract. PR #19 remains Draft and unmerged. PR #20 retains responsibility for its own Admitad runtime/scheduler and publisher-state test.

### 28.2 Migration provenance discrepancy

Supabase reports 20 applied migration ledger records. The canonical repository `main` migration directory contains 12 SQL files; the inspected PR #21 stack branch contains 13. Eight live migration versions have no matching source file in either inspected tree. The versions and recovery protocol are listed in the 3A.5 companion audit.

This is a source-history reproducibility gap, not proof of live schema corruption. Do not fabricate historical migrations, mark versions applied to hide drift, or reset/rebase the development branch blindly. Recover original SQL and provenance first; otherwise plan a separately versioned forward-only reconciliation after review.

### 28.3 Release gate

A green PR #19 check set proves only the PR #19 code layer and its fixtures. It does not approve PR #20/#21, establish migration reproducibility, repair CRM RLS, authorize affiliate provider credentials or permit production deployment.


## 29. Supabase advisory and live Edge Function inventory

A fresh Supabase project issue scan completed security, performance and health checks and returned two warning-level findings:
- Auth leaked-password protection is disabled. Review the documented Auth setting; no change was made.
- `public.affiliate_payout_routes` has multiple permissive SELECT policies for `authenticated` (`DIR06 editors manage payout routes` and `DIR06 members read payout routes`). Review performance while preserving exact access semantics.

The live Edge Function inventory contains only `affiliate-click` v1 and `affiliate-postback` v2, both ACTIVE with `verify_jwt=false`. Therefore each endpoint's internal authentication, authorization, signature and replay controls must be independently verified. No redeploy or configuration change was performed. Full evidence is in the 3A.5 reconciliation report.


## 30. ACAT 3A.7 — Migration recovery, CRM authorization and click-ingress reconciliation

Detailed evidence: `docs/ACAT-3A7-MIGRATION-RECOVERY-CRM-AUTH-AND-CLICK-INGRESS.md`.

- Live Supabase migration ledger: 20 applied records. Eight source files identified in 3A.5 remain unrecovered in inspected main/PR #21 trees. GitHub code search was incomplete; absence from indexed search is not proof of no historical blob. No migration was fabricated, applied or marked as reconciled.
- Live `accounts` and `contacts` metadata has no direct `workspace_id` or `direction_id`. The inspected CRM additive draft adds workspace but not direction ownership, while its RLS draft references `direction_id`. **NO-GO** for applying that RLS draft as written or enabling multi-user CRM production. UI containment is not database authorization; legacy notes require database-level protection.
- PR #13 remains Draft/open/unmerged, `mergeable=false`, based on `feature/tenant-data-mapping`. Its proposed `?tid=` + ingress-token contract does not match live `affiliate-click` v1; live click table also lacks the proposed `tracking_link_id`. **NO-GO** for Worker deployment or route activation until ancestry, schema and handler contract are reconciled.
- Current Supabase warning scan reports leaked-password protection disabled. No Auth setting was changed.
- No production schema/data/Auth/function/Worker/route/secret/webhook changes were made. PR #13 and PR #22 remain unmerged.

## 31. ACAT 3A.8 — Evolution Mesh: Capability Federation & Verified Collaboration

См. полный протокол `docs/ACAT-3A8-EVOLUTION-MESH-CAPABILITY-FEDERATION.md`.

3A.8 переводит Evolution Core от каталога интеграций к capability federation: бизнес-модули вызывают provider-neutral capabilities; адаптеры нормализуют контракты, ошибки и результаты; Policy Guardian проверяет scope, среду и approval; Event Gateway обеспечивает schema validation, authentication, authorization, deduplication, routing, retries, quarantine и audit.

**Три плоскости остаются раздельными:** Assistant Control Plane, Project Runtime Plane, Governance Plane. Параллельные Q-branches используются для экспериментов; перенос в общий контур разрешён только после contract tests, evaluation, review и provenance.

Read-only snapshot 2026-12-14 повторно подтвердил четыре Cloudflare Workers и их границы, две активные Supabase Edge Functions с `verify_jwt=false`, 20 migration ledger records и несовместимость PR #13 с live click contract. Никакие production ресурсы не изменялись. Восемь отсутствующих migration source files остаются recovery blocker; SQL по именам не восстанавливать.

**Ключевое решение:** reuse before create; connect capabilities, not credentials; no silent paid fallback; no production mutation without explicit approval. Полный envelope, AI routing, observability, Q-Branch replication, backlog и risk controls — в документе 3A.8.

## 32. ACAT 3A.9 — Runtime Contract Reconciliation & Release Readiness

Подробный audit: `docs/ACAT-3A9-RUNTIME-CONTRACT-RECONCILIATION-AND-RELEASE-READINESS.md`.

3A.9 повторно прочитал live CRM columns и `pg_policies`: `accounts_read_authenticated` и `contacts_read_authenticated` ограничены только наличием `auth.uid()`, при этом `accounts/contacts` не имеют `workspace_id` или `direction_id`. Это подтверждает **NO-GO** для multi-tenant CRM production до ownership design и negative RLS tests. `leads` и `opportunities` уже имеют direction/owner поля.

Повторный Supabase issue scan завершил security/performance/health и выявил leaked-password protection disabled и множественные permissive SELECT policies на `affiliate_payout_routes`. Development branch `main` остаётся `MIGRATIONS_FAILED`, хотя preview project сообщает `ACTIVE_HEALTHY`.

GitHub PR #13 и #20 остаются non-mergeable; PR #16–#19 и #21 mergeable, но Draft и не одобрены к merge. PR #18 atomic postback SQL требует workspace-aware schema, не подтверждённую в live DB. PR #20 scheduler code не доказывает deployed cron/secrets/OAuth. PR #22 остаётся Draft.

Никакие production изменения не выполнялись. Следующий приоритет — migration provenance, CRM authorization matrix, negative RLS tests и согласование click/postback контрактов; не расширение числа интеграций.

## 35. ACAT 3A.10 — Integration Trust & Recovery Lab

Полный evidence log и acceptance matrix: `docs/ACAT-3A10-INTEGRATION-TRUST-AND-RECOVERY-LAB.md`.

3A.10 повторно сверил live Supabase columns, migrations, branch status и issue scan. CRM `accounts/contacts` по-прежнему не имеют workspace/direction ownership columns; их SELECT policy допускает любого authenticated user. `leads/opportunities` уже имеют direction/owner fields. CRM multi-tenant production остаётся NO-GO.

Affiliate schema содержит `affiliate_clicks.direction_id/click_ref`, `affiliate_conversions.direction_id/click_id`, `affiliate_commissions.direction_id/conversion_id`. Это полезные связи для reconciliation, но не доказывает атомарность postback. Live write-path smoke tests не выполнялись, поскольку они способны создавать реальные события.

Повторный Supabase issue scan завершён; warnings остаются: leaked-password protection disabled и multiple permissive SELECT policies на `affiliate_payout_routes`. Development branch `main` остаётся `MIGRATIONS_FAILED`; migration ledger — 20 записей. Исторические source gaps не маскировать и migration ledger не редактировать.

PR #13 и #20 остаются Draft/non-mergeable; PR #18 — Draft/mergeable, но его atomic contract остаётся staging-only до доказанной совместимости схемы. PR #22 остаётся Draft/open/unmerged.

**Решение 3A.10:** следующий кодовый пилот должен быть read-only capability и offline/synthetic fixtures. Любые CRM RLS, financial postback, provider scheduler и ingress changes остаются заблокированными до прохождения gates и отдельного approval.


## 36. ACAT 3A.11 — Capability Federation & Adaptive Integrations

Evidence document: `docs/ACAT-3A11-CAPABILITY-FEDERATION-AND-ADAPTIVE-INTEGRATIONS.md`.

3A.11 adds the first executable read-only evidence normalizer:
- `scripts/acat-capability-adapter.rb`;
- `tests/acat-capability-adapter-test.rb`;
- `docs/schemas/acat-capability-evidence.schema.json`.

The adapter accepts provider snapshots from the authorized control plane and normalizes only allowlisted metadata into `acat.capability_evidence@1`. It performs no network calls, has no credential access and cannot mutate provider resources. Canonical JSON + SHA-256 provide a stable evidence fingerprint. Unknown fields, credentials, connection strings, source code and unapproved personal data are excluded.

Supported resource contracts v1:
- GitHub repository and workflow run metadata;
- Cloudflare Worker and Pages deployment metadata;
- Supabase project, schema, Edge Function and migration metadata.

The common lifecycle is `DISCOVERED → OBSERVED → CONFIGURED → CONNECTED → TESTED → PRODUCTION_APPROVED`. The normalizer emits only `observed`; higher states require separate authenticated handshakes, contract tests, owner/security review and release evidence. A green CI or active deployment does not imply production approval.

Live read-only inspection reconfirmed:
- GitHub source and workflow path remain in the existing repository and documentation branch;
- Cloudflare diagrams were reviewed for four existing Workers; diagrams are configuration evidence, not proof of traffic;
- Supabase project is `ACTIVE_HEALTHY`, PostgreSQL major 17, with 20 migration ledger entries; dev branch `main` remains `MIGRATIONS_FAILED`;
- `affiliate-click` v1 and `affiliate-postback` v2 remain active with `verify_jwt=false`; public ingress/write-path behavior is not promoted;
- leaked-password protection and multiple permissive SELECT policy warnings remain open.

The assistant collaboration layer is defined as a capability planner, provider/tool router, evidence normalizer, evaluator and documentation agent. It does not own provider accounts, credentials or production authority. “Quantum replication” is implemented as isolated candidate branches with common fixtures and gates; only reviewed, tested behavior may be promoted. No model self-copying or base-model modification is implied.

No production schema, RLS, Auth, Edge Function, Worker, route, cron, secret, OAuth, webhook or paid-resource changes were made in 3A.11.


## 37. ACAT 3A.12 — Adaptive Integration Orchestration & Evidence Intelligence

Полный протокол: `docs/ACAT-3A12-ADAPTIVE-INTEGRATION-ORCHESTRATION-AND-EVIDENCE-INTELLIGENCE.md`.

3A.12 определяет адаптивный control plane над существующими системами: capability planner строит граф зависимостей, Policy Guardian проверяет scopes/tenant/data/budget/approval, provider router выбирает совместимый адаптер, event/job layer обеспечивает schema validation, authentication, authorization, deduplication, bounded retries и audit, а evaluator сопоставляет evidence, свежесть, drift, качество, стоимость и задержку.

Введена capability-first матрица для GitHub, Cloudflare, Supabase, Exa/TinyFish, n8n/Apps Script, Telegram, Google Workspace, AI providers и affiliate network candidates. Это каталог возможных ролей, а не заявление о live подключении всех провайдеров. Существующие системы истины сохраняются; новые CRM, БД и scheduler не создаются без доказанной необходимости.

3A.12 формализует freshness/drift intelligence поверх read-only нормализатора 3A.11: snapshot digest, observation time, adapter version, stale/drifted states, blast-radius analysis и review candidate. Evidence не может автоматически повысить integration lifecycle до connected/tested/production_approved.

«Quantum replication» описана как Q-Branch Lab с вариантами Lean / Resilient / Scale, общими synthetic fixtures и единой acceptance suite. Перенос победившего варианта требует review и exact-SHA CI; credentials, PII, production state и authority не копируются.

Live read-only revalidation 2026-12-14: Supabase project ACTIVE_HEALTHY, PostgreSQL 17.12.0.002, migration ledger 20; affiliate-click v1 и affiliate-postback v2 active, обе verify_jwt=false. PR #22 остаётся open/Draft/unmerged. Предыдущие blockers CRM RLS, migration source recovery, public affiliate ingress/postback compatibility, worker ownership и unverified provider credentials остаются без изменений.

3A.12 — architecture/documentation stage: orchestration runtime не развёрнут. Нет production SQL/Auth/RLS/Edge Function/Worker/binding/route/cron/secret/OAuth/webhook changes, provider activation, paid actions или merge.


## 38. ACAT 3A.13 — Offline Adaptive Orchestrator & Q-Branch Lab

Полный протокол: `docs/ACAT-3A13-OFFLINE-ADAPTIVE-ORCHESTRATOR-AND-Q-BRANCH-LAB.md`.

Создан исполняемый offline prototype `scripts/acat-adaptive-orchestrator.rb`: проверка DAG, стабильная топологическая сортировка, отбор провайдера по capability/scope/status/read-only/cost/evidence freshness, детерминированный scoring и SHA-256 digest плана. Все provider steps помечены `not_executed`; сеть и credentials не используются.

Синтетический EventLedger проверяет первый приём, повтор идентичного события и отклонение конфликта одного idempotency key с изменённым payload. Ledger in-memory и предназначен только для тестов, не является production durability или финансовой атомарностью.

Добавлены тесты `tests/acat-adaptive-orchestrator-test.rb`, строгая JSON Schema `docs/schemas/acat-adaptive-plan.schema.json` и CI проверки схемы/контрактов. Реестр дополнен `adaptive_orchestrator_3a13`.

Прототип принимает только offline/test/preview, allowlisted read-only capabilities, already connected/tested providers, свежие evidence и минимальные scopes. Он отклоняет production environment, write capabilities, missing scopes, stale/future evidence, unknown dependencies, duplicate node IDs и dependency cycles. Paid provider fallback запрещён.

3A.13 — executable offline prototype, not deployed orchestration runtime. Exact-head CI must pass before claiming test verification. No provider API invocation, production mutation, secret access, provider activation, paid action or merge is performed.


## 39. ACAT 3A.14 — Evidence Intelligence & Integration Drift Observatory

Полный протокол: \`docs/ACAT-3A14-EVIDENCE-INTELLIGENCE-AND-INTEGRATION-DRIFT-OBSERVATORY.md\`.

3A.14 добавляет offline comparator двух нормализованных evidence snapshots. Он обнаруживает появление/исчезновение интеграций, смену lifecycle status, contract version/fingerprint drift, изменения scopes, потерю read-only границы, переход стоимости в paid и устаревшие evidence. Для каждого finding вычисляется транзитивный downstream blast radius по явно заданному dependency graph.

Реализация: \`scripts/acat-evidence-drift.rb\`; тесты: \`tests/acat-evidence-drift-test.rb\`; строгая report schema: \`docs/schemas/acat-evidence-drift-report.schema.json\`. Неизвестные поля, duplicate IDs, некорректные timestamps и неизвестные dependency nodes отклоняются. Секреты и raw provider payloads не входят в allowlist.

Comparator не вызывает APIs, не читает credentials, не выполняет provider actions и не меняет production. Findings и recommendations — review candidates, а не автоматические разрешения на reconnect, failover, scope expansion или paid fallback. Evidence остаётся \`observed\`; lifecycle promotion требует отдельного подтверждения.

«Самоулучшение» здесь означает измеряемую итерацию адаптеров, тестов, маршрутизации и документации. «Q-Branch replication» — изолированные варианты с общими fixtures и сравнительной оценкой, а не копирование модели, секретов или production authority.


## 40. ACAT 3A.15 — Authorized Evidence Federation

Полный протокол: `docs/ACAT-3A15-AUTHORIZED-EVIDENCE-FEDERATION.md`.

3A.15 вводит федерацию минимизированных read-only наблюдений GitHub, Cloudflare и Supabase. Provider-specific capability adapters нормализуют только allowlisted metadata; общий federation envelope фиксирует provider/resource, время наблюдения, факты, coverage и детерминированный SHA-256 snapshot identity. Raw responses, PII, logs, secrets, credentials и финансовые payloads не сохраняются.

Реализация: `scripts/acat-evidence-federation.rb`; контракт: `docs/schemas/acat-evidence-federation-snapshot.schema.json`; тесты: `tests/acat-evidence-federation-test.rb`. Тесты проверяют federation across providers, minimization, duplicate rejection, stale/future timestamps, unsupported sources, deterministic digest и empty coverage. CI wiring добавлено в текущем PR и считается проверенным только после успешного exact-head run.

Текущий артефакт — offline normalizer и synthetic fixtures. Подтверждённый sanitized live snapshot ещё не опубликован. Provider observations не доказывают runtime health; missing/partial/unauthorized evidence остаётся UNKNOWN. 3A.15 не включает scheduler, webhook listeners, event bus, persistent retention, auto-reconnect, failover, scope escalation или production writes.

Следующий этап 3A.16: Event-triggered Evidence Refresh & Health SLOs — только на уже существующих GitHub/Cloudflare event surfaces, с backoff, partial-coverage semantics, source freshness objectives и review-gated alert routing. Supabase write paths остаются закрытыми до устранения migration provenance и CRM RLS blockers.


## 40. ACAT 3A.15 — Authorized Evidence Federation

Полный протокол: \`docs/ACAT-3A15-AUTHORIZED-EVIDENCE-FEDERATION.md\`.

3A.15 связывает авторизованные read-only источники GitHub, Cloudflare и Supabase с общим evidence envelope. Проверенный срез 2026-12-14 включает PR/Actions metadata, Pages projects/deployments и Worker inventory, Supabase project/schema/Edge Functions/migration ledger. Снимок: \`docs/evidence/ACAT-READONLY-FEDERATION-SNAPSHOT-2026-12-14.json\`; snapshot ID SHA-256 зафиксирован в Integration Registry.

Реализация: расширенный \`scripts/acat-capability-adapter.rb\`, offline \`scripts/acat-evidence-federation.rb\`, тесты \`tests/acat-evidence-federation-test.rb\` и schema \`docs/schemas/acat-evidence-federation-snapshot.schema.json\`. Provider calls выполняются только в авторизованном control plane; repository normalizer не имеет сетевого/credential доступа. Неизвестные provider/resource пары, повторные пары, stale/future evidence и чрезмерный вход отклоняются. Поля allowlisted; секреты и raw customer payloads не сохраняются.

Наблюдения не равны runtime health. Успешный preview не доказывает свежесть production deployment; наличие Worker не подтверждает ownership или возможность повторного использования; включённый RLS не доказывает корректность tenant policies. Supabase development branch \`main\` остаётся \`MIGRATIONS_FAILED\`; CRM accounts/contacts RLS и Edge Function \`verify_jwt=false\` остаются отдельными release gates.

Assistant control plane собирает разрешённые сведения; project runtime plane получает только утверждённые контракты; governance plane управляет scopes, retention, cost и approvals. Не создаём новые базы/Workers/Cron/секреты ради наблюдаемости и не активируем расписание без согласования.


## 41. ACAT 3A.22 — Persistent Runtime & Recovery Engine

3A.22 bridges the offline task/outbox contracts toward a durable runtime without pretending that a live queue exists. The read-only schema audit found an existing business-facing public.tasks table with direction-scoped policies and a CRM-oriented status model; no dedicated outbox/inbox/lease runtime tables were found in the inspected schemas. The existing tasks table is therefore not reused as an automation queue.

The offline runtime decision engine adds bounded lease claims, monotonically increasing fencing generations, stale-worker completion rejection and outcome-aware recovery. Definite failures may enter bounded retry; ambiguous outcomes require reconciliation; permanent failures enter dead-letter review; lease expiry permits a new generation; contract drift is quarantined; authorization failures halt; unknown outcomes are held for evidence.

Implementation: scripts/acat-persistent-runtime.rb; tests/acat-persistent-runtime-test.rb; strict decision envelope docs/schemas/acat-persistent-runtime-decision.schema.json; stage record docs/ACAT-3A22-PERSISTENT-RUNTIME-AND-RECOVERY-ENGINE.md. All operations are offline decision plans. No DB/queue writes, provider calls, credentials or production mutations occur.

The target architecture keeps assistant control, project runtime and governance planes separate. GitHub owns source and CI evidence; Cloudflare hosts reviewed previews/runtime surfaces; Supabase remains the system of record and authorization boundary; external APIs are capability-scoped adapters. Browser/research providers may collect evidence but do not confer action authority. No new service or database is introduced by default.

“Self-improvement” is operationalized as a reproducible observe/diagnose/design/test/compare/review/release loop. “Quantum replication” is a set of isolated Q-Branches using identical synthetic fixtures and acceptance gates. Neither phrase means model self-copying, credential replication or autonomous production authority.

The live Supabase development branch main remains MIGRATIONS_FAILED and existing CRM RLS/affiliate ingress risks remain open. Persistent implementation is explicitly blocked until migration provenance, ownership model, RLS negative tests, concurrency/fencing tests, crash injection and rollback evidence are complete. No production migration or release is authorized by this stage.


## 42. ACAT 3A.23 — Worker Preview Pipeline Isolation

3A.23 audits the Cloudflare Workers Builds Git integration independently from the existing Pages project and deployed Worker. The repository tree contains the React application, Supabase functions and ACAT tooling, but no Wrangler configuration or Worker entrypoint. The Worker Builds configuration points at the repository root, has automatic builds enabled, places \`npx wrangler preview\` in production settings, disables Workers Builds previews and has no separate preview configuration. The build log confirms Wrangler 4.173.1 stops because the repository lacks a Wrangler \`previews\` block.

The deployed Worker remains a separate existing artifact. Its version-preview endpoint is distinct from Git-integration PR previews; one being available does not prove the other is configured. Pages Preview success likewise does not certify Worker build or deployment success.

The fail-closed audit \`scripts/acat-deployment-surface-audit.rb\` validates sanitized evidence for source/config presence, build-root separation, preview enablement/configuration and production-vs-preview command separation. It is offline and never calls provider APIs. The current evidence must remain blocked until the authoritative Worker source and entrypoint are recovered. No root-level placeholder Wrangler file is added, no duplicate Worker is created, and no Cloudflare build setting, binding, route, secret or production deployment is changed.

Target architecture: Pages keeps the existing React root; the Worker uses one authoritative source root with its own Wrangler config and preview settings; production uses a distinct deploy command and approval gate. Supabase remains the data/auth plane. External API adapters retain least-privilege capabilities. This is a source-of-truth and environment-isolation repair, not a blanket integration of credentials.


## 46. ACAT 3A.35 — Federated Capability Governance & Cross-System Authorization Mesh

3A.35 unifies the federation governance model across seven planes: identity, capability, evidence, authorization, coordination, evaluation and evolution. It reuses the existing Integration Registry and Cognitive Capability Graph rather than creating duplicate registries. Each satellite contract binds a verified service identity to an exact capability/resource scope, action class, data classification, evidence provenance/freshness, revocation state, expiry, budget/rate ceiling, correlation ID, human review and rollback semantics.

The offline evaluator `scripts/acat-federated-capability-governance.rb` produces `eligible_for_shadow`, `hold` or `quarantine`. It fails closed on unknown identity, wildcard or production scopes, unknown/paid cost, stale or unverified evidence, expired/revoked authorization, missing approval/rollback/budget, and non-proposal coordination. Attempted transfer of identity, trust, credentials, permissions, kill-switch authority or budget authority is quarantined. Fourteen synthetic tests and a strict report schema are included.

“Quantum replication” is defined as isolated Q-Branches using identical fixtures and comparative acceptance gates. Only verified artifacts (specifications, schemas, tests, prompts, procedures and adapter interfaces) may transfer with provenance and rollback. No model weights, identity, trust, credentials, permissions or execution authority transfer. This is not literal model self-copying or independent model self-modification.

The evaluator is offline only: no provider calls, credentials, network access, DB writes, automatic execution, production mutations or promotion. `eligible_for_shadow` means shadow design review only. Runtime identity verification, provider-side scope enforcement, revocation, RLS negative tests, replay/idempotency, budget controls, kill switch and rollback must be independently proven before any live adapter is considered.


## 47. ACAT 3A.36 — Runtime Authorization & Revocation Mesh

3A.36 adds a request-bound offline preflight gate. It binds actor, service, issuer, audience, capability, exact resource, action class, data classification, policy epoch, cost estimate, human approval, grant expiry, revocation snapshot freshness and replay-ledger snapshot. Only `observe` and `analyze` are eligible; `allow_shadow` is explicitly not execution authorization. Stale or incomplete revocation state, unknown kill-switch state, identity/scope mismatch, policy epoch mismatch, expired/revoked grant, budget overrun, classification escalation or missing approval denies. A replayed nonce in the supplied snapshot is quarantined.

The replay ledger is not durable or concurrency-safe; the revocation snapshot is not authenticated by this evaluator. No provider-side enforcement, dispatch, database write, production mutation, credential use or deployment is implemented. The stage is an offline contract and synthetic test harness only. Promotion requires authenticated revocation feed, atomic nonce consumption, provider-side scope enforcement, independent kill switch, negative authorization tests, telemetry minimization and rollback evidence.


## 48. ACAT 3A.37 — Federated Execution Sandbox & Verified Side-Effect Firewall

3A.37 evaluates proposed multi-system operation plans before any sandbox or adapter is started. It validates a request-bound plan digest, shadow-only mode, isolation/egress/dispatch declarations, acyclic step dependencies, exact resource scopes, effect manifests, cost ceilings, shared correlation IDs and unique trace IDs. Financial, credential, permission, production and irreversible effects are quarantined; unknown or incomplete effects are held. Write-like effects require sandbox-only scope, transaction grouping and verified compensation declarations; multi-step write groups require atomicity attestation. A pass means `eligible_for_shadow` only, never execution authority.

The evaluator is offline and does not start a sandbox, execute steps, call providers, use credentials, write databases, emit side effects, deploy or mutate production. Isolation, compensation and atomicity remain declared inputs, not independently proven runtime facts. The Cloudflare Workers Build issue was separately traced to the existing build configuration invoking `npx wrangler preview` without a Wrangler previews configuration; the Cloudflare build settings were not changed in this stage.


## 49. ACAT 3A.38 — Federated Runtime Attestation & Disposable Environment Gate

3A.38 adds a proof-carrying admission contract between a 3A.37 shadow-eligible plan and any future isolated runtime. It binds provider environment/run identity, source report digest, correlation ID, validity interval, ephemeral identity, deny-all network/provider dispatch, production-access denial, absence of credentials, disabled persistence/execution, resource allowlist, bounded cleanup and an independent verifier report. Outcomes are `eligible_for_isolated_shadow_review`, `hold`, and `quarantine`. Passing is review eligibility only; no runtime is created and no execution authority is granted.

The evaluator is offline. SHA-256 binds canonical content but does not authenticate issuers; signature verification, provider identity, isolation and cleanup are external claims requiring independent verification. Reuses existing authorization, capability, replay and integration-registry contracts.

**Deployment topology reconciliation:** the repository README defines a static Cloudflare Pages deployment with no build command and output directory `.`. The separate Cloudflare Workers Builds integration points at the same repository and invokes `npx wrangler preview` with an empty build command, while Builds Previews is disabled. The repository tree inspected for 3A.36 has no Wrangler config or Worker entrypoint. This is a Pages-versus-Workers build-surface mismatch, not a missing Pages build step. Do not add an arbitrary Wrangler file or flip Cloudflare settings without first deciding whether the repository is Pages-only or has a separately scoped Worker package. No Cloudflare configuration changed.


## ACAT 3A.39 — Federated Provider Attestation & Cross-System Evidence Protocol

3A.39 introduces a common evidence boundary across provider satellites. Envelopes bind evidence identity, provider/issuer, source, correlation ID, observation and expiry times, classification, payload digest, external signature-verification assertion and structured claims. The offline evaluator checks freshness, provenance fields, allowlisted provider identity, correlation, quorum and contradictions. Outcomes are eligible for cross-system shadow review, hold or quarantine.

Distinct provider IDs are only an independence proxy. Signature verification, issuer trust, payload retrieval and actual provider connectivity remain external. Q-Branches support parallel experiments and verified artifact transfer, never identity, credentials, trust, permissions, budgets or execution authority transfer. No provider calls, credentials, DB writes, dispatch, skill promotion, deployments or production mutations occur in this stage.


## ACAT 3A.41 — Semantic Evidence Graph & Contradiction Resolution

3A.41 adds a semantic layer above the 3A.39 evidence envelope and 3A.40 cryptographic attestation. It models claims, evidence records and typed relations in one deterministic graph. Claims may be supported or refuted by evidence; claims may depend on other claims; explicit contradiction edges preserve conflicts rather than collapsing them into a single score.

The offline evaluator validates unique identities, relation endpoints, allowed relation types, provenance references, evidence freshness and cryptographic-verification state supplied by the upstream attestation report. It detects contradictory support/refutation and explicit contradiction edges. Unresolved conflict, missing evidence, stale evidence or unverified upstream attestation produces HOLD. Structural ambiguity such as duplicate identities, dangling references, invalid relation direction or self-contradictory graph structure is quarantined.

No majority vote is treated as truth. Provider count and cryptographic validity do not establish factual correctness or organizational independence. The evaluator emits a deterministic SHA-256 report digest and preserves claim-level reasons for human review. A coherent result means only that the supplied graph is internally consistent and eligible for review; it is not a factual truth certificate.

The graph is a derived view, not a new system of record. It reuses the existing Integration Registry, evidence envelope and cryptographic attestation contract. Provider-specific source records remain owned by their existing systems; no duplicate event ledger, database, queue or memory store is introduced.

Q-Branches may independently construct and compare alternative claim graphs using identical fixtures and pinned evaluation policies. Only reproducible graph specifications, schemas, tests and reviewed knowledge artifacts may transfer with provenance and rollback. No model weights, identity, credentials, trust, permissions, budget or execution authority transfer.

This stage is offline only: no provider calls, credentials, network access, DB writes, event dispatch, runtime execution, automatic truth selection, skill promotion, deployment or production mutation. Next steps are calibrated cross-satellite benchmarks and signed revocation/trust-state integration; live runtime remains blocked by the separately documented Cloudflare Pages/Workers topology and runtime attestation gates.


## ACAT 3A.42 — Cross-Satellite Benchmarking & Calibration

3A.42 establishes a reproducible, label-grounded measurement contract for comparing cognitive satellites and Q-Branch candidates. It consumes a pinned benchmark manifest and per-case gold label, predicted label, confidence, source IDs, dataset digest, label provenance and independent-review record. It does not retrieve data from providers or assume that a provider's own confidence is calibrated.

Metrics include overall accuracy, conflict precision/recall/F1, binary conflict Brier score and expected calibration error (ECE) over fixed confidence bins. Source overlap is measured and reported as a dependence warning; distinct source IDs or provider names are not proof of organizational independence. Empty denominators remain null rather than being silently converted to zero. The benchmark is invalid for comparative conclusions if labels or review provenance are incomplete.

The evaluator uses a fixed evaluation timestamp and deterministic canonical SHA-256 report digest. Decisions are benchmark_valid_for_review, hold or quarantine. A valid benchmark report is measurement evidence for human review only: it does not update models, change trust weights, promote skills, select routes or grant execution authority. Q-Branches must run identical pinned cases and policy versions; results must include cost/latency only when measured evidence is supplied, never inferred.

The benchmark contract reuses 3A.41 semantic claim/evidence graph, 3A.39 evidence envelopes, 3A.40 issuer trust, the existing Integration Registry and capability graph. It creates no duplicate dataset store, event ledger, telemetry platform or memory database. Raw customer payloads and credentials are excluded; benchmark cases should be synthetic or explicitly approved and minimized.

No network/provider calls, credentials, DB writes, dispatch, model updates, skill promotion, authority transfer, deployments, paid services or production mutations occur. Future calibration claims require adequately sized, representative, independently labeled datasets and ongoing drift monitoring. Brier score/ECE are descriptive on the supplied sample and do not guarantee future performance.


## ACAT 3A.43 — Adaptive Q-Branch Evolution Lab

3A.43 introduces an offline, reproducible comparison contract for alternative cognitive strategies. Every Q-Branch candidate is pinned to the same benchmark digest, policy version and metric-suite digest and records artifact/environment digests, rollback reference, measured budget, regression count and explicit metric directions. The evaluator reports a Pareto frontier without selecting a winner. Missing evidence yields hold; malformed or mismatched evidence and budget overruns yield quarantine. A valid result is comparative-review evidence only; there is no model update, skill promotion, artifact transfer, authority transfer, provider dispatch or production execution. Q-Branches are parallel hypothesis records, not literal model copies.

## ACAT 3A.44 — Verified Knowledge Integration Gate

3A.44 composes 3A.40 cryptographic attestation, 3A.41 semantic evidence graph, 3A.42 cross-satellite benchmark and 3A.43 Q-Branch comparison reports. It pins and recomputes upstream report digests, checks stage-specific decisions, requires complete cryptographic evidence/provider quorum, zero unresolved semantic contradictions, a policy-sized benchmark sample, complete candidate comparisons and an independent-review record. Outcomes are eligible_for_human_knowledge_review, hold or quarantine. Passing only prepares a review packet and candidate artifact digests; it does not authenticate the pin issuer/reviewer, promote knowledge, transfer artifacts, change trust/permissions or grant runtime authority. No new database, provider dispatch or production execution is introduced.

## ACAT 3A.45 — Federated Knowledge Runtime & Continuous Alignment Monitor

3A.45 adds an offline snapshot monitor across cognitive satellites. It evaluates required satellite presence, pinned mission-policy/version consistency, capability/evidence digests, evidence freshness, heartbeat freshness, declared alignment status and observe-only runtime mode. Outcomes are federation_coherent_for_review, hold or quarantine. Typed events and recovery recommendations are non-executable review records. The monitor does not restart agents, dispatch providers, mutate policies, change trust/permissions, write databases, update models or grant runtime authority. A matching mission digest proves declared version consistency, not policy correctness or value alignment.

## ACAT 3A.46 — Federated Trust Attestation & Immutable Event Journal
3A.46 adds offline verification for issuer-bound event history. Events bind journal/event identity, per-journal sequence, issuer/provider/key, timestamp, correlation, predecessor digest, minimized payload, SHA-256 event digest and Ed25519 signature. Reconciliation detects replay, gaps, forks, out-of-order events, predecessor mismatch, signature failure, issuer mismatch and revoked keys. Trust-registry authenticity depends on an out-of-band pinned digest; revocation snapshot authenticity remains external. Outcomes are journal_coherent_for_review, hold or quarantine. The evaluator does not ingest or append events, execute revocation, promote trust, mutate policies/permissions, dispatch, write databases, restart runtimes or change production. Q-Branches can independently reconcile identical pinned snapshots without transferring authority.


## ACAT 3A.47 — Federated Recovery Checkpoints & Rollback Proof
3A.47 evaluates signed per-satellite recovery checkpoints against a separately pinned manifest, monotonic high-water anchors, journal heads, expected policy/capability digests and an authority ceiling. It detects checkpoint/journal rollback, manifest forks, missing satellites, barrier conflicts, signature failure and authority expansion. Outcomes are recovery_coherent_for_review, hold or quarantine. A coherent report is review evidence only: restore, rollback, replay, promotion, runtime restart, provider calls, database writes and production mutation remain disabled. Independent anchor distribution and coordinator authenticity remain external trust dependencies.


## Cognitive Co-Architect & Federated Self-Improvement
The operating doctrine is documented in docs/ACAT-COGNITIVE-COARCHITECT-AND-FEDERATED-SELF-IMPROVEMENT.md. External models, research, GitHub, Cloudflare, Supabase, evaluators and observability are treated as replaceable satellites behind capability contracts, least privilege, evidence provenance and explicit approval. Q-Branch replication means parallel hypothesis exploration, not literal model copying. Self-improvement is limited to reviewable artifacts, workflows, prompts, adapters and evaluation methods; it does not imply autonomous model-weight changes, authority expansion or background activity.

 
## 11. ACAT 3A.48 — независимые корни доверия и аттестация барьера

3A.48 добавляет offline evidence gate поверх recovery-контуров 3A.46–3A.47. Checkpoint не может служить единственным источником собственного anti-rollback floor. Ожидаемые digest и sequence floors корневого и anchor registry поступают из отдельного защищённого канала; сами реестры не объявляют собственные pin-значения.

Подписи anchor issuer подтверждают целостность per-satellite high-water records. Подпись barrier coordinator связывает recovery ID, epoch, точный состав сателлитов и commitments на anchors. Проверяется кворум разных issuer domains; доменная независимость остаётся governance-утверждением, а не криптографически доказуемым фактом.

Слой не выполняет key rotation, trust promotion, revocation, restore/rollback, event replay, runtime restart или production mutation. Результат — только barrier_attested_for_review, hold либо quarantine. Live trust требует отдельной key ceremony, независимого pin storage, transparency/threshold governance и аудита координатора.


## 12. ACAT 3A.49 — федеративный журнал прозрачности и пороговое управление доверием

3A.49 вводит общий доказательный формат для межсателлитной истории изменений доверия. Governance proposal подтверждается порогом независимых custodian-подписей; append-only записи связываются последовательностью и предыдущим digest; checkpoint содержит детерминированный Merkle root и подтверждается порогом независимых witness-подписей.

Ожидаемый checkpoint digest и минимальная последовательность поступают из независимого внешнего якоря. Реестр не удостоверяет сам себя. Проверка administrative domains снижает риск формальной независимости разных ключей, но не доказывает реальную независимость организаций — она требует аудита.

Формат предназначен для совместного использования Cognitive, Research, Memory, Evolution, Alignment и Verification satellites. Внешние сервисы поставляют evidence через capability-scoped adapters; ответ сервиса не является полномочием. Текущая реализация — offline evaluator, а не развёрнутый distributed transparency service.

Ни одна governance-запись не исполняется автоматически. Изменение корней доверия, политик, реестров и production остаётся за пределами полномочий этапа.


## 13. ACAT 3A.50 — федеративный протокол когнитивной совместимости

3A.50 связывает существующие capability gateway, provider evidence protocol, reconciliation, trust attestation и transparency governance. Новый компонент не создаёт второй task ledger или evidence store: он проверяет единый correlation-bound envelope с идентификаторами задачи и ревизии, capability/scope, digest запроса и ответа, ссылками на evidence и классификацией данных.

Обмен между Cognitive, Research, Memory, Evolution, Alignment и Verification satellites становится проверяемым на уровне контракта. Ответ внешней модели или сервиса — предложение и доказательная ссылка, а не команда к исполнению. Память не получает автоматических записей; skill не продвигается автоматически; полномочия не расширяются.

Состояние exchange_coherent_for_human_review означает только структурную согласованность для человеческой проверки. Реальная криптографическая проверка подписей, live transport, durable idempotency и runtime adapters остаются отдельными будущими воротами.


## 14. ACAT 3A.51 — криптографическая аттестация обмена и защита приватности

3A.51 добавляет криптографический и privacy gate поверх протокола 3A.50. Подпись Ed25519 покрывает каноническое содержимое всего exchange envelope. Проверка связывает key ID, issuer, provider, временное окно ключа, отдельно закреплённые digest trust registry и revocation snapshot. Replay guard проверяется по внешне закреплённому digest и монотонному sequence floor; уже встреченный idempotency key помещается в quarantine.

Политика минимизации ограничивает набор полей, классификацию, размер envelope и TTL. Передаются ссылки и digest evidence, а не исходные пользовательские payloads или секреты. Отчёт не исполняет обмен и не записывает nonce: атомарное потребление idempotency key должно происходить в отдельном system of record при будущем подключении live adapter.

Результат cryptographic_exchange_attested_for_privacy_review означает только успешную офлайн-проверку целостности, issuer binding, снимков доверия и privacy-контракта для человеческого review. Это не доказательство истинности утверждений, компетентности провайдера или независимости организаций.

Самоулучшение ACAT ограничено reviewable artifacts: схемами, адаптерами, промптами, тестами, Q-Branch экспериментами, документацией и методами оценки. Параллельные ветви — способ сравнивать гипотезы, а не буквальное клонирование модели. Ключи, identity, trust, permissions, budgets и execution authority не могут изменяться или переноситься самим агентом.

Никаких provider calls, network access, credential use, task execution, event dispatch, memory/database writes, trust/permission changes, model updates, merge, deployment или production mutations в рамках 3A.51 не выполняется.


## 15. ACAT 3A.52 — федеративный benchmark адаптивного интеллекта и проверка Q-Branches

3A.52 переводит развитие федерации от одной лишь совместимости протоколов к измеряемому сравнению качества интеллектуальных стратегий. Все Q-Branches получают одинаковый закреплённый benchmark, policy version, набор кейсов, эталонные метки и минимальный объём выборки. Для каждого кандидата оцениваются accuracy, conflict precision/recall/F1, Brier score, latency, cost, coverage, abstention и пересечение источников.

Сравнение использует Pareto frontier по пяти явным критериям: максимизация accuracy и coverage; минимизация Brier score, latency и cost. Система не выбирает единственного победителя и не меняет модель, prompt, маршрут или полномочия. Несколько недоминируемых ветвей сохраняются для человеческого рассмотрения.

Q-Branches — независимые экспериментальные гипотезы, а не копии модели. Проверенный benchmark report — доказательный материал для review, а не разрешение на promotion. Перенос артефактов проходит существующие knowledge integration, trust и approval gates.

Метрики зависят от качества меток, репрезентативности данных и достоверности переданных измерений. Независимость reviewer, источников и поставщиков требует отдельной проверки. Ни один этап не вызывает внешние модели или провайдеров, не записывает память/БД, не изменяет модель, trust, permissions, budgets и production.


## 16. ACAT 3A.53 — мета-обучение федерации и калибровка выбора стратегий

3A.53 добавляет review-only слой адаптации когнитивной стратегии на основе исторических результатов. Для каждого класса задач стратегии сравниваются на одинаковых train-кейсах; выбор-кандидат допустим только при единственной недоминируемой стратегии на Pareto frontier. Затем кандидат сравнивается с действующей baseline-стратегией на отдельной holdout-выборке, не пересекающейся с обучающей.

Проверяются accuracy delta, Brier-score delta, latency ratio и cost ratio. Неоднозначный Pareto frontier, недостаточная выборка, отсутствие provenance или провал любого guardrail приводят к hold. Некорректные идентификаторы, дубликаты, пересечение train/holdout и неполное покрытие стратегий приводят к quarantine.

Модуль не обучает веса модели и не выбирает production-маршрут. Он формирует проверяемое предложение о стратегии для человеческого рассмотрения. Brier score оценивает калибровку переданной уверенности относительно наблюдаемой корректности, но не доказывает истинность, устойчивость к сдвигу распределения или независимость источников.

Связь сателлитов: Cognitive определяет cohort; Research предоставляет provenance; Memory в будущем может отдавать только reviewed historical evidence через read-only контракт; Evolution формирует Q-Branches; Alignment фиксирует policy/guardrails; Verification проверяет split integrity, coverage и report digest. GitHub хранит версионируемые контракты; Cloudflare Pages и Workers остаются раздельными execution surfaces; Supabase остаётся единственным operational data plane. Никакой новый scheduler, database, model registry или gateway не создаётся.

Самоулучшение остаётся контролируемым: система может предлагать новые стратегии, декомпозиции, тесты, адаптеры и документацию, но не изменяет себя в production, не пишет память, не расширяет полномочия и не выполняет online learning без отдельной архитектуры, проверки и человеческого разрешения.


## 17. ACAT 3A.54 — межсателлитная обратная связь и проверяемое повторное использование знаний

3A.54 связывает результаты Cognitive, Research, Memory, Evolution, Alignment и Verification в единый evidence-feedback контракт. Сателлиты передают ссылки на claims, evidence digests, attestation report digests, provenance, классификацию и обозначенную неопределённость, а не сырые payloads и команды.

Для каждого claim сохраняются все support/refute/insufficient сигналы. Противоречия не разрешаются голосованием или количеством сателлитов: они переводятся в hold и направляются на семантическую проверку через существующий evidence graph. Review-кандидату требуются минимальные количество событий, источников, сателлитов и два заявленных независимых reviewer. Это снижает риск одиночного источника, но не доказывает организационную независимость.

Положительный результат означает только структурно согласованный пакет для human knowledge review. Он не записывает Memory и не повышает статус знания. Будущий Memory adapter должен принимать отдельно одобренный и прошедший 3A.44/3A.51/3A.49 артефакт, с собственной идемпотентностью, аудитом и rollback.

Сателлиты взаимодействуют через существующие capability-scoped adapters. GitHub остаётся source/CI, Cloudflare Pages и Workers — раздельными execution surfaces, Supabase — единственным system of record. Не создаются новые базы, event bus, scheduler, gateway или model registry. Внешние модели и сервисы остаются заменяемыми поставщиками evidence, а не источниками полномочий.

Самоулучшение выражается в проверяемых предложениях по стратегиям, decomposition, prompts, adapters, тестам и документации. Передача learning — это versioned, provenance-bound артефакты через human approval, а не буквальное копирование модели, identity или полномочий. Онлайн-обучение, автоматическая запись памяти, promotion, dispatch и production changes остаются выключенными.


## 18. ACAT 3A.55 — human-governed admission и граница долговременной памяти

3A.55 создаёт контролируемую границу между межсателлитным feedback и долговременной памятью. Он повторно вычисляет canonical digest upstream report 3A.54, проверяет отсутствие holds/quarantine, связывает отдельный approval с тем же batch и report digest, фиксирует policy digest, reviewer quorum, expiry, target namespace, expected Memory version, idempotency key и rollback reference.

Положительный результат — только proposal для отдельного execution review. Он не разрешает запись и не запускает Memory adapter. Reviewer attestation здесь представлены digest references, а не криптографически проверенными подписями; production admission требует независимой проверки через trust gate. Различные reviewer IDs не доказывают независимость организаций.

Cognitive/Research/Verification/Evolution/Alignment поставляют пакет; Memory остаётся read-only; GitHub обеспечивает версионирование и CI; Cloudflare Pages/Workers не смешиваются; Supabase остаётся единственным system of record. Новые базы, event bus, scheduler, gateway или model registry не создаются.

Перед будущей записью обязательны отдельный capability-scoped writer, атомарная idempotency reservation, optimistic concurrency по expected version, immutable audit event, реальный rollback/compensation, signature verification, security review и отдельное разрешение владельца. До этого все authority flags false.


## 19. ACAT 3A.56 — федеративная когнитивная оркестрация

3A.56 связывает Cognitive, Research, Verification, Alignment, Evolution и Memory через task DAG и capability-scoped route proposal. Для каждой подзадачи проверяются требуемые capabilities, data classification, статус сателлита, ссылки на trust/health/benchmark evidence, quality, latency и cost. Unknown dependencies, cycles, duplicate identities и malformed contracts приводят к quarantine.

Кандидаты сравниваются по Pareto: quality максимизируется, latency и cost минимизируются. Если frontier неоднозначен, система возвращает hold, а не выбирает по произвольному весу. Общие budget/latency ceilings и полнота покрытия проверяются до выдачи proposal. Результат — deterministic plan для human review, не dispatch.

Сателлиты не могут самостоятельно расширить capabilities или classification ceiling. Внешние сервисы остаются заменяемыми адаптерами, GitHub — versioned source/CI, Cloudflare Pages и Workers — раздельными execution surfaces, Supabase — единственным system of record. Никакая новая инфраструктура не создаётся.

Runtime execution потребует отдельного adapter с реальным enforcement, idempotent dispatch, audit, cancellation, bounded retries, timeout, kill switch и отдельным approval. 3A.56 не запускает задачи, не вызывает providers, не меняет маршруты, trust, permissions, budgets, Memory, DB или production.


## 20. ACAT 3A.57 — federated runtime safety и shadow execution

3A.57 вводит проверяемый safety-contract между route proposal 3A.56 и будущим runtime executor. На текущем этапе принимаются только офлайн-трассы: проверяются event sequence, уникальность event/idempotency IDs, task state transitions, attempt counters, bounded retry budget, timeout deadline, cancellation и kill-switch semantics. Некорректная трасса quarantine; активный kill-switch или неполный trace hold.

Это не реальный runtime guard. Офлайн-проверка не может остановить живой процесс, отменить внешний запрос, гарантировать атомарное потребление idempotency key или подтвердить источник событий. Реальная реализация потребует отдельного execution adapter, enforcement capability tokens, независимого kill switch, durable idempotency, bounded queues, cancellation propagation, audit journal, circuit breaker, secret isolation и security review.

3A.57 не выполняет dispatch, retry, cancellation, provider calls, credential access, Memory/DB writes, policy/route/trust/permission/budget changes или production mutations. Cloudflare Pages/Workers остаются раздельными; Supabase — существующим system of record. Новая инфраструктура не создаётся.


## 21. ACAT 3A.58 — runtime attestation и adaptive resilience

3A.58 объединяет health freshness, attestation evidence, capability conformance, route-vs-outcome и recovery/circuit-breaker observations. Цель — сравнить ожидаемую способность сателлита с наблюдаемой, выявлять drift до любых изменений маршрутизации и формировать воспроизводимый пакет для human review.

Evaluator проверяет уникальность identity, формат digest references, issuer/verifier declarations, heartbeat age, expected/observed capability sets, route outcome и latency ceilings, а также согласованность circuit-breaker state с recovery probes. Неожиданные capabilities и security violations ведут к quarantine; неполнота, устаревшие heartbeat и обычный drift — к hold.

Результат не является разрешением на автоматический failover. 3A.58 не делает live health probes, не проверяет криптографические подписи и не вызывает внешние API. Он не меняет routing, circuit breaker, trust, permissions, budgets, policy, Memory, DB или production. Ссылки на upstream attestations валидируются по формату, но требуют отдельного криптографического verifier и независимых trust roots.

Интеграционная стратегия остаётся federated: GitHub — source/CI/evidence; Cloudflare Pages и Workers — раздельные поверхности; Supabase — единственный operational datastore; внешние AI, search, automation и messaging ресурсы подключаются только через capability-scoped adapters. Новые базы, event bus, scheduler, gateway и model registry не создаются.


## 22. Cognitive Collaborator Charter

Для распределения ответственности между моделями и сторонними ресурсами введён отдельный стандарт `docs/ACAT-COGNITIVE-COLLABORATOR-CHARTER.md`. Он описывает роли архитектора, исследователя, инженера, независимого верификатора, alignment-хранителя и операционного дирижёра; модельно-нейтральные контракты внешних AI/API/automation providers; уровни cognitive/research/evidence/orchestration/execution/memory/governance/observability; и контролируемый цикл самоулучшения.

Q-Branch «квантовая репликация» трактуется как независимые параллельные гипотезы с одинаковыми benchmark и ограничениями. Переносятся только проверенные артефакты, но не identity, credentials, trust, permissions или execution authority. Модель не заявляет сознание и не получает автономных полномочий из метафорической формулировки «саморазвитие».

Этот charter является проектным стандартом; он не доказывает, что все перечисленные роли или внешние интеграции уже реализованы. Текущая доступность, scopes и production status каждого сателлита должны подтверждаться отдельными evidence records.


## 23. ACAT 3A.59 — Verified Skill Replication

3A.59 вводит artifact-only transfer между сателлитами. Q-Branches обязаны использовать общий benchmark и artifact digest, независимые ветви, непересекающиеся train/holdout case IDs и единые acceptance guardrails. Сравниваются accuracy, Brier, latency и cost; ухудшение приводит к hold, а leakage, identity collisions, benchmark mismatch и попытки передачи секретов/полномочий — к quarantine.

Положительный report не исполняет и не продвигает skill. Он лишь формирует human-review candidate. Модельные веса, identity, credentials, trust, permissions, capabilities, budget и execution authority никогда не входят в переносимый пакет. Supply-chain scanning, sandbox и реальное внедрение остаются отдельными будущими контурами.

## 24. ACAT 3A.60 — Skill supply-chain gate

3A.60 добавляет offline gate: artifact inventory, provenance binding, SBOM, scan evidence, constrained read-only sandbox plan и rollback proof. Результаты: `skill_package_eligible_for_human_review`, `hold`, `quarantine`. Реализация проверяет переданные метаданные, не исполняет артефакты, не создаёт OS/container isolation, не проводит malware scanning и не верифицирует подписи. Для реального promotion необходимы isolated runner, cryptographic verifier с независимым trust root, egress/secret isolation, quotas, security review, human approval и rollback rehearsal. Production authority выключена.


### 24.1 Signed Release Lineage sub-gate

The 3A.60 supply-chain gate is extended with a cross-provider release-lineage verifier. It reuses the existing 3A.40 Ed25519 verifier and pins the exact GitHub repository/branch/commit to the Cloudflare Pages deployment ID/commit and the Supabase project, applied migration ledger and deployed Edge Function versions/digests. It does not introduce another trust registry, queue, database, event bus or scheduler.

The skill-artifact evaluator remains metadata/provenance review only; the release-lineage sub-gate independently verifies signed provider evidence and exact runtime bindings. Neither evaluator executes candidate skills or promotes artifacts. SBOM, malware/dependency scans, isolated execution and rollback rehearsal remain separate required evidence; no sandbox or malware scanner is claimed to have run merely because its evidence fields exist.

Live 2026-12-15 evidence confirms GitHub → Pages exact commit binding, 20/20 migration version/name/source-path correspondence, and byte-identical source plus SHA-256 parity for `affiliate-click` v1 and `affiliate-postback` v2. Migration runtime SQL checksums remain unavailable from the Supabase ledger; both functions still require explicit function-level auth review because `verify_jwt=false`. Therefore release decision remains `hold`.

## 25. ACAT 3A.61 — Federated capability firewall

The Cognitive Engine and Orchestrator may propose work, but cannot directly inherit provider credentials. A Capability Gate evaluates exact subject/adapter/resource/action/purpose/audience/scopes, policy and revocation pins, TTL, budget and human approval. Adapters are replaceable and isolated by audience. Verification checks returned evidence; Memory admission remains human-governed. The 3A.61 implementation is an offline evaluator only: no token minting, credential issuance, provider invocation, task dispatch or production mutation. Runtime broker and enforcement are future independently reviewed infrastructure.

## 26. ACAT 3A.62 — Cross-system evidence exchange

3A.62 defines a shared event contract across Cognitive, Research, Memory, Evolution, Alignment, Verification and external adapters. It composes with 3A.61 capability review and 3A.60 supply-chain evidence. The evaluator checks allowlisted source/target/type, correlation/idempotency, monotonic source sequence, classification, TTL and digest references. It does not create a message bus, deliver events, persist state or consume replay guards atomically. Existing approved services remain the transport/storage layer; no duplicate database, scheduler or event bus is introduced.


## 3A.63 — Adaptive Cognitive Orchestration

The next layer composes 3A.56 task DAGs, 3A.61 least-privilege capability declarations and 3A.62 evidence envelopes into an offline route proposal. The evaluator filters satellites by declared capability and data classification, binds trust/health/benchmark report digests, compares quality/latency/cost on a Pareto frontier, enforces task deadlines and aggregate ceilings, and returns route_proposal_ready_for_human_review / hold / quarantine. A non-unique frontier is held; no automatic winner is selected. This is not a scheduler, broker, model registry, event bus or executor. GitHub remains source/CI, Pages remains preview surface, Workers remain a separate unresolved execution surface, and Supabase remains the existing data surface. No new infrastructure is introduced.


## 3A.64 — Verified Evolution Loop

This layer closes the evidence-based improvement cycle across Cognitive, Research, Verification, Evolution, Alignment and Memory satellites. It consumes pinned experiment manifests and supplied observations; enforces task-level train/holdout separation and full strategy coverage; computes per-cohort accuracy, Brier, latency and cost; selects only a unique training Pareto candidate; then tests it against the existing baseline on untouched holdout data under predeclared guardrails. A pass creates a human-review candidate only. No online learning, model/prompt/policy mutation, live routing, Memory/DB write, provider call, dispatch or authority change is permitted. Q-Branches remain isolated strategy hypotheses evaluated under identical conditions. Existing GitHub, Cloudflare and Supabase surfaces are reused; no new registry, scheduler, database or provider gateway is introduced.


## 27. ACAT 3A.65 — Federated Intelligence Observatory

3A.65 composes supplied evidence snapshots into a read-only federation health and quality report. It covers Cognitive, Research, Memory, Evolution, Alignment, Verification, Orchestration and Infrastructure; correlates status, alignment, evidence freshness, incidents, task success, factual accuracy, calibration, regression, P95 latency and cost. It preserves source attribution and reporting windows, treats missing data as unknown, and fails closed on malformed identity/digest/metrics. Stale, degraded, unavailable or drifted signals hold for human review. The evaluator is not a telemetry backend, event subscriber, alert dispatcher, incident manager or remediation runtime. It reuses existing approved GitHub, Cloudflare and Supabase surfaces without creating duplicate infrastructure. All mutation/execution authority remains false.


## 28. ACAT 3A.66 — Federated Runtime Coordination

3A.66 defines an adapter readiness and compatibility contract across existing GitHub, Cloudflare Pages/Workers, Supabase and approved external AI surfaces. It binds protocol/schema versions, capability/scope declarations, classification ceilings and trust/health/observability evidence. This composes 3A.61 capability policy, 3A.62 evidence exchange, 3A.63 route proposals and 3A.65 observability. The evaluator is offline: it does not perform handshakes, establish sessions, issue credentials, poll endpoints, dispatch work or deliver events. A structurally coherent contract is only eligible for human review, not evidence that a service is live. Existing infrastructure is reused; no duplicate gateway, service mesh, database, queue or scheduler is introduced.


## 12. 3A.67 — Federated Cognitive Mesh & Distributed Decision Intelligence

### Purpose

Compose the capabilities from 3A.61–3A.66 into an evidence-bound cognitive mesh: parallel Q-Branches, independent verification, preserved conflicts and explainable decision proposals.

### Logical flow

Human goal → task decomposition/classification → parallel Q-Branches → evidence-bound proposals → independent verification → conflict/dependency analysis → calibration/risk/policy gates → decision proposal → human review → separately authorized execution.

### Proposal protocol

Each proposal has a stable ID, satellite identity, falsifiable hypothesis, claims, evidence references, assumptions, limitations, uncertainty and bounded cost/latency metadata. Evidence includes source identity, provenance digest, timestamp, classification and support/refute/context relation. Reviews include reviewer identity, independence group, verdict, confidence and evidence references. Shared evidence lineage does not count as independent corroboration.

### Decision semantics

- decision_proposal_ready_for_human_review: eligible for human consideration only; not truth, promotion or execution authorization.
- hold: missing/stale evidence, insufficient independent review, unresolved conflict or unknown classification.
- quarantine: malformed schema/identity/digest, duplicate IDs, invalid confidence/relation or classification escalation.
- Majority vote never overrides evidence quality, independence, provenance or uncertainty.

### Boundaries

Offline deterministic evaluator only. No network calls, provider invocation, dispatch, credentials, Memory/DB writes, route/policy/trust/permission/budget changes, remediation, merge or deployment. Any execution layer requires a separate design and explicit approval.

### Metrics

Proposal coverage, evidence completeness, independent-review ratio, conflict detection/retention, calibration error, false-accept/false-hold, decision latency, cost per task, regression rate and human override rate. Publish metrics only with denominator and provenance; unknown is not zero.


## 3A.68 — Federated Learning & Adaptive Skill Transfer

### Learning boundary

ACAT may refine and transfer inspectable skill artifacts: prompts, procedures, rubrics, adapters, code modules, workflow templates and documentation. This stage does not train or mutate foundation-model weights, copy model identity/hidden state, transfer credentials or expand permissions.

### Evaluation contract

A candidate must identify its source cognitive-mesh proposal, source evidence, artifact type and digest, immutable baseline, train and holdout dataset IDs, sample counts, benchmark digest and reproducibility/test attestations. Train and holdout sets must be nonempty and disjoint. The evaluator checks a predeclared minimum holdout improvement in task-success rate and non-regression guardrails for factual accuracy, calibration error, latency and cost per task. Missing or invalid values are never silently coerced to zero.

### Decisions

- skill_candidate_eligible_for_human_review: all declared structural, provenance, reproducibility, holdout and guardrail checks pass.
- hold: incomplete evidence, unknown metrics, insufficient sample sizes, absent tests, or improvement below the declared threshold.
- quarantine: malformed identity/digest, invalid metric ranges, train/holdout leakage, duplicate IDs or unsupported artifact type.

Eligibility is not promotion. Human approval, compatibility review, sandbox validation, supply-chain attestation and rollback proof remain separate gates. No automatic installation, execution, Memory write, provider dispatch or permission change occurs.

### Feedback loop

Verified task outcomes may become labelled benchmark evidence only after provenance, privacy classification, retention and human-admission checks. Negative outcomes and reviewer overrides remain in the evaluation record; they are not discarded to inflate success rates. Strategy updates are compared against a pinned baseline and monitored for regressions across cohorts.


## 3A.69 — Federated Cognitive Memory & Verified Experience Consolidation

### Memory model

Represent experience as immutable, typed records: observation, claim, hypothesis, decision, strategy, outcome or correction. Each record carries a stable ID, source satellite, event time, capture time, provenance digest, evidence references, classification, validity interval and explicit uncertainty. A claim is not promoted to fact merely because it is repeated or recent.

### Consolidation evaluator

The offline evaluator checks record identity uniqueness, supported type/classification, timestamp validity, provenance digest, evidence references, confidence bounds, validity interval, supersession references and conflict links. Contradictory claims are retained together and surfaced as unresolved; source lineage overlap is not independent corroboration. Expired records are marked stale, not erased. Superseded records remain addressable.

### Decisions

- `memory_consolidation_proposal_ready_for_human_review`: all records and relationships are structurally valid; no unresolved safety or privacy gate remains.
- `hold`: missing evidence, provenance, timestamps, retention declaration, or unresolved conflict requiring adjudication.
- `quarantine`: malformed IDs/digests, invalid classification, impossible timestamps, duplicate IDs or broken graph references.

The evaluator never writes Memory, a database, a vector store or a provider. Review eligibility is not admission. Persistent updates require a separate privacy/retention review, human approval, versioned snapshot and rollback proof.

### Memory lifecycle

Capture → classify → provenance-check → deduplicate → link evidence → detect contradiction/supersession → evaluate freshness/retention → human review → versioned admission → monitor → correct or expire. Corrections append new records and preserve prior versions. Deletion/retention requests follow the applicable privacy policy and are not implemented by this offline evaluator.

### Design principles

- Evidence over repetition; source independence over vote count.
- Uncertainty is explicit; missing values are not zero.
- Preserve contradictions until adjudicated; never silently overwrite.
- Memory is useful only when provenance, freshness, access boundaries and rollback are inspectable.


## 3A.70 — Federated Market Intelligence & Governed Live Trading

### Federated market loop

Read-only market feeds → source/provenance normalization → parallel research Q-Branches → independent signal verification → deterministic portfolio/risk evaluation → paper/shadow comparison → human approval → isolated execution gateway (future separately approved capability) → exchange reconciliation → immutable audit evidence.

### Trust boundaries

Market-data providers do not receive account credentials. Research agents do not receive order permissions. Risk evaluation is deterministic and independent of the strategy author. Execution credentials, if ever approved, are held outside model context and scoped to one venue/account and minimum trading permissions. The kill switch is independent from agent orchestration.

### Mode separation

Research, backtest, paper, shadow, live-ready and live execution have distinct capability contracts. The offline evaluator only validates a supplied snapshot. A live-ready result does not contact an exchange or dispatch an order. Any live execution implementation requires separate security review, failure-injection tests, reconciliation proof and explicit owner approval.

### Promotion gates

Promote only with reproducible out-of-sample evidence, net-of-fees and funding evaluation, drawdown/exposure guardrails, calibration, slippage monitoring, duplicate-order prevention, kill-switch tests and human review. Historical returns alone are insufficient.


## 3A.71 — Federated Paper Trading & Strategy Benchmarking

The market-intelligence federation now has a deterministic paper-evaluation lane: pinned trade snapshots → normalized assumptions → adverse fill-cost simulation → gross/net metrics → drawdown → human review. Competing strategy branches must share the same dataset and cost model. Preserve negative results and regime-specific degradation; do not infer future performance from synthetic fixtures or a single historical window. The evaluator is offline-only and cannot access exchange/account endpoints, credentials, create orders, persist portfolio state, change risk policy or enable Live execution. Next: portfolio-level exposure and capital-allocation stress testing.


## 3A.72 — Federated Portfolio Risk & Capital Allocation

A portfolio risk plane sits between strategy research/paper evaluation and any future execution gateway. It evaluates pinned exposure snapshots against explicit leverage, concentration, daily-loss, drawdown and stress limits. It reports remaining headroom and deterministic reason codes; it does not allocate or move capital. Research Q-Branches cannot author or override risk policy. Missing inputs hold/quarantine rather than being coerced to zero. The evaluator is offline and has no exchange, account, credential, order, portfolio-write or live-mode authority. Next gate: a separately reviewed exchange adapter and reconciliation contract.


## 3A.73 — Federated Exchange Adapter & Reconciliation Contract

A normalized adapter boundary separates market-data ingestion, order-intent validation, execution-event reconciliation and any future exchange gateway. The current implementation is an offline deterministic contract evaluator: it validates a simulated-only order snapshot, venue precision/minimum-notional constraints, quote freshness, idempotency identity and ordered lifecycle events. It detects duplicate/replayed or out-of-order events, impossible state transitions, overfills, price-limit breaches and fee inconsistencies. It reports a reconciled state and remaining quantity for human review.

This stage does not connect to an exchange, request credentials, inspect accounts, submit/cancel/replace orders, move funds or enable Live mode. Read-only market data may be supplied by a separate Market Data Satellite, but must retain source, venue, event time, capture time and freshness. A future live gateway is a distinct trust domain and requires independent security review, testnet and shadow evidence, hard risk ceilings, manual arming, an independently enforced kill switch, reconciliation proof and explicit owner approval.


## 3A.74 — Live Trading Governance & Bounded Pilot Readiness

The live-trading lane is a separate governance plane, not a switch available to strategy agents. It consumes verified evidence from testnet, paper/shadow replay, exchange reconciliation and portfolio risk controls. It checks least-privilege access design, disabled withdrawals, external secret storage, IP restrictions where supported, per-order and aggregate exposure caps, daily-loss/drawdown limits, stale-data and slippage stops, rate-limit/outage handling, independent kill switch, manual arming, immutable audit and incident/rollback procedures.

The evaluator is offline and produces only a bounded-pilot proposal for human review. It cannot create credentials, access accounts, enable live mode, arm an execution gateway, submit/cancel/replace orders or move capital. Owner approval must be explicit, scoped, time-bounded and separate from this technical readiness report.


## 3A.75 — Federated Market Data Streaming & Deterministic Event-Time Replay

The Market Data Satellite is a read-only evidence producer. Each event carries venue, symbol, source identity, source sequence, immutable event ID, event time and capture time. The replay evaluator validates event identity and source ordering, detects sequence gaps, late arrivals, stale capture lag, duplicates and malformed quote/trade values. It applies bounded-lateness semantics, sorts accepted events by a stable event-time/sequence/identity key and derives deterministic OHLCV bars from trade events while preserving quote observations.

Replay output includes canonical event and bar digests, counts, freshness and integrity findings. Missing sequence ranges or events beyond the configured lateness bound cause a hold; malformed identities, duplicate IDs/sequences, impossible timestamps or invalid prices quarantine. The evaluator never invents missing ticks, interpolates prices or treats absent data as zero. A deterministic replay is an evidence artifact for strategy evaluation, not a claim that simulated fills match real execution.

This stage is offline and fixture-driven. It does not open exchange streams, poll REST endpoints, access accounts or credentials, create orders, alter portfolio/risk state, write Memory/DB, enable Live mode or arm an execution gateway. A future read-only provider adapter must be separately permission-scoped and audited; live execution remains a distinct trust domain governed by 3A.74.


## 3A.76 — Federated Paper Execution Simulation & Fill Quality Benchmarking

The Paper Execution Satellite consumes a pinned, validated market-event set and hypothetical order intents. It deterministically simulates market and limit order interaction with observed top-of-book quotes, quote depth, configured participation caps, strategy latency, order expiry, spread-based slippage ceilings, partial fills and fees. Shared quote liquidity is consumed once across orders in deterministic priority order, preventing multiple strategies from claiming the same displayed quantity.

Each order result includes lifecycle status, fills, average fill price, filled and remaining quantity, notional, fees and modeled spread cost. The report binds the exact market-event digest and simulation configuration. Missing or stale quote evidence holds the run; malformed identities, duplicate sequences, invalid order parameters or impossible prices quarantine.

This is deliberately a conservative top-of-book model, not a full exchange matching engine. It does not model hidden liquidity, queue position, market impact beyond observed spread, adverse selection, exchange-specific matching priority or guaranteed fills. Those assumptions must remain visible in benchmark comparisons.

The runtime is offline and simulated-only. It does not connect to exchange order APIs, access accounts or credentials, create/cancel/replace real orders, transfer funds, mutate portfolio/risk state, write Memory/DB, enable Live mode or arm an execution gateway. Live pilot authorization remains separate under 3A.74.


## 3A.77 — Federated Read-Only Exchange Market Data Adapter

ACAT adds a read-only exchange market-data boundary between external venues and internal Paper/Shadow satellites. The adapter contract normalizes exchange snapshots but preserves venue-native identity, symbol, exchange update/event time, capture time, source sequence/update ID, raw payload digest, and symbol trading status. It validates best bid/ask, quantities, precision/filters and freshness before snapshots can enter the replay or paper-simulation pipeline.

The initial implementation is a deterministic offline contract validator with fixture-based tests. Connected read-only market-data tools may supply snapshots for controlled research, but this repository stage does not create a persistent streaming daemon, WebSocket session, account session or credential store. REST polling and event-stream transport are separate deployment capabilities and must be explicitly provisioned and monitored.

Data flow: Exchange Read-Only Source → Adapter → Raw Evidence Envelope → Integrity Gate → Event Journal/Replay → Paper/Shadow → Risk/Verification → Human Review.

Live Execution is a separate trust domain. No read-only adapter can reach the order gateway. No API key, account data, order placement, cancellation, replacement, funds transfer, portfolio mutation or Live arming is implemented here. Missing/stale evidence holds; malformed or contradictory evidence quarantines.


## 3A.78 — Federated Market Event Stream & Deterministic Replay

Поток публичных рыночных событий отделён от торгового исполнения. Envelope сохраняет venue, symbol, source/event identity, sequence/update ID, event-time и capture-time, тип события, payload digest и версию схемы. Валидатор обнаруживает повторные event IDs, дубли sequence, пропуски, нарушение порядка, stale events, heartbeat timeout и переполнение ограниченного буфера.

Reconnect/backfill — процедура сверки диапазона sequence и повторного воспроизведения, а не разрешение игнорировать пробелы. Невосстановленный gap переводит поток в hold; противоречивые или некорректные события — в quarantine. Replay детерминирован и привязан к digest исходного набора и параметрам окна.

Граница этапа: PR 3A.78 реализует offline contract/evaluator, fixtures и CI. Он не разворачивает постоянный WebSocket consumer и не подтверждает SLA потока. Paper/Shadow получает только события со статусом stream_ready_for_paper_shadow_review. Ни один event stream не имеет права вызывать order API или менять торговые полномочия.


## 3A.79 — Federated Paper/Shadow Strategy Runtime

Verified, ordered public market-event windows feed parallel, predeclared Q-Branches. The initial offline runtime compares momentum and mean-reversion research algorithms against the same pinned quotes, costs and quantity assumptions. Signal calculation uses only an earlier prefix; hypothetical entry and exit occur on subsequent events to avoid look-ahead leakage. Reports preserve each branch, signal, simulated prices, gross/net PnL, fee assumptions and deterministic digests. No automatic winner or strategy promotion is allowed.

This evaluator is synthetic/offline. It is not a deployed continuous strategy service, not a guarantee of fills and not investment advice. No account data, credentials, order endpoints, capital, portfolio writes or Live activation are in scope.


## 3A.80 — Federated Live Execution Gateway & Independent Authorization Barrier

Execution is a separate least-privilege capability boundary. A strategy may propose an intent but cannot approve or dispatch it. The offline gate binds owner, independent risk and security approvals to the exact intent digest, checks TTL, environment, symbol/side/type allowlists, notional/position/daily-loss ceilings and kill-switch state. Production is held for a separate bounded pilot gate. The 3A.80 evaluator only emits a deterministic review report; it has no credentials, exchange client, signing capability or order-dispatch path.
---

## ACAT 3A.81 — Federated Paper-to-Testnet Admission

The Paper-to-Testnet Promotion Evidence Gate reconciles six independently produced evidence classes before any venue-specific testnet configuration is considered:

1. Paper ledger and reconciliation.
2. Normalized market-feed evidence.
3. Market-stream sequence/freshness integrity.
4. Paper/Shadow strategy comparison.
5. Testnet lifecycle conformance simulation.
6. Independent Live authorization barrier.

Evidence must be bound to immutable commit IDs, freshness windows and successful check maps. Missing, stale, failed or contradictory evidence results in hold/quarantine. A positive result grants only eligibility for a human-reviewed testnet configuration step; it does not grant venue connectivity, credentials, signing or order-dispatch authority.

The federation is intentionally asymmetric: data/research/strategy satellites can publish evidence and intent proposals, while only a separately governed execution boundary may evaluate authority. No satellite can mint its own approval, promote its own strategy, or inherit another satellite's credentials or permissions.

**Current execution state:** Paper and Shadow components remain development/CI evaluators rather than an activated unattended production trading service. The venue-specific Testnet adapter is not connected. Live execution remains disabled. Supabase tenant isolation/RLS and durable portfolio persistence remain prerequisites for user-specific production records.

**Evolution rule:** automate collection, validation, replay, comparison, health reporting and draft change proposals; require independent review for strategy promotion, venue selection, secret provisioning, database policy changes and production execution.
---

## ACAT 3A.82 — Provider-Neutral Execution Adapter Contract

The execution core now has a provider-neutral lifecycle contract so exchange-specific adapters can be added without coupling the strategy layer, independent Risk Authority or portfolio ledger to one venue SDK.

The contract models submit/accept/fill/cancel/reject/expire/uncertain states, monotonic event sequencing, payload-bound idempotency, cumulative fill/fee accounting and timeout recovery. A timeout is never treated as proof that an order was not accepted: the trace must query/reconcile first, and a retry must reuse the same client order identifier. Transfers, withdrawals and Live capabilities are structurally false.

The contract is an offline evaluator only. It makes no network requests and cannot submit or cancel orders. Provider selection remains an explicit owner decision. Testnet credentials, if later approved, belong only in a secret manager; no credentials belong in source code, issue comments or chat.

This stage advances autonomous interoperability: satellites exchange normalized, correlated, verifiable events, while authority remains separated. Strategy proposes, Risk Authority decides, adapter translates only approved intent, ledger reconciles, observability correlates, and the human owner governs venue selection and production promotion.


## 3A.83 — Federated Autonomy Control Plane

ACAT adds a common evidence rendezvous across market data, strategy, Paper, Risk, execution adapter, reconciliation and observability. Each satellite publishes a commit-pinned, digest-bound evidence envelope under a shared correlation ID. The control plane validates completeness and provenance, propagates hold/quarantine states and emits only a human-review state. It does not grant execution permissions.

Autonomous collaboration is bounded to read-only collection, normalization, replay, simulation, comparison, evidence packaging, CI and alerts. Strategy cannot approve itself; market-data providers cannot access account credentials; Risk cannot be bypassed by an orchestrator; an execution adapter cannot infer Live authority from a successful Paper report. Uncertain order state requires query and reconciliation before retry with the same client order identity.

Paper/Shadow is the priority operating lane, but production activation requires a persistent runtime, durable tenant-isolated ledger, operational monitoring and recovery evidence. Live is a distinct trust domain requiring explicit venue approval, trade-only credentials in an approved secret manager, independent human approvals, point-of-execution risk validation, kill switch, reconciliation and incident drills. Transfers and withdrawals remain disabled.

Q-Branches are parallel, versioned hypotheses evaluated on identical pinned evidence and common benchmarks. Verified artifacts may be reused with provenance and regression tests; model identity, weights, credentials, trust roots and permissions are never replicated. This is controlled software evolution, not autonomous model self-modification.

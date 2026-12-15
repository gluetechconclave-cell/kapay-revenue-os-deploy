# ACAT 3A.11 — Capability Federation & Adaptive Integrations

**Дата проверки:** 2026-12-14  
**Режим:** read-only provider inspection + deterministic local normalization + offline tests.  
**Production mutations:** none.  
**Ветка:** `docs/acat-evolution-core-2026-12-14`.

## 1. Назначение

3A.11 переводит ACAT от каталога интеграций к федерации возможностей. Соседние системы не должны напрямую наследовать права, секреты или внутренние схемы друг друга. Они публикуют ограниченные, версионированные capabilities и доказательства результата через общий контракт.

Цель — дать проекту один способ описывать наблюдение из разных источников, сопоставлять версии, фиксировать происхождение, сравнивать кандидатов и принимать решение о следующем действии без смешения полномочий.

## 2. Что добавлено

### Read-only Capability Evidence Adapter

Файл: `scripts/acat-capability-adapter.rb`  
Тесты: `tests/acat-capability-adapter-test.rb`  
JSON Schema: `docs/schemas/acat-capability-evidence.schema.json`

Адаптер принимает JSON snapshot, полученный доверенным control plane, и нормализует только allowlisted metadata в стабильный envelope:

```json
{
  "schema": "acat.capability_evidence",
  "schema_version": 1,
  "provider": "github | cloudflare | supabase",
  "resource": "provider-specific resource",
  "observed_at": "ISO-8601 timestamp",
  "status": "observed",
  "facts": {},
  "evidence_digest": "sha256:<64 lowercase hex>"
}
```

Свойства:
- deterministic canonical JSON и SHA-256 fingerprint;
- provider/resource allowlist;
- ограничение размера коллекций;
- только scalar metadata и разрешённые поля;
- неизвестные поля, credentials, source code, personal data и connection strings не переносятся;
- не делает HTTP-запросов, не читает secrets и не меняет ресурсы;
- статус остаётся `observed`: успешное чтение не означает `connected`, `tested` или `production_approved`.

CLI:
```bash
ruby scripts/acat-capability-adapter.rb < snapshot.json
ruby tests/acat-capability-adapter-test.rb
```

Поддерживаемые resource contracts v1:
- GitHub: `repository`, `workflow_runs`;
- Cloudflare: `worker`, `pages_deployment`;
- Supabase: `project`, `schema`, `edge_functions`, `migrations`.

Provider API calls остаются в авторизованном control plane. Этот адаптер — нормализатор evidence, а не новый универсальный API proxy и не место хранения credentials.

## 3. Live inventory — подтверждённые наблюдения

### GitHub
- Repository: `gluetechconclave-cell/kapay-revenue-os-deploy`.
- Source branch для 3A: `docs/acat-evolution-core-2026-12-14`.
- Ветка содержит действующий Registry Validator, Event Contract Harness и GitHub Actions validation workflow.
- 3A.11 добавляет adapter contract tests в тот же workflow; новый отдельный CI pipeline не создаётся.

### Cloudflare
- Повторно прочитаны Pages deployments и архитектурные схемы четырёх существующих Workers.
- Pages Preview для проверяемого SHA `26769e2a7cfd2f7b0d32a02ba536cc739cdd8531` завершился успешно: `https://d807403e.kapay-revenue-os.pages.dev`.
- Существующие Worker diagrams получены через Cloudflare API. Они являются конфигурационными снимками, а не доказательством трафика или бизнес-взаимодействия.
- `saas-admin-template` имеет собственные D1/Workflow bindings; эти ресурсы не включаются в KAPAY и не становятся общей базой.
- Crypto Worker остаётся отдельным risk domain. Не направлять через него KAPAY customer data или коммерческие операции.
- Никаких Worker, binding, route, cron, secret или observability settings не изменялось.

### Supabase
- Проект `kapay-revenue-os` отвечает со статусом `ACTIVE_HEALTHY`, PostgreSQL 17.12.
- Live metadata inventory прочитан: public tables, RLS flags, columns/FK summaries, Edge Functions и migration ledger.
- Обнаружены две активные Edge Functions: `affiliate-click` v1 и `affiliate-postback` v2; обе с `verify_jwt=false`. Это наблюдение, не одобрение их публичного использования.
- Migration ledger содержит 20 записей. Development branch `main` остаётся `MIGRATIONS_FAILED`; preview project reported `ACTIVE_HEALTHY`.
- Issue scan вновь показывает leaked-password protection disabled и multiple permissive SELECT policies для `affiliate_payout_routes`.
- CRM accounts/contacts ownership and SELECT-policy blocker из 3A.9/3A.10 остаётся открытым.
- Ни SQL writes, ни Edge Function invocations, ни auth/secret changes не выполнялись.

### Other satellites
Admitad, Rewardful, Telegram, Google Workspace, n8n/Apps Script и внешние AI providers остаются candidate integrations до подтверждения владельца, environment, scopes, auth method, contract tests и end-to-end evidence. Наличие кода, названия в документации или доступного API не равно подключению.

## 4. Capability lifecycle

`DISCOVERED → OBSERVED → CONFIGURED → CONNECTED → TESTED → PRODUCTION_APPROVED`

Каждый переход требует отдельного доказательства:
- `discovered`: resource/API найден;
- `observed`: read-only metadata успешно получены и нормализованы;
- `configured`: non-secret configuration подтверждена;
- `connected`: authenticated handshake проверен в нужной среде;
- `tested`: adapter contract и негативные сценарии прошли;
- `production_approved`: security, data owner, budget, rollback и explicit approval подтверждены.

Нельзя автоматически повышать статус на основании HTTP 200, наличия Worker deployment или зелёной сборки.

## 5. Федерация API: общие правила

1. **Capability-first:** маршрутизировать по функции, а не по бренду провайдера.
2. **Source-of-truth:** каждый домен сохраняет собственную систему истины; не дублировать CRM/финансы в сторонних хранилищах.
3. **Least privilege:** read-only scope по умолчанию; write scope отдельный и точечный.
4. **Tenant/direction boundaries:** межнаправленное взаимодействие только по явному контракту.
5. **Schema evolution:** версия envelope и provider adapter независимы; breaking changes проходят compatibility suite.
6. **Idempotency:** at-least-once delivery + stable key + conflict quarantine; не обещать exactly-once без транзакционного доказательства.
7. **Resilience:** bounded retry для transient failures, rate-limit awareness, circuit breaker, dead-letter/reconciliation.
8. **Privacy:** минимизация полей, redaction до логирования, отдельные retention policies.
9. **Cost governance:** бесплатный маршрут предпочтителен; никаких silent paid fallbacks.
10. **Release evidence:** exact SHA, CI, preview, owner approval и rollback.

## 6. Assistant Collaboration Layer — моя инженерная роль

Я выступаю не владельцем интеграций и не автономным оператором production, а координационным интеллектуальным слоем:

- разбираю намерение пользователя на capability;
- сопоставляю API и доступные адаптеры;
- выбираю минимально достаточный provider/tool path;
- нормализую ответы и проверяю provenance;
- формирую тесты, fixtures и альтернативные реализации;
- сравниваю варианты по качеству, задержке, надёжности, приватности и стоимости;
- документирую причины выбора и отказа;
- предлагаю обратимые изменения и запрашиваю approval там, где меняются полномочия или состояние.

Это не утверждение о сознании, самостоятельных желаниях, модификации весов модели или возможности автономно копировать себя. Улучшение означает совершенствование внешнего контура: схем, адаптеров, evals, prompts, tool routing, redaction, observability и runbooks.

## 7. Quantum replication — безопасная инженерная интерпретация

Параллельные candidate branches моделируют «квантовые» варианты:
- **A — lean:** минимум изменений и стоимости;
- **B — resilient:** максимальная безопасная автоматизация;
- **C — scale:** расширяемость и репликация по направлениям.

Все варианты получают одинаковые synthetic fixtures и acceptance tests. Победитель выбирается по измеримым результатам и переносится после review. Не копируются credentials, PII, production state или права доступа. Ветви не получают самостоятельного доступа к production.

## 8. Release gates и ограничения

- CRM multi-tenant остаётся NO-GO до ownership design и negative RLS tests.
- Affiliate ingress не активировать до совпадения live schema/auth contract.
- Financial postback не активировать до atomicity, replay, concurrency и reconciliation tests.
- Provider schedulers не включать без подтверждённых runtime, secrets и OAuth evidence.
- Не восстанавливать migration ledger вымышленными SQL файлами.
- Не переносить D1/Workflow из соседних Worker без ownership и data-boundary review.
- Не создавать новые paid resources и не менять production settings без explicit approval.

## 9. Следующий шаг 3A.12

1. Подключить GitHub repository/CI snapshots к evidence envelope на уровне read-only orchestrator.
2. Сформировать такой же sanitized snapshot для Cloudflare Pages/Workers и Supabase metadata.
3. Добавить freshness/expiry policy, drift comparison и evidence history.
4. Провести adapter contract review и проверить JSON Schema в CI.
5. Только после этого рассматривать event routing между сателлитами; сначала preview + synthetic events.
6. Не включать production write capabilities без отдельных gate decisions.

**Результат 3A.11:** первый исполняемый, тестируемый read-only evidence normalizer добавлен в существующий ACAT contract pipeline. Он не заменяет провайдеров и не расширяет production authority; он делает их наблюдения сопоставимыми и проверяемыми.

**Evolution is not a claim. Evolution is a verified result.**

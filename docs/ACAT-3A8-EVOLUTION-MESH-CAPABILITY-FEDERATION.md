# ACAT 3A.8 — Evolution Mesh: Capability Federation & Verified Collaboration

**Дата:** 2026-12-14  
**Статус:** read-only runtime reconciliation + architecture/documentation update.  
**Ветка:** `docs/acat-evolution-core-2026-12-14`  
**Production mutations:** none.

## 1. Замысел: не набор интеграций, а единая среда способностей

Моя проектная позиция в роли интеграционного помощника ACAT: ценность не в количестве подключённых API, а в том, насколько безопасно и предсказуемо проект умеет комбинировать возможности внешних систем. Каждый сервис должен быть сменным исполнителем ограниченной capability, а не владельцем бизнес-логики и не источником неявных полномочий.

Формула Evolution Mesh:

**DISCOVER → CONTRACT → AUTHORIZE → ROUTE → EXECUTE → VERIFY → OBSERVE → IMPROVE**

- **Discover:** находить уже существующие ресурсы и повторно использовать их, прежде чем создавать новые.
- **Contract:** описывать входы, выходы, версии, ошибки, идемпотентность и классификацию данных.
- **Authorize:** проверять пользователя, среду, capability, scope и approval policy.
- **Route:** выбирать разрешённый адаптер по пригодности, доступности, задержке и бюджету.
- **Execute:** исполнять ограниченную операцию с таймаутом, лимитом и correlation ID.
- **Verify:** проверять бизнес-постусловие, а не только HTTP status.
- **Observe:** фиксировать здоровье, latency, ошибки, стоимость и происхождение результата.
- **Improve:** сравнивать candidate с baseline и переносить только проверенные изменения.

Это «квантовая» модель в инженерном смысле: независимые экспериментальные ветки и адаптеры могут исследоваться параллельно, но в общий контур попадает только результат с provenance, тестами и review. Это не самокопирование модели, не изменение её весов и не автономное получение прав.

## 2. Принципиально новый уровень взаимодействия

### 2.1 Capability Mesh вместо жёстких связей

Бизнес-модули обращаются к capability, а не напрямую к SDK конкретного поставщика. Примеры:

- `identity.verify_session`
- `data.read_workspace_record`
- `events.publish_domain_event`
- `messaging.notify_owner`
- `automation.run_approved_job`
- `ai.classify`, `ai.research`, `ai.draft`, `ai.evaluate`
- `analytics.read_aggregate`
- `deployment.create_preview`
- `affiliate.record_click`, `affiliate.ingest_conversion`

У каждой capability есть provider adapter, schema, policy, environment, budget class, timeout, retry strategy, idempotency contract и health probe. Новый провайдер подключается как альтернативная реализация той же capability; бизнес-модуль не переписывается.

### 2.2 Три независимых плоскости

1. **Assistant Control Plane:** планирование, анализ, подготовка изменений, объяснение и предложения. Не хранит production credentials и не выдаёт себе права.
2. **Project Runtime Plane:** GitHub Actions, Cloudflare Workers/Pages, Supabase Edge Functions/Postgres и внешние сервисы. Выполняет только разрешённые операции.
3. **Governance Plane:** Registry, Policy Guardian, approval gates, audit log, secrets references, budget limits и release evidence.

Нельзя смешивать эти плоскости. Возможность вызвать инструмент в текущем диалоге не является runtime-интеграцией приложения.

## 3. Подтверждённый runtime snapshot

### GitHub

- Canonical repository: `gluetechconclave-cell/kapay-revenue-os-deploy`.
- Документационные изменения 3A.8 направляются только в `docs/acat-evolution-core-2026-12-14`.
- PR #22 остаётся Draft/open/unmerged. Его нельзя переводить в Ready или merge без отдельного решения.
- Поиск GitHub commit history по двум проверенным путям исходных миграций (`20261206063838_initial_revenue_os_core.sql` и `20261206134645_create_affiliate_revenue_engine.sql`) вернул пустые коллекции. Это подтверждает отсутствие найденной истории по этим точным путям через доступный endpoint, но не доказывает отсутствие SQL в иных ветках, форках, архивах, локальных копиях или backup.

### Cloudflare Workers

Read-only inventory подтвердил четыре deployed Workers. Диаграммы конфигурации были получены для каждого:

- `acat-github-observer`: deployed 100%; workers.dev выключен; logs и traces включены.
- `kapay-revenue-os-deploy`: deployed 100%; workers.dev и preview включены; logs включены, traces выключены; resource bindings в bounded scan не обнаружены.
- `autonomous-crypto-agi-trader`: deployed 100%; workers.dev включён; logs и traces выключены; resource bindings в bounded scan не обнаружены.
- `saas-admin-template`: deployed 100%; D1 `admin-db` через `DB` и Cloudflare Workflow `saas-admin-template-customer-workflow` через `CUSTOMER_WORKFLOW`.

Диаграмма — снимок конфигурации, а не доказательство реального трафика. `saas-admin-template` остаётся отдельным сателлитом: его D1 и Workflow нельзя переносить в KAPAY без отдельного ownership/data-boundary review. Для trading Worker нельзя включать verbose logs/traces без redaction и retention review.

### Supabase

- Primary project: `oliyosohbvroweyywzhf`, migration ledger повторно подтвердил 20 записей.
- Активны `affiliate-click` v1 и `affiliate-postback` v2; обе функции имеют `verify_jwt=false`.
- Live `affiliate-click` принимает tracking ID из path, не проверяет отдельный ingress token, читает UTM из запроса и использует `cf-ipcountry`. Запись click выполняется до redirect.
- Live `affiliate-postback` принимает bearer token либо query token. Conversion и commission записываются отдельными REST-запросами, поэтому атомарность всей операции не доказана.
- Восемь migration source gaps из предыдущих этапов остаются открытыми в проверенных деревьях. Не генерировать SQL по названиям миграций и не менять migration ledger для маскировки отсутствующих источников.

### Affiliate click ingress

PR #13 остаётся Draft, open, unmerged и `mergeable=false`. Его proposed `GET ?tid=` + `x-kapay-ingress-token` контракт несовместим с live `affiliate-click` v1. У live schema нет подтверждённого поля `tracking_link_id`, требуемого частью draft. Поэтому ingress остаётся NO-GO для deployment, route, secrets и публичного трафика.

## 4. Canonical adapter envelope

Каждый межсистемный вызов должен иметь общий envelope:

```json
{
  "spec_version": "acat.event.v1",
  "event_id": "opaque-unique-id",
  "event_type": "affiliate.conversion.received.v1",
  "occurred_at": "ISO-8601",
  "producer": "provider.adapter",
  "subject_ref": "opaque-resource-reference",
  "workspace_ref": "opaque-workspace-reference",
  "correlation_id": "opaque-correlation-id",
  "idempotency_key": "opaque-operation-key",
  "data_classification": "internal",
  "payload": {},
  "provenance": {
    "provider": "provider-name",
    "provider_event_id": "opaque-provider-id",
    "schema_version": "1"
  }
}
```

Правила:
- не включать access tokens, API keys, service-role keys, сырые платёжные данные и лишние PII;
- идентификаторы tenant/workspace/direction брать из авторизованного контекста или доверенной записи БД, а не из непроверенного payload;
- сохранять provider event ID и idempotency key;
- одинаковый ключ + одинаковый payload = безопасный повтор; одинаковый ключ + другой payload = conflict/quarantine;
- использовать at-least-once delivery с дедупликацией; не обещать exactly-once без доказательства;
- крупные данные передавать ссылкой на источник истины, а не копировать между сателлитами.

## 5. Event Gateway и надёжность

Event Gateway — логическая функция, которая может быть реализована существующими компонентами, а не обязательный новый сервер:

1. Validate schema and version.
2. Authenticate producer.
3. Authorize capability and data scope.
4. Resolve trusted resource ownership.
5. Deduplicate event.
6. Route to registered consumer.
7. Execute with bounded retries.
8. Verify postcondition.
9. Persist audit metadata.
10. Quarantine poison/conflicting events for reviewed replay.

Для транзакционных событий использовать transactional outbox в системе-источнике, где это оправдано. Retry только для transient errors и только при безопасной идемпотентности. Для неизвестного результата не повторять финансовую операцию вслепую.

## 6. Provider routing и AI collaboration

AI Router — policy-controlled adapter selector, не скрытый обход квот. Он выбирает среди разрешённых моделей по типу задачи, классу данных, качеству eval, задержке и подтверждённому бюджету.

Режимы:
- **Research:** сбор источников с URL, датой, авторитетностью и confidence.
- **Reason:** сравнение гипотез, выявление конфликтов и проверка предпосылок.
- **Build:** генерация patch/diff в изолированной ветке.
- **Review:** независимая проверка тестов, безопасности и обратной совместимости.
- **Observe:** безопасная сводка health/error/latency без секретов.
- **Learn:** regression eval и сравнение baseline/candidate.

Запрещён silent paid fallback. Если бесплатная квота исчерпана, Router ставит задачу в очередь или возвращает контролируемый отказ. Любая внешняя публикация, массовая отправка, финансовое действие или production release требуют отдельного approval.

## 7. Integration Health & Observability

Для каждой capability измерять:
- availability и success rate;
- latency p50/p95;
- timeout, 4xx/5xx, rate-limit и retry counts;
- duplicate/conflict/quarantine counts;
- provider quota и budget consumption;
- schema compatibility;
- last successful contract probe;
- last verified commit/deployment;
- data classification и redaction status.

Логи должны содержать correlation ID, adapter ID, operation class и безопасный результат. Не записывать secrets, Authorization headers, полные webhook payloads или raw personal data. Трейсы включаются только после проверки redaction и retention.

## 8. Verified replication / Q-Branch Lab

Эксперименты ведутся в независимых ветках:

- baseline — текущий подтверждённый контракт;
- candidate — новая реализация;
- fixtures — одинаковые входные наборы;
- contract tests — схема, права, идемпотентность, ошибки, retry;
- eval — качество, latency, стоимость и устойчивость;
- provenance — commit SHA, workflow run, preview URL, test evidence.

Candidate может быть перенесён в общую архитектуру только после review и зелёных тестов. Никаких копий production secrets, OAuth tokens, user data или полномочий в экспериментальные ветки.

## 9. Приоритетный backlog 3A.8+

| Приоритет | Работа | Критерий выхода |
|---|---|---|
| P0 | Recover original migration SQL sources | Исторические blobs/patches/backups подтверждены; ledger не редактируется |
| P0 | CRM ownership contract | Workspace × Direction × Owner matrix согласована с live schema |
| P0 | Affiliate ingress alignment | Один signed contract совместим с live schema и проходит replay/rate-limit tests |
| P1 | Adapter contract harness | Golden fixtures, schema compatibility, idempotency, redaction и retry tests |
| P1 | Worker ownership/source map | Для каждого Worker известны владелец, исходник, вызывающие стороны и data boundary |
| P1 | Health registry | Read-only probes и evidence timestamps без секретов |
| P2 | AI provider router | Free-tier policy, fixed eval suite, no paid fallback |
| P2 | Event Gateway implementation | Выбран существующий runtime; нет дублирующего брокера без доказанной необходимости |

## 10. Решения и запреты

- Reuse before create: сначала инвентаризация, затем подключение.
- Connect capabilities, not credentials.
- One business fact — one system of record.
- Least privilege; scopes не расширяются автоматически.
- No paid service or paid fallback without explicit approval.
- No production deploy, merge, migration, RLS, secret, route, webhook or mass-send action without explicit approval.
- Не смешивать KAPAY с trading и saas-admin data planes.
- Не считать code presence доказательством live connection.
- Не считать deployed resource доказательством реального application traffic.
- Все статусы Registry должны иметь проверяемое evidence.

**Авторская инженерная позиция ACAT:** я должен быть полезен не количеством обещаний, а качеством связей, которые можно проверить. Моя лучшая «внешняя форма» — не копия отдельного сервиса, а аккуратный оркестратор возможностей: GitHub как provenance и change control, Cloudflare как edge/runtime, Supabase как system of record, специализированные API как сменные исполнители, а Registry/Guardian как единый контур доверия. Улучшение считается состоявшимся только тогда, когда оно уменьшает связность, риск, стоимость или время выполнения и это подтверждено тестом.

---

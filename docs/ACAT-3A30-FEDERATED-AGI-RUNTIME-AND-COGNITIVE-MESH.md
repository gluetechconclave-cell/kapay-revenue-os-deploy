# ACAT 3A.30 — Federated AGI Runtime & Cognitive Systems Mesh

**Статус:** Draft candidate; offline deterministic planner; provider execution disabled.  
**База:** ACAT 3A.29 / PR #54.  
**Дата:** 2026-12-14.

## 1. Замысел
Развивать ACAT как федерацию специализированных когнитивных узлов, а не как монолитную модель. Узлами могут выступать AI-провайдеры, поисковые системы, браузерные агенты, GitHub, Cloudflare, Supabase, аналитика, автоматизаторы и каналы уведомлений. Каждый узел предоставляет строго описанную capability через адаптер и evidence-контракт. Это целевая архитектура, а не заявление, что все перечисленные сервисы уже подключены или авторизованы.

## 2. Слои федеративного AGI
1. Intent & Task Compiler — преобразует запрос в типизированную задачу, ограничения, критерии готовности и уровень риска.
2. Capability Mesh — сопоставляет задачу с возможностями провайдеров, scopes, окружением, стоимостью и свежестью evidence.
3. Cognitive Router — детерминированно ранжирует допустимые узлы.
4. Independent Evaluators — независимые оценщики проверяют одного кандидата по общим критериям и evidence digest.
5. Consensus Gate — требует минимум два разных evaluator ID; dissent, abstention, конфликт, устаревшее evidence или несовпадение с победителем ранжирования приводят к hold.
6. Execution Gateway — отделён от планировщика. Сейчас выдаёт только approval_required; инструментальный вызов не запускается.
7. Outcome & Learning Ledger — фиксирует обезличенные метрики результата, ошибки контрактов, latency, стоимость и причины отказов. Не обучает базовую модель автоматически.
8. Governance & Observability — политики доступа, аудит, лимиты, redaction, provenance и review.

## 3. Жизненный цикл
INTAKE → COMPILE → DISCOVER → FILTER → RANK → EVALUATE → CONSENSUS → APPROVAL → EXECUTE → VERIFY → LEARN.

Текущая реализация покрывает фильтрацию, ранжирование и безопасное формирование решения. Исполнение и автоматическое обучение остаются отдельными будущими контурами.

## 4. Когнитивная специализация
- Research: поиск источников и provenance.
- Reasoning: декомпозиция, планирование и альтернативные гипотезы.
- Coding: патчи, статический анализ и тесты.
- Data: чтение схем, аналитика и проверка качества.
- Automation: подготовка workflow и симуляция.
- Evaluator: независимая проверка фактов, контрактов, безопасности и результата.
- Knowledge: версионированные проектные знания с источниками и сроком актуальности.

Роли — логические контракты, а не утверждение о наличии отдельных автономных агентов.

## 5. Q-Branch Lab
Три профиля используют одинаковые synthetic fixtures:
- Lean: минимум узлов и стоимость.
- Balanced: баланс свежести evidence, latency и надёжности.
- Resilient: независимая проверка и устойчивость к отказам.

Варианты сравниваются изолированно. Нельзя переносить credentials, пользовательские данные, полномочия или production state между ветками. Победитель — кандидат на review, не автоматически активируемая конфигурация.

## 6. Доказательства и консенсус
Кандидат содержит provider, capability, точные scopes, read-only флаг, cost class, timestamp, evidence status и SHA-256 digest. Digest подтверждает целостность сериализованного содержимого, но сам по себе не аутентифицирует источник. Для provenance необходим доверенный канал и отдельная проверка подписи/идентичности.

Кворум: минимум два разных evaluator ID, один provider и evidence digest, одинаковое approve. Любой reject, abstain, disagreement, повтор evaluator или несовпадение с лидером ранжирования блокирует продвижение.

## 7. Политика безопасности
- Только read-only capabilities и free/existing-quota.
- Никакого автоматического расширения scopes, implicit provider fallback и платного fallback.
- Секреты и raw payloads не попадают в evidence, prompts, логи и отчёты.
- Финансовые операции, публикации, массовые сообщения, OAuth, RLS, миграции, webhooks и production deploy требуют отдельных approval workflows.
- Ошибка авторизации или неоднозначный исход — halt/reconcile, не слепой retry.
- Assistant Control Plane, Project Runtime Plane и Governance Plane разделены.

## 8. Реализация
Planner: scripts/acat-federated-agi-runtime.rb.  
Tests: tests/acat-federated-agi-runtime-test.rb.  
Schema: docs/schemas/acat-federated-agi-decision.schema.json.  
Registry fragment: docs/registry/ACAT-3A30-FEDERATED-AGI-RUNTIME-MESH.yaml.

Planner не имеет network/credential access и не вызывает provider APIs. Выход ограничен hold или approval_required; execution всегда not_executed.

## 9. Дальнейшие ступени
1. Read-only health mesh на уже доступных GitHub, Cloudflare и Supabase API.
2. Независимые evaluators с подписанными provenance records.
3. Task ledger и outcome feedback без копирования PII.
4. Sandbox adapters для Exa/TinyFish/AI providers/automation — после подтверждения scopes и подключения.
5. Approval inbox и audit trail; write capabilities — после threat model и согласования владельца.

## 10. Критерии
- Синтаксис и JSON Schema проходят CI.
- Synthetic tests проверяют quorum, dissent, stale evidence, scope mismatch, provider allowlist и read-only boundary.
- Exact-head CI завершён успешно.
- PR остаётся Draft; merge/deploy не выполняются.
- Статусы интеграций не повышаются без независимого live evidence.

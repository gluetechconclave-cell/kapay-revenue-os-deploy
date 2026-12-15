# ACAT 3A.58 — Federated Runtime Attestation & Adaptive Resilience

**Статус:** Draft / offline evidence evaluator / shadow-only.  
**База:** 3A.57 Federated Runtime Safety & Shadow Execution.

## Назначение

3A.58 связывает заявленное состояние сателлитов, независимую проверку attestation references, свежесть heartbeat, capability conformance, фактические результаты маршрутизации и историю resilience в единый проверяемый пакет. Цель — обнаруживать расхождения между тем, что сателлит обещает, что ему назначено, и тем, что наблюдается в отчётах.

## Контур проверки

1. **Identity & attestation:** уникальность satellite ID, формат digest, issuer, независимый verifier и его положительное решение.
2. **Health freshness:** heartbeat не должен быть старше policy ceiling или находиться в будущем.
3. **Capability conformance:** observed capabilities не могут превышать declared/expected allowlist. Неожиданная capability ведёт к quarantine; отсутствующая ожидаемая capability — к hold.
4. **Route-vs-outcome:** выбранный маршрут должен ссылаться на аттестованный satellite; expected и actual outcome, latency и ceiling сравниваются.
5. **Adaptive resilience evidence:** наблюдаемое состояние circuit breaker (closed/open/half_open) сопоставляется с успешными recovery probes. Недостаточный half-open threshold — hold.
6. **Deterministic report:** canonical JSON + SHA-256 digest; причины сортируются, authority flags остаются выключенными.

## Интерпретация решений

- `runtime_attestation_resilience_coherent_for_human_review` — пакет внутренне согласован и может быть передан человеку на review.
- `hold` — недостаточно свежих/полных/согласованных данных либо обнаружен drift.
- `quarantine` — нарушение identity, неожиданные capabilities, security violation или недопустимое состояние.

Положительное решение не является подтверждением истины и не выдаёт runtime authorization.

## Межсистемное взаимодействие

- GitHub — versioned source, CI, PR lineage и evidence artifacts.
- Cloudflare Pages — preview surface; Cloudflare Workers — отдельный runtime/build surface. Успешная Pages публикация не подтверждает Workers Build.
- Supabase — существующий system of record; этот этап не создаёт таблиц и не пишет в БД.
- Cognitive / Research / Verification / Alignment / Memory / Evolution — логические сателлиты, обменивающиеся только контрактными evidence envelopes.
- Внешние AI/API/automation services подключаются через зарегистрированные capability-scoped adapters; никаких новых коннекторов, аккаунтов, event bus, scheduler или model registry этот этап не создаёт.

## Границы безопасности

Evaluator работает офлайн и не вызывает внешние системы. Он не выполняет health probes, не проверяет криптографические подписи, не запускает и не останавливает сателлиты, не переключает маршруты, не меняет circuit breaker, trust, permissions, budgets, policy или credentials. Attestation/verifier digests являются ссылками и не перепроверяются криптографически на этом этапе.

Реальный adaptive runtime потребует отдельного capability-enforced executor, подписанных attestation envelopes с проверкой ключей, durable event/idempotency store, независимого kill switch, circuit breaker с атомарными переходами, audit journal, cancellation propagation, secret isolation, security review и отдельного approval владельца.

## Критерии приёмки

- Все adversarial tests проходят.
- Stale/future heartbeat, duplicate identity, capability drift, route mismatch и invalid recovery evidence корректно классифицируются.
- Никаких сетевых вызовов, provider invocations, DB/Memory writes, execution, routing mutation или production changes.
- PR остаётся Draft; merge/deploy не выполняются автоматически.

 
## Дополнение: общий когнитивный стандарт ACAT

Роли моделей, coding agents, search/research providers и инфраструктурных сервисов описаны в `docs/ACAT-COGNITIVE-COLLABORATOR-CHARTER.md`. Этот документ является нормативным проектным ориентиром для всех последующих 3A-этапов: capability-scoped satellites, независимая проверка, Q-Branch comparison, human approval и перенос только проверенных артефактов.

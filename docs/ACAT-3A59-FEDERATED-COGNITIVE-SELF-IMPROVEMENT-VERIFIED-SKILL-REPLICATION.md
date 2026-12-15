# ACAT 3A.59 — Federated Cognitive Self-Improvement & Verified Skill Replication

**Статус:** Draft / offline evaluation / proposal-only.  
**База:** 3A.58 Federated Runtime Attestation & Adaptive Resilience.

## Цель

Создать проверяемый механизм передачи между когнитивными сателлитами ограниченных навыков и инженерных артефактов. Передача возможна только как кандидат на human review после одинакового benchmark, независимой оценки, раздельных train/holdout выборок и проверки регрессий.

## Skill artifact contract

Разрешённые типы: procedure, prompt_template, evaluation_rubric, code_module, adapter_spec, workflow_template, documentation. Каждый artifact содержит версию, digest самого артефакта, digest тестов, источник, benchmark digest, evaluation policy digest и целевые сателлиты.

Запрещено переносить: credentials/secrets, API keys/tokens, private keys, model weights, model/agent identity, trust roots, permissions, capabilities, execution authority, budget ceilings, OAuth scopes и системные политики. Неожиданное поле из denylist ведёт к quarantine.

## Q-Branch protocol

1. Независимые ветви получают одинаковый benchmark digest, skill artifact digest и acceptance policy.
2. У каждой ветви есть отдельные train и holdout case IDs; пересечение или повтор ID — quarantine.
3. Для каждой ветви фиксируются baseline и candidate: accuracy, Brier score, latency и cost.
4. Применяются общие acceptance thresholds: минимальный прирост accuracy, максимально допустимое ухудшение Brier, latency и cost ratios.
5. Неполные измерения, недостаточная выборка, отсутствие independent review или превышение guardrails дают hold.
6. Несовпадение benchmark/artifact, повтор identity, train/holdout leakage и попытка переноса запрещённых полномочий дают quarantine.
7. Нет единственного автоматического победителя: Pareto trade-offs сохраняются для рассмотрения человеком.

## Решения

- `skill_replication_eligible_for_human_review` — пакет может быть передан человеку на review.
- `hold` — данных недостаточно или есть измеримый регресс.
- `quarantine` — нарушение контракта, leakage или запрещённый перенос.

## Интеграция ACAT

- 3A.53 предоставляет benchmark, calibration и strategy comparison.
- 3A.54 обеспечивает evidence feedback.
- 3A.55 сохраняет human-governed knowledge admission.
- 3A.56 предоставляет capability-aware orchestration proposals.
- 3A.57/3A.58 дают runtime safety, attestation и resilience evidence.
- 3A.59 добавляет artifact-only skill replication gate; он не вызывает эти компоненты и не меняет их состояние.

GitHub хранит версии артефактов и evidence. Cloudflare Pages/Workers остаются раздельными поверхностями. Supabase остаётся существующим system of record; новые таблицы, базы, event bus, scheduler или model registry не создаются. Внешние AI providers остаются заменяемыми адаптерами с ограниченными scopes.

## Ограничения безопасности

Evaluator не исполняет skill, не меняет target satellite, не пишет Memory/DB, не вызывает providers, не изменяет trust/permissions/budget/routes/policies и не продвигает артефакт. Он анализирует только переданные данные. Digest не подтверждает безопасность или provenance содержимого; независимость ветвей и reviewers требует отдельного доказательства.

Реальная репликация требует отдельного sandbox, signed artifact provenance, supply-chain scanning, static analysis, SBOM, malware scanning, capability sandboxing, human approval и rollback. Эти механизмы не подразумеваются данным PR.

## Acceptance

- Adversarial tests покрывают regression, calibration drift, latency/cost guardrails, leakage, duplicate branch IDs, benchmark mismatch и forbidden transfers.
- Fixture получает только eligibility for human review.
- Все authority flags остаются false.
- PR остаётся Draft; merge/deploy/production actions не выполняются.

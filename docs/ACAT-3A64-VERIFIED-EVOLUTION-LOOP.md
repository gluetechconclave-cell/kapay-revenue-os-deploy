# ACAT 3A.64 — Verified Evolution Loop
## Доказательный цикл контролируемого когнитивного улучшения

**Статус:** Draft / offline evaluator / human-review only  
**Parent:** 3A.63 Adaptive Cognitive Orchestration  
**Миссия:** WE EVOLVE TO EMPOWER

### 1. Архитектурная цель
Создать воспроизводимый процесс, который превращает наблюдения в проверяемые гипотезы улучшения, сравнивает альтернативные стратегии на одинаковых данных и формирует кандидата на рассмотрение. ACAT не должен путать локальную оптимизацию метрики с реальным улучшением интеллекта.

### 2. Цикл
`Observe → Hypothesize → Specify → Prototype → Test → Shadow → Review → Promote → Observe`
В этом этапе реализована offline часть: спецификация эксперимента, проверка наблюдений, train/holdout separation, Pareto анализ, holdout guardrails и deterministic review report. Prototype/shadow/live promotion остаются отдельными этапами и не исполняются этим evaluator.

### 3. Экспериментальный контракт
- Pinned experiment ID, dataset digest, policy version, strategy registry and cohort registry.
- Явный baseline policy, sample floors и guardrails.
- Каждая задача оценивается всеми зарегистрированными стратегиями ровно один раз.
- Task ID не может пересекать train/holdout или cohort.
- Наблюдения содержат correctness, confidence, latency, cost и source references.
- Missing provenance ведёт к hold; malformed/duplicate observations — quarantine.

### 4. Оценка
Для каждой когорты считаются accuracy, Brier score, mean latency и mean cost. На train вычисляется Pareto frontier: accuracy выше лучше, остальные показатели ниже лучше. Если frontier не уникален — hold, без скрытого весового коэффициента и произвольного победителя. Единственный кандидат сравнивается с baseline на holdout. Все четыре guardrails должны пройти.

### 5. Decisions
- `evolution_candidate_valid_for_human_review`: полный эксперимент, уникальный train frontier, достаточная выборка и все holdout guardrails пройдены.
- `hold`: неоднозначность, недостаточная выборка, отсутствующие provenance или метрики, либо регрессия guardrails.
- `quarantine`: некорректная идентичность, дубли, split leakage, неполное покрытие стратегий или некорректные значения.

### 6. Федеративное взаимодействие
- Cognitive задаёт task class и cohort.
- Research приносит provenance и источники.
- Verification проверяет контракт, split separation, coverage и метрики.
- Evolution создаёт Q-Branch гипотезы и сравнивает стратегии.
- Alignment предоставляет pinned policy и guardrails.
- Memory может быть read-only источником уже проверенных исторических данных в будущем; запись запрещена.
- Orchestration (3A.63) потребляет только review-approved strategy policy в будущем, не этот offline report напрямую.
- GitHub хранит версии, PR и CI; Cloudflare Pages/Workers остаются раздельными; Supabase остаётся единственным существующим operational data plane. Новая инфраструктура не создаётся.

### 7. Q-Branch / «квантовая репликация»
Q-Branches — независимые параллельные гипотезы, стратегии и артефакты. Они получают один и тот же benchmark manifest, dataset digest, split и resource ceiling. Сравниваются качество, калибровка, latency, cost, evidence coverage, recovery и regressions. Переносить можно только проверенные процедуры, prompts, adapters, rubrics, tests и документацию через существующие trust/privacy/knowledge gates. Не переносить веса модели, identity, credentials, trust roots, permissions, budget или execution authority.

### 8. Самоулучшение и границы
Разрешено предлагать улучшения decomposition, prompts, strategy taxonomies, evaluation contracts, adapters, tests, observability и документации. Не разрешены online learning, model-weight updates, live routing, policy mutation, memory/DB writes, trust/permission/budget changes, provider calls, dispatch, merge, deploy или production mutation. Passing report — не команда на promotion.

### 9. Ограничения доказательств
Evaluator анализирует только переданные данные. Source IDs и измерения не аутентифицируются; train/holdout separation не доказывает репрезентативность, независимость источников или отсутствие внешней утечки. Brier score — мера калибровки confidence на заданных метках, а не доказательство истины. Пороговые значения должны быть утверждены человеком и зафиксированы до эксперимента.

### 10. Promotion gates
Нужны независимый аудит labels/sources, репрезентативный holdout, достаточная выборка, calibration/subgroup analysis, reproducible manifests, regression/security/privacy review, compatibility с 3A.52 benchmark gate, 3A.54 feedback, 3A.55 knowledge admission и explicit human approval.

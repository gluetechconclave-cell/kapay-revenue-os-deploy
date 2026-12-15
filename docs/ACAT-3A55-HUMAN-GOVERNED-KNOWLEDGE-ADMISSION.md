# ACAT 3A.55 — Human-Governed Knowledge Admission

**Статус:** Draft; offline admission proposal gate, без записи в Memory.
**Родитель:** 3A.54 Federated Evidence Feedback & Cross-Satellite Learning Loop.

## Архитектурная роль

3A.55 — контролируемая граница между проверяемым межсателлитным feedback и долговременной памятью. Модуль не является Memory writer. Он пересчитывает canonical SHA-256 digest upstream report 3A.54, проверяет схему, coherent-for-review outcome, отсутствие hold/quarantine и запрет upstream authority actions. Отдельный human approval связывается с тем же batch и точным digest upstream report.

## Контракт допуска

Approval artifact содержит approval ID, batch ID, upstream report digest, фиксированное решение, policy digest, target namespace, ожидаемую версию Memory, idempotency key, rollback reference, минимум два различных reviewer ID с digest-ссылками на approval attestations и временное окно действия. Сам approval также защищён deterministic digest.

Evaluator пересчитывает digest upstream report и approval object. Он проверяет binding, quorum, reviewer uniqueness, policy reference, version pin и expiry. Attestation digests reviewer проверяются только по формату: криптографическая проверка подписей должна выполняться отдельным trust gate. Различные reviewer ID не доказывают организационную независимость.

## Результаты

- `knowledge_admission_proposal_ready_for_separate_execution_review` — предложение сформировано, но это не разрешение на запись.
- `hold` — нет достаточного кандидата или upstream claim содержит unresolved hold.
- `quarantine` — digest mismatch, неверная схема, несоответствие batch, invalid approval или нарушение контракта.

Proposal содержит claim, disposition, upstream digest, target namespace, expected Memory version, idempotency key и rollback reference. Raw evidence payloads не копируются.

## Межсистемное взаимодействие

Cognitive/Research/Verification/Evolution/Alignment поставляют проверяемый пакет через 3A.50–3A.54. Memory остаётся read-only. GitHub — слой версионирования и CI. Cloudflare Pages и Workers остаются раздельными execution surfaces. Supabase остаётся единственным operational system of record. Новые базы, event bus, scheduler, gateway или model registry не создаются. Exa/TinyFish/внешние AI providers могут быть источниками evidence, но не authority.

## Ограничения и rollback

Evaluator offline и deterministic: нет provider calls, credentials, event dispatch, Memory/DB writes, trust/permission/routing/budget changes или model updates. Он не резервирует idempotency key глобально и не доказывает независимость reviewer. Сейчас rollback означает отклонение proposal и сохранение audit trail; записи ещё нет.

Перед будущей записью обязательны отдельный capability-scoped writer, атомарная idempotency reservation, optimistic version check, immutable audit event, фактический rollback/compensation, signature verification, security review и отдельное явное разрешение владельца.

## Контролируемое самоулучшение

ACAT предлагает новые knowledge schemas, prompts, source-quality rules, task decompositions, adapters и evaluation cases. Повторное использование знаний происходит как versioned provenance-bound proposal. «Квантовая репликация» — параллельное исследование независимых гипотез и перенос проверенных артефактов, а не копирование модели, identity или полномочий.

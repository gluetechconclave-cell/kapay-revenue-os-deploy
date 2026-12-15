# ACAT 3A.57 — Federated Runtime Safety & Shadow Execution

**Статус:** Draft; offline trace evaluator only.
**Родитель:** 3A.56 Federated Cognitive Orchestration.

## Назначение

3A.57 вводит safety-contract между route proposal и любым будущим runtime executor. Сейчас он валидирует только заранее подготовленные shadow traces: не запускает задачи и не вызывает внешние сервисы. Это позволяет проверять последовательность событий, retry/cancellation semantics, timeout bounds и kill-switch behavior до разработки реального execution adapter.

## Trace contract

Manifest задаёт shadow_run_id, kill_switch_active, max_attempts, retry_budget, timeout_ms и max_events. Каждое событие содержит непрерывный sequence, уникальные event_id и idempotency_key, event_type, task_id и attempt. Типы событий: task_started, task_succeeded, task_failed, task_timed_out, task_retry_scheduled, task_cancelled, kill_switch_activated.

Проверяются допустимые переходы состояния, совпадение attempt, уникальность идентификаторов, ограничение количества повторов, невозможность старта после kill-switch, timeout deadline и terminal-state invariants. Нарушения дают quarantine; активный kill-switch или неполная трасса требуют hold.

## Место в федерации

3A.56 формирует proposal; 3A.57 проверяет shadow trace; Verification проверяет структуру и evidence; Alignment pin-ит policy; Evolution сравнивает варианты на одном trace corpus; Research предоставляет provenance; Memory остаётся read-only до отдельного admission. GitHub — versioned source/CI, Cloudflare Pages и Workers — отдельные surfaces, Supabase — существующий system of record. Новые сервисы и базы не создаются.

## Критическая граница

Этот evaluator не является реальным kill switch и не обеспечивает runtime isolation. Он не может остановить живой процесс, отменить внешний запрос, зарезервировать idempotency key атомарно или доказать происхождение trace. Реальный runtime потребует отдельного executor с enforced capability tokens, external kill switch, durable idempotency store, bounded queues, timeout/cancellation propagation, audit journal, circuit breaker, secret isolation и независимого security review.

До отдельного решения владельца все dispatch/provider/event/credential/Memory/DB/production authority flags остаются false. Ни merge, ни deploy не выполняются.

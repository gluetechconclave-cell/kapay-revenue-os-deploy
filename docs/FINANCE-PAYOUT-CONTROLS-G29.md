# G29 — payout approval, execution and settlement controls

**Статус: contract design + disposable PostgreSQL test. Не платёжная интеграция, не migration и не применяется в Supabase.**

## Цель
Отделить подготовку payout batch, независимое утверждение, передачу в платёжный канал и сверку результата. Никакая роль интерфейса и никакой affiliate callback не должны обходить эту последовательность.

## Рекомендуемый жизненный цикл
- draft → approved или cancelled;
- approved → processing или cancelled;
- processing → paid или failed;
- failed и paid — терминальные состояния для данного payout batch. Повторная попытка создаётся отдельным payout attempt/batch после сверки, не переводом failed обратно в processing.
- Нельзя пропускать состояния или возвращаться назад.

## Maker-checker separation
- creator_id фиксируется при создании и неизменяем;
- approved_by обязателен при переходе draft → approved и не может совпадать с creator_id;
- executed_by обязателен при approved → processing и должен отличаться и от creator_id, и от approved_by;
- payout execution capability не выдаётся обычным workspace ролям; текущая матрица ролей не содержит payout approval/execution permission для owner/admin/finance_viewer;
- будущая реализация требует отдельного узкого approval/execution grant, проверяемого сервером и журналируемого. Нельзя ослаблять действующую матрицу ролей для удобства UI.

## Settlement reconciliation
- payout currency фиксируется при создании;
- payout allocations неизменяемы и tenant-safe;
- actor identity, currency and payout identity are immutable; settlement/failure/cancellation evidence can be written only during the matching state transition, not as same-state edits;
- settlement gross amount должен равняться сумме payout allocations в той же валюте;
- settlement reference уникален в workspace scope;
- paid требует settlement reference, settled_at, gross amount и независимого исполнителя;
- несовпадение суммы/валюты/ссылки оставляет batch в processing или переводит в failed после явного результата провайдера; автоматического признания paid нет;
- комиссии провайдера, withholding, налоги и FX не смешиваются с gross allocations. До утверждения модели они остаются отдельными будущими компонентами reconciliation.

## Повторные попытки и идемпотентность
Provider callback обрабатывается через отдельный signed inbox с provider-scoped event identity. Один и тот же settlement event не может закрыть два payout. Повтор callback возвращает прежний результат; конфликтующий reference/digest направляется в quarantine. Ошибка исполнения не переписывает payout history.

## Audit и транзакционность
Каждая смена состояния создаёт событие в той же транзакции. Audit insert failure отменяет status update. В audit feed допускаются только payout ID, actor ID, event type и status before/after; settlement reference, сумма, реквизиты и provider payload не выводятся в обычный audit feed.

## Вне scope
- реальное перечисление денег;
- подключение платёжного провайдера;
- изменение банковских/налоговых реквизитов;
- автоматические выплаты, FX, удержания, налоги, chargeback settlement;
- Production DDL/DML, secrets, deployment.

## Проверки
tests/finance-payout-lifecycle-g29-contract.sql проверяет строгие переходы, maker-checker separation, невозможность skip-state, settlement amount reconciliation, обязательные settlement evidence, уникальность settlement reference и audit failure rollback. Disposable PostgreSQL transaction завершает ROLLBACK.

## Release blockers
Нужны подтверждённые payout operating procedures, отдельные доверенные approval/execution identities, провайдерская спецификация и sandbox, tenant migration, FORCE RLS и fresh-transaction membership tests, concurrent/idempotent settlement callback tests, audit producer review, staging rollout/rollback rehearsal. Без них payout controls остаются только контрактом.
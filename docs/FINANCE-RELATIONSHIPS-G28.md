# G28 — tenant-safe financial ledger and payout relationship model

**Статус: архитектура + disposable PostgreSQL contract. Не migration и не применялось в Supabase.**

## Решения по финансовой модели

### 1. Tenant ownership
Все workspace-owned финансовые сущности несут workspace_id. У каждой таблицы с внешними связями есть уникальный ключ (workspace_id,id), а все связи между workspace-owned таблицами реализуются составными FK. direction_id остаётся классификацией/модулем, не доказательством принадлежности.

Личные user_affiliate_payout_profiles и user_financial_instruments остаются user-owned и недоступны workspace finance roles. Никакой tenant backfill для них не проектируется.

### 2. Conversion → commission
- Одна подтверждённая конверсия порождает не более одной базовой комиссии в v1 (UNIQUE(workspace_id, conversion_id)).
- Расчёт берёт неизменяемую утверждённую версию условий, действовавшую на occurred_at.
- Комиссия хранит snapshot: terms version, basis, basis currency, formula/calculation version, amount, currency и digest нормализованных доказательств.
- Callback amount — только исходное доказательство. Callback не задаёт payable commission.
- Несовпадение валюты, отсутствующая/неоднозначная версия условий, невалидная база или неизвестный provider event → quarantine, не расчёт «по умолчанию».

### 3. Commission → payout: split и aggregation
Текущая схема не доказывает cardinality, поэтому v1 явно моделирует связь через payout_allocations:
- одна комиссия может распределяться по нескольким выплатам (частичная/этапная выплата);
- одна выплата может агрегировать несколько комиссий;
- сумма allocation не может превышать net payable комиссии;
- allocation и payout принадлежат одному workspace;
- валюта payout, комиссии и allocation совпадает в v1.

Это предлагаемая расширяемая модель, а не утверждение о существующей бизнес-практике. До живой миграции надо подтвердить её с фактическим процессом выплат. FX/конвертация валюты не входит в v1; если понадобится, потребуется отдельная FX quote/settlement record с источником курса, временем, валютами и округлением.

### 4. Refunds, reversals, corrections
Финансовая история append-only:
- возврат/отмена/корректировка создаёт commission_adjustments с signed delta, валютой, типом, reason code, внешним reference/digest и временем;
- исходная комиссия и уже произведённые allocation не переписываются и не удаляются;
- net payable = original commission + сумма adjustment;
- если возврат уменьшает net payable ниже уже выплаченного, система создаёт долг/negative balance для последующего зачёта или ручного разрешения; не отзывает прошлую выплату автоматически;
- adjustment из callback должен быть идемпотентен по provider/event identity.

### 5. Payout lifecycle
Payout batch имеет workspace, одну валюту и состояния draft → approved → processing → paid, с боковыми исходами failed или cancelled только по явным переходам и аудиту. Финансовое подтверждение/исполнение остаётся отдельной привилегированной операцией; обычные роли и callback processor не могут запускать payout или менять банковские реквизиты.

payout_allocations после создания immutable. Ошибка исправляется компенсирующей записью/новой batch, а не редактированием истории. Успешная выплата требует сверки фактического settlement reference и общей суммы, включая отдельно моделируемые комиссии платёжной сети/удержания, если они появятся.

### 6. Расходы
affiliate_expenses — отдельная workspace-owned таблица с composite FK на workspace/campaign (если кампания tenant-owned), валютой, суммой, категорией, подтверждающим документом/его digest и approval audit. Не связываем расходы с payout и не смешиваем с комиссионными начислениями. Личные налоговые документы и инструменты выплат остаются user-private.

## Предлагаемые сущности
- affiliate_conversions: workspace_id, provider_key, provider_event_id, click_ref, terms_version_id, basis, currency, calculation_version, finalized_at.
- affiliate_commissions: workspace_id, conversion_id, terms_version_id, immutable calculation snapshot.
- affiliate_commission_adjustments: append-only signed deltas, provider-scoped idempotency.
- affiliate_payouts: workspace_id, currency, lifecycle status, approval/settlement metadata.
- affiliate_payout_allocations: workspace_id, payout_id, commission_id, amount, currency.
- affiliate_expenses: workspace_id, campaign_id composite FK, amount/currency, evidence, approval audit.
- affiliate_commission_terms_versions: immutable effective-dated terms versions (G7).

## Инварианты для будущей реализации
1. Никаких ID-only FK между workspace-owned сущностями.
2. Никакого workspace_id из callback body, JWT user metadata, направления или email.
3. Любой financial write — только через узкий серверный атомарный RPC/worker; браузер не вставляет/обновляет ledger.
4. FORCE ROW LEVEL SECURITY и политики membership + permission; SECURITY DEFINER только в private schema, fixed empty search_path, явный execute grant, строгая проверка auth/worker identity.
5. Не использовать service_role в браузере и не предоставлять callback processor payout permissions.
6. Append-only ledger и audit в одной транзакции.
7. В v1 нет FX. Нельзя суммировать разные валюты в одну цифру без явного conversion record.
8. Все payout allocations и adjustments имеют идемпотентные внешние ключи, если приходят от провайдера.
9. Для concurrency allocation guard сериализует операции по commission row; тесты должны включать две независимые сессии.
10. Никаких денежных действий автоматически в рамках G28.

## Открытые бизнес-вопросы перед staging
- Подтверждается ли partial payout / aggregation модель реальным payout process?
- Нужны ли удержания, налоги, network fees, chargebacks, отрицательные балансы?
- Разрешается ли ручная корректировка комиссии и кто утверждает?
- Какие currencies и minor-unit precisions нужны для фактических рынков?
- Какие payout providers и settlement references будут использоваться?

## Проверки
tests/finance-relationships-g28-contract.sql моделирует tenant-safe conversion/commission/payout FKs, split payout и payout aggregation, запрет cross-workspace ссылок, запрет валютного смешения, запрет over-allocation, append-only adjustments и allocations, уменьшение payable после refund adjustment.

Это контрактная модель в отдельной схеме disposable PostgreSQL с ROLLBACK. Она не устанавливает реальные RLS policies, не мигрирует существующие таблицы и не доказывает concurrency в production.

## Release blockers
- Workspace identity/tenant ownership migration не установлена.
- Supabase dev branch остаётся migration-failed; новую платную ветку не создавать.
- Нет изолированного staging для живых RLS/trigger/worker тестов.
- Нет выбранного payout provider и утверждённого payout operating model.
- Перед staging нужны реальные business answers, migration dependency graph, RLS tests, concurrent allocation test, rollback rehearsal и review Supabase advisors.
- Production changes требуют отдельного явного согласования.
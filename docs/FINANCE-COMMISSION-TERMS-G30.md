# G30 — immutable effective-dated commission terms

**Статус: модель и disposable PostgreSQL contract. Не migration и не применяется в Supabase.**

## Проблема
Изменяемые commission_type/value в program/offer нельзя использовать для исторического пересчёта. Событие должно разрешаться к одной неизменяемой версии условий, которая действовала в момент occurred_at.

## Выбранная модель времени
Каждая approved версия имеет effective_from. Для одного workspace/program/offer scope версии упорядочены по effective_from; интервал версии не хранится и выводится как [effective_from, следующая effective_from). Это устраняет необходимость редактировать effective_to у уже утверждённой версии и сохраняет историческую неизменяемость.

- Уникальный effective_from на scope запрещает две версии с одинаковым стартом.
- Resolver выбирает последнюю approved версию с effective_from <= occurred_at.
- Отзыв хранится отдельной append-only записью terms_revocations; он блокирует использование версии для событий с occurred_at >= revoked effective_at.
- Исторические события до effective_at отзыва продолжают разрешаться к этой версии.
- Если последняя применимая версия отозвана, resolver возвращает отсутствие условий; он не откатывается к предыдущей версии. Событие помещается в quarantine, а не пересчитывается по другой версии.
- Для offer_id используется точный offer scope; автоматического fallback на program-level условия нет. Если offer-specific версия отсутствует, событие помещается в quarantine.

## Scope и целостность
Scope — workspace + program + optional offer. Program и offer должны принадлежать тому же workspace через composite FK. direction_id не используется как ownership proof. Нулевой offer scope и offer-specific scope получают отдельные partial unique indexes для version_no и effective_from.

## Approval и immutability
- Draft может редактироваться до утверждения.
- Approved требует reviewer и timestamp; reviewer должен отличаться от автора черновика.
- После approval вся строка неизменяема и не удаляется. Изменение формулы/валюты/базы создаёт новую версию.
- Отзыв — отдельная запись с effective_at, actor и reason code; revocation также append-only.
- Новая версия не переписывает старую. Расчёт комиссии сохраняет ссылку на выбранную версию.

## Deterministic resolver
Resolver принимает workspace, program, optional offer и occurred_at. Он выбирает последнюю утверждённую версию, стартовавшую к этому времени, и исключает её только если её отзыв уже действовал на occurred_at. Отсутствие версии или отзыв означает quarantine.

## Комиссионная формула
Типы v1: fixed и percentage; база sale_amount или qualified_event; валюта события должна совпадать с валютой условий. Округление — half-up до precision. FX не выполняется автоматически. Пределы/минимум/максимум должны храниться в версии условий и участвовать в deterministic calculation snapshot.

## Проверки G30
tests/finance-commission-terms-g30-contract.sql проверяет tenant-safe program/offer references, отдельные scopes, уникальность версий и effective start, maker-checker approval, draft editability, approved row immutability, append-only revocation и event-time resolver до/после effective boundaries.

## Release blockers
Нужны фактические program/offer terms, согласованные валюты и precision, подтверждение offer-vs-program precedence, review юридических условий и источник evidence. До staging нужны tenant schema, RLS/FORCE RLS, approvals via trusted private RPC, concurrency tests для конкурентных approvals, resolver tests в двух workspace и rollback rehearsal. Нет production migrations, расчёта реальных комиссий или финансовых записей.
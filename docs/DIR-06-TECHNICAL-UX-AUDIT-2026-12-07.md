# DIR-06 — технический аудит и готовность к релизу

Дата: 2026-12-07

## Состояние релиза

- PR #3: https://github.com/gluetechconclave-cell/kapay-revenue-os-deploy/pull/3
- Ветка: `feature/dir06-tracking-engine`
- Проверенный HEAD на момент аудита: `af824a7bc552bdf62244b0e24c6152981fcfbc90`
- PR открыт, Draft, mergeable=true; merge не выполнялся.
- Последний Cloudflare Pages preview: https://cb14b133.kapay-revenue-os.pages.dev
- Стабильный preview alias: https://feature-dir06-tracking-engin.kapay-revenue-os.pages.dev
- Preview commit: `af824a7bc552bdf62244b0e24c6152981fcfbc90`, deployment stage active (published preview).
- Production остаётся на commit `f784a5600cd24a013c6a048853ff4a9b34170999`; URL https://kapay-revenue-os.pages.dev. Production не переключался.

## Что выполнено

### Supabase / RLS
- RLS включён на всех 13 таблицах `affiliate_*`.
- Миграция `20261206163622_revoke_anon_access_affiliate_tables` отозвала прямые привилегии роли `anon` на все 13 affiliate-таблиц.
- Повторная проверка подтвердила: 13/13 RLS=true; anon SELECT=false и INSERT=false; authenticated SELECT сохранён и ограничен direction-scoped policies.
- Миграция `20261206164200_restrict_private_helper_function_execute` отозвала EXECUTE у PUBLIC/anon для четырёх SECURITY DEFINER helper-функций private; authenticated сохраняет EXECUTE для RLS.
- ACL проверка: для всех четырёх функций anon_execute=false, auth_execute=true. Дополнительный аудит не обнаружил SECURITY DEFINER функций в public/private, доступных anon.
- Внутренние таблицы `private.direction_memberships` и `private.user_roles` оставлены без policies: anon и authenticated не имеют SELECT.
- Добавлены индексы на 28 affiliate FK и `public.tasks(opportunity_id)`; advisor ранее подтвердил 0 неиндексированных FK в public.
- Security advisor: leaked-password protection выключена. По документации Supabase эта функция доступна на Pro и выше; тариф проекта не подтверждён доступной project metadata операцией.
- Performance advisor показывает 69 unused-index notices. Не удалять индексы без статистики нагрузки.

### CI / browser / endpoints
- На проверенном feature commit прошли application static JS check и обе Deno type checks Edge Functions.
- Playwright run: https://github.com/gluetechconclave-cell/kapay-revenue-os-deploy/actions/runs/47674666616 — **6/6 passed**.
- Проверено: desktop login/disclosure; mobile layout без горизонтального overflow; malformed click ID → 400 без redirect; неизвестный synthetic tracking ID → 404; postback без авторизации → 401; CORS reject недоверенного Origin → 403.
- Browser Run desktop render отдельно подтвердил, что форма входа, email/password и disclosure присутствуют и отображаются.
- Это smoke coverage, не полный E2E: не тестировались авторизованный CRUD, RLS двух разных пользователей и валидный подписанный postback с начислением комиссии.
- Дополнительный mobile Browser Run запрос получил 429 rate limit; повтор не выполнялся. Mobile viewport проверен Playwright успешно.

### Affiliate tracking / исследование
- Edge Functions `affiliate-click` и `affiliate-postback` имеют статус ACTIVE.
- Postback использует idempotency по source + external conversion ID и поддерживает pending/approved/rejected/refunded.
- 30 программ и 30 офферов — кандидаты исследования, не подтверждённые партнёрства. В `affiliate_applications` три подготовленные записи; ни одна заявка не отправлена и не одобрена.
- Токен postback не установлен. Секрет нельзя помещать в GitHub или чат.
- Provider-specific macros и успешный synthetic conversion не проверены.

### Privacy / disclosure
- Создан `docs/PRIVACY-POLICY-DRAFT.md`. Это шаблон, не действующая политика: поля оператора, основания, сроки хранения, контактные данные и регионы обработки не заполнены.
- В интерфейсе DIR-06 есть публикационный guard, который блокирует публикацию без disclosure.
- Публичную политику нельзя публиковать до заполнения и правовой проверки. Публичный сбор лидов не запускать до этого.

## Внешние ограничения

- Налоговое резидентство пользователя подтверждено как Россия. Страна банковского счёта, операционная локация и география аудитории не подтверждены.
- PartnerStack публикует Airwallex direct deposit для банковских счетов в Индонезии, но это не подтверждает право налогового резидента РФ на участие/выплату.
- Awin сообщал об остановке выплат издателям, находящимся в России и Беларуси. Это не доказывает автоматическую блокировку налоговых резидентов РФ, находящихся за рубежом. Eligibility необходимо подтвердить по конкретному payout profile.
- GA4 и Search Console не подключены.
- Telegram-адаптер находится в отдельном Draft PR #2 с конфликтами; не создавался второй бот/пайплайн.
- Cloudflare Pages rate-limit rule не защищает endpoint на домене `supabase.co`. Рабочий distributed rate limiting для `affiliate-click` пока не внедрён. Для реализации требуется отдельная проверенная защита; хранение IP/производных идентификаторов нужно согласовать с privacy policy.
- Supabase leaked-password protection доступна только на Pro и выше; проверить тариф в Dashboard и включить настройку, если доступна. На Free можно усилить password length/complexity, но это не эквивалентно проверке скомпрометированных паролей.

## Что остаётся до production

1. Владелец генерирует `AFFILIATE_POSTBACK_TOKEN` локально: `openssl rand -hex 32`, затем добавляет его только в Supabase Function Secrets.
2. После установки токена выполнить synthetic click → redirect → authenticated postback → idempotency → approved/rejected/refunded → commission reconciliation.
3. Проверить реальный authenticated CRUD и RLS минимум двумя пользователями с разными direction memberships.
4. Выбрать и внедрить распределённый rate limiter для публичного click endpoint с учётом privacy/retention.
5. Проверить Supabase plan и включить leaked-password protection, если доступна.
6. Заполнить юридические сведения оператора, основания обработки, retention, subprocessors, регионы и контакты; пройти юридическую проверку privacy/consent/affiliate disclosures.
7. Подтвердить банковскую страну и отдельно проверить payout/tax eligibility в каждой сети; подтвердить целевую географию аудитории.
8. Подключать GA4/GSC и Telegram только после owner OAuth/secrets и проверки отсутствия дублирующих потоков.
9. После всех ворот провести финальный diff review, снять Draft, merge и проверить production deployment.

## Границы полномочий

Не выполнялись и не должны выполняться без владельца: отправка партнёрских заявок, KYC, принятие договоров, внесение налоговых и платёжных реквизитов, создание/передача секретов, подключение OAuth, платные сервисы и рекламные бюджеты.

Этот документ фиксирует технические факты и блокеры; не является юридическим заключением или подтверждением production readiness.

# DIR-06 — технический и UX-аудит KAPAY Revenue OS

Дата проверки: 2026-12-07
Среда: https://kapay-revenue-os.pages.dev
Ветка изменений: feature/dir06-tracking-engine

## Итог

Проведён read-only аудит production/Supabase и выполнены ограниченные защитные исправления. Последняя версия остаётся в feature-ветке; production не переключался. Технические smoke tests добавлены в GitHub Actions, но результат их первого запуска ещё не подтверждён.

## Проверенные факты

- Production: https://kapay-revenue-os.pages.dev (предыдущая версия; последняя ветка не опубликована).
- Приложение — закрытая CRM с авторизацией; robots noindex,nofollow соответствует назначению.
- В Supabase: 13 affiliate-таблиц; RLS включён на всех 13.
- В DIR-06: 30 программ-кандидатов, 30 офферов-кандидатов, 3 регистрационные записи; фактических подтверждённых партнёрских кликов, конверсий и комиссий пока нет.
- Edge Functions affiliate-click и affiliate-postback имеют статус ACTIVE; полная цепочка click→network→postback→commission не прошла end-to-end тест.
- PR #3 остаётся Draft; PR #2 (lead capture / Telegram) также открыт как Draft и имеет mergeable=false. Telegram-адаптер не объединён с основной веткой и не подключён к DIR-06.

## Исправления и проверки

1. В index.html добавлены description/referrer meta, robots noindex,nofollow; H1 переведены на H2.
2. Для 28 внешних ключей affiliate-таблиц добавлены индексы; отдельно добавлен индекс public.tasks(opportunity_id). Advisor ранее подтвердил 0 неиндексированных FK в public.
3. Применена миграция Supabase `20261206163622_revoke_anon_access_affiliate_tables`. Для всех 13 таблиц `affiliate_*` отозваны все прямые привилегии роли `anon`; RLS оставлен включённым, доступ `authenticated` сохранён и продолжает ограничиваться существующими direction-scoped policies. Повторный SQL-аудит подтвердил: 13/13 RLS=true, anon SELECT=false, anon INSERT=false, authenticated SELECT=true.
4. Соответствующий SQL-файл добавлен в feature-ветку: `supabase/migrations/20261206163622_revoke_anon_access_affiliate_tables.sql`.
5. Добавлены Playwright smoke tests для desktop/mobile login shell, отсутствия горизонтального overflow, legal disclosure, защиты affiliate-click от некорректного ID и проверки unauthenticated postback. Тесты не создают клики или конверсии.
6. Добавлен GitHub Actions workflow `.github/workflows/release-smoke.yml`, который использует Pages preview branch и read-only endpoint checks. Он должен быть запущен после обновления ветки; до получения результата проверки считаются добавленными, но не пройденными.
7. PR #2 проверен: его Telegram-интеграция требует owner secrets и остаётся отдельным Draft с конфликтами; не копировали и не создавали второй bot/notification pipeline.

## Supabase advisors и безопасность

- Security advisor: leaked-password protection выключена. Это остаётся owner action в Supabase Auth settings; доступная интеграция не предоставляет поддерживаемую операцию изменения этой настройки.
- Две таблицы private.direction_memberships и private.user_roles имеют RLS без policies. ACL-проверка подтвердила отсутствие SELECT у anon и authenticated; политики не добавлялись вслепую.
- Performance advisor: 69 индексов помечены unused. Не удалять без профиля нагрузки и достаточной статистики.
- Публичные affiliate-таблицы до исправления имели прямые table grants роли anon при включённом RLS. Привилегии отозваны. Это defense-in-depth; Edge Functions используют серверный secret key.
- Rate limiting для affiliate-click не подтверждён. Supabase hosted function endpoint находится на домене supabase.co, поэтому правило Cloudflare Pages на kapay-revenue-os.pages.dev не защищает этот endpoint. Не добавляли фиктивное/неработающее правило. Нужна отдельная проверенная реализация распределённого лимитера либо gateway/proxy перед endpoint.
- В affiliate-postback поддержан токен в query string для совместимости с сетями, но такой токен потенциально попадает в URL access logs. Предпочтителен Authorization header, если партнёрская сеть поддерживает передачу заголовков; query token нужно ротировать и ограничить доступ к логам.
- Секрет `AFFILIATE_POSTBACK_TOKEN` не установлен инструментом и не помещался в GitHub/чат. Его должен сгенерировать владелец и добавить только в Supabase Function Secrets.

## Оставшиеся release gates

1. Выполнить первый запуск Playwright workflow; проверить branch preview и результаты desktop/mobile/API smoke tests.
2. Проверить UI после реальной авторизации: CRUD, роли, direction-level RLS и операции DIR-06. Это требует owner login/session; учётные данные не запрашиваются в чате.
3. Установить `AFFILIATE_POSTBACK_TOKEN` через Supabase Dashboard, затем выполнить synthetic postback test с тестовым кликом и проверить idempotency, повторные события, refunds/reversals и commission reconciliation.
4. Настроить реальные макросы только после одобрения партнёрской сети; generic endpoint не доказывает совместимость с каждым provider.
5. Установить Auth leaked-password protection через Dashboard.
6. Определить рабочую политику rate limiting для публичного click endpoint и проверить abuse/traffic limits.
7. Опубликовать privacy policy и корректные consent/affiliate/cookie/analytics disclosures. Нельзя завершить юридический текст без подтверждённых данных оператора, целей, сроков хранения, каналов обработки и контактных реквизитов.
8. Подключить GA4/Search Console только после owner OAuth и определения географии аудитории. Нельзя выводить целевой рынок из налогового резидентства.
9. Проверить payout eligibility/KYC отдельно по каждой сети. Налоговое резидентство пользователя подтверждено как Россия; страна банковского счёта, операционная локация и география аудитории не подтверждены. Не заявлять доступность выплат по предположению.
10. После всех ворот — полный diff review, non-draft review, merge и проверка Cloudflare Pages deployment. До этого production не переключать.

## Текущие границы

- PR #3 остаётся Draft; последний проверенный head до новых smoke-test коммитов: `bb7afa91e477e576a044d2a6b447a87b46708263`. Новые изменения добавлены в ту же feature-ветку и должны пройти CI.
- PR #2 остаётся отдельным Draft и не был объединён.
- Browser/Playwright tests созданы, но ещё не подтверждены успешным запуском.
- Реальные партнёрские заявки, KYC, договоры, tax/payout details, бюджеты, токены и другие owner-only действия не выполнялись.
- Этот документ — технический статус, а не юридическое заключение и не подтверждение production readiness.


## Дополнительная проверка выплат и Auth (официальные источники, 2026-12-07)

- PartnerStack указывает, что прямые выплаты Airwallex доступны для счетов в перечне стран, включающем Индонезию, но не Россию; также доступны PayPal и Stripe. Это подтверждает только географию банковского счёта для direct deposit, но не подтверждает право налогового резидента РФ на участие/выплату. Перед заявкой нужна проверка конкретного payout profile и tax residency в аккаунте PartnerStack. Источники: https://support.partnerstack.com/hc/en-us/articles/360009377934-Configuring-payout-providers и https://support.partnerstack.com/hc/en-us/articles/20574018677395-Joining-the-PartnerStack-Network
- Awin публикует, что AWIN LTD terms применяются к non-EU tax residents; отдельный официальный отчёт Awin указывает, что выплаты издателям, находящимся в России и Беларуси, были прекращены из-за санкций к банкам этих стран. Это относится к publisher location и не доказывает автоматическую блокировку налогового резидента РФ, физически/банковски находящегося в другой стране. Статус остаётся HOLD до письменного подтверждения Awin. Источники: https://www.awin.com/us/publisher-terms и https://find-and-update.company-information.service.gov.uk/company/04010229/filing-history/MzM5NTYwNTM3MmFkaXF6a2N4/document#page=48
- Awin payment method guidance описывает Payoneer для международных выплат, но доступность Payoneer для конкретного налогового резидента и банковского счёта должна быть подтверждена отдельно. Источник: https://success.awin.com/s/article/what-are-the-available-payment-methods?language=en_US
- Supabase leaked-password protection доступна только на Pro Plan и выше. Если текущий проект на Free, включить HaveIBeenPwned-проверку нельзя без смены тарифа; минимальная длина пароля и требования к символам доступны как отдельные настройки. Текущий тариф проекта не возвращается доступной project metadata операцией и не считается подтверждённым. Источник: https://supabase.com/docs/guides/auth/password-security
- Добавлен документ-шаблон `docs/PRIVACY-POLICY-DRAFT.md`. Он намеренно не опубликован и содержит незаполненные юридические поля оператора, целей/оснований, сроков хранения, регионов обработки и контактных данных. До их подтверждения нельзя размещать его как действующую политику или включать публичный сбор лидов.

## CI status correction

- Первый Playwright run завершился неуспешно до запуска тестов: Playwright 1.56.1 не поддерживает GitHub runner Ubuntu 26.04. Workflow закреплён на `ubuntu-24.04`; повторный запуск ожидается.
- Добавлены read-only проверки: desktop/mobile layout, login shell, legal disclosure, malformed/unknown affiliate-click IDs, unauthenticated postback и CORS origin. Эти проверки не генерируют реальные клики, конверсии или комиссии.


## Cloudflare Pages preview verification

- Cloudflare Pages project `kapay-revenue-os` is connected to repository `gluetechconclave-cell/kapay-revenue-os-deploy`, production branch `main`, preview deployments enabled for all branches.
- Latest preview deployment for feature branch commit `9c9950cd2d9539a10513ef6d87247d4009709713` completed all stages successfully (queued → initialize → clone → build → deploy).
- Preview URL: https://13881c13.kapay-revenue-os.pages.dev
- Branch alias returned by Cloudflare: https://feature-dir06-tracking-engin.kapay-revenue-os.pages.dev
- Canonical production deployment remains commit `f784a5600cd24a013c6a048853ff4a9b34170999`; no production deployment was initiated.
- Playwright workflow is configured to use the exact branch alias returned by Cloudflare. Its run is still queued; browser assertions remain unverified until the workflow completes.


## Дополнительное усиление RLS helper-функций

- Проверены все 4 функции схемы private: `can_edit_any_direction()`, `can_edit_direction(uuid)`, `has_direction_access(uuid)`, `is_admin()`. Все SECURITY DEFINER, с пустым search_path, читают внутренние role/membership записи и возвращают boolean.
- Применена миграция `20261206164200_restrict_private_helper_function_execute`: EXECUTE отозван у PUBLIC и anon; EXECUTE оставлен authenticated для работы direction-scoped RLS policies.
- Повторная проверка `has_function_privilege`: anon_execute=false и auth_execute=true для всех 4 функций.
- Дополнительный аудит SECURITY DEFINER функций в public/private не обнаружил ни одной функции, доступной роли anon.
- Миграция сохранена в feature-ветке: `supabase/migrations/20261206164200_restrict_private_helper_function_execute.sql`.


## Финальная проверка preview и браузерного рендера

- Cloudflare Pages preview для последнего проверенного feature-коммита `2ad44cff422d4226432e3e051265af466015d961` прошёл все стадии и имеет статус deploy=success.
- Preview: https://571dbbad.kapay-revenue-os.pages.dev
- Стабильный branch alias: https://feature-dir06-tracking-engin.kapay-revenue-os.pages.dev
- Browser Run desktop render завершился успешно: HTML отрендерен браузером, title и элементы `#authForm`, `#email`, `#password`, `.auth-disclaimer` присутствуют; логин-форма видима. Это smoke test экрана входа, не проверка авторизованного CRUD.
- Дополнительный mobile Browser Run запрос был отклонён Cloudflare 429 rate limit; повтор не выполнялся. Mobile layout остаётся ожидающим Playwright CI.
- GitHub Actions static JS check и обе Deno type checks прошли на последнем feature commit. Playwright workflow ещё в очереди, поэтому полный browser/API suite не считается пройденным.
- Production deployment не менялся: canonical production остаётся commit `f784a5600cd24a013c6a048853ff4a9b34170999`.


## Playwright CI — успешно (2026-12-07)

- Workflow run: https://github.com/gluetechconclave-cell/kapay-revenue-os-deploy/actions/runs/47674666616
- Проверенный commit: `88686439daa498f70dc5737c80dcbc13fd36b8ea`. После него менялись только audit documentation; приложение и тесты не менялись.
- Результат: **6 passed** за 3.5 секунды.
- Успешно: desktop login/disclosure, mobile login без горизонтального overflow, malformed click ID → 400 без redirect, неизвестный synthetic tracking ID → 404, unauthenticated postback → 401, CORS reject для недоверенного Origin → 403.
- На этом commit также прошли application static JS check и обе Deno type checks Edge Functions.
- Эти тесты не проверяют вход с реальной учётной записью, CRUD после авторизации, RLS с двумя разными пользователями или успешный валидный postback/commission event. Эти сценарии остаются отдельными release gates.

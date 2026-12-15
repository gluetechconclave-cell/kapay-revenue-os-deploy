# ACAT 3A.9 — Runtime Contract Reconciliation & Release Readiness

**Дата:** 2026-12-14  
**Режим:** read-only runtime audit + documentation  
**Ветка:** `docs/acat-evolution-core-2026-12-14`  
**Production mutations:** none.

## 1. Назначение этапа

3A.8 определил Capability Mesh. 3A.9 проверяет, где реальные контракты, схемы и ветки уже позволяют перейти к реализации, а где разрыв делает интеграцию небезопасной. Принцип: сначала доказать совместимость end-to-end, затем подключать.

## 2. Новые подтверждённые findings

### 2.1 CRM: RLS разрешает слишком широкое чтение

Прочитаны реальные `information_schema.columns` и `pg_policies` primary Supabase project.

Фактическая схема:
- `accounts`: `id, name, website, industry, company_size, country, city, notes, status, created_by, timestamps`; прямых `workspace_id` и `direction_id` нет.
- `contacts`: `id, account_id, full_name, email, phone, job_title, notes, created_by, timestamps`; прямых `workspace_id` и `direction_id` нет.
- `leads` уже содержит `direction_id` и `owner_id`.
- `opportunities` уже содержит `direction_id` и `owner_id`.
- `directions` — отдельная таблица с RLS.

Критическая деталь: policies `accounts_read_authenticated` и `contacts_read_authenticated` используют только `auth.uid() IS NOT NULL`. Это означает, что любая аутентифицированная учётная запись проходит условие SELECT независимо от workspace, direction, owner или assignment. Текущие INSERT/UPDATE policies проверяют `private.can_edit_any_direction()`, но это не сужает SELECT.

Решение:
- CRM multi-user / multi-tenant production: **NO-GO** до замены и тестирования SELECT authorization.
- Нельзя просто добавить `direction_id` в RLS policy: колонка отсутствует.
- Нужно выбрать единую ownership-модель для accounts/contacts: workspace ownership + account-parent inheritance + owner/creator/assigned-user rules; direction membership должен быть явным и непротиворечивым.
- Отдельно решить orphan contacts (`account_id IS NULL`) и перемещение контакта между accounts.
- Legacy `notes` остаются полями тех же строк; UI скрытие не заменяет RLS. Рассмотреть отдельную private notes relation с собственными policies и audit.
- Не выполнять DDL/RLS изменения на production в рамках этого этапа.

### 2.2 Affiliate stack: текущие статусы веток

Повторно прочитаны PR #13 и #16–#22:

| PR | Роль | Текущий статус | Решение |
|---|---|---|---|
| #13 | trusted click ingress | Draft, open, mergeable=false | NO-GO; контракт не совпадает с live handler |
| #16 | catalogue/workspace ownership | Draft, open, mergeable=true | review only |
| #17 | enrollment-aware postback protocol | Draft, open, mergeable=true | review only; нет подтверждённого CI в прежней сверке |
| #18 | atomic enrollment tracking/postback | Draft, open, mergeable=true | review only; SQL требует workspace-aware schema |
| #19 | Admitad adapter | Draft, open, mergeable=true | review only; CI был зелёным на проверенном прежнем SHA |
| #20 | Admitad sync runtime/scheduler | Draft, open, mergeable=false | NO-GO для merge/activation; причина mergeability не выводится без merge-conflict resolution |
| #21 | workspace-first affiliate UI | Draft, open, mergeable=true | review only; зависит от схемы/tenant RLS |
| #22 | ACAT docs | Draft, open, mergeable=true | оставить Draft/unmerged |

PR #18 содержит SQL contract для атомарной фиксации receipt + conversion + commission, но preflight требует workspace-aware таблицы/колонки, включая `workspaces`, `affiliate_workspace_offers`, `workspace_id`, `click_ref` и другие поля. Этот контракт не является доказательством готовности live production schema.

PR #20 содержит scheduler с безопасным default `SYNC_ENABLED=false`, `workers_dev=false` и header token. Код и тесты в Draft не подтверждают наличие deployed Worker, Cron Trigger, secret bindings или live Admitad OAuth. Не активировать.

### 2.3 Supabase issue scan

Новый scan завершил security, performance и health checks и вернул две warning findings:
- `auth_leaked_password_protection`: leaked-password protection выключена.
- `multiple_permissive_policies_public_affiliate_payout_routes_authenticated_SELECT`: две permissive policies для SELECT. Они имеют разные семантики: editors manage (ALL) и members read (SELECT). Не объединять без доказательства эквивалентности и regression tests.

### 2.4 Supabase development branch

Повторный branch inventory:
- `main` development branch: `MIGRATIONS_FAILED`.
- связанный preview project: `ACTIVE_HEALTHY`.

Это отдельный release blocker. Не reset/rebase/merge development branch вслепую. Сначала восстановить исходники всех миграций и сравнить фактическую схему с ожидаемым migration graph.

## 3. Contract readiness matrix

| Capability | Runtime evidence | Gap | Gate |
|---|---|---|---|
| GitHub → CI → Pages Preview | 3A.8 exact SHA had two successful Actions checks and Pages Preview | React preview branch policy skips docs branch | docs preview PASS; React preview not claimed |
| Supabase CRM read authorization | live policies read from pg_policies | authenticated-wide SELECT on accounts/contacts | NO-GO |
| Supabase affiliate click | live function v1 | no ingress token contract; public write path | NO-GO for direct smoke/traffic |
| Supabase affiliate postback | live v2 source read | query token fallback and separate writes | NO-GO for financial production |
| Cloudflare click ingress | draft source/tests in PR #13 | incompatible with live click function contract | disabled |
| Admitad scheduler | draft source/tests in PR #20 | no deployed cron/secret/OAuth evidence; PR nonmergeable | disabled |
| Atomic affiliate postback | draft SQL/test in PR #18 | required workspace schema absent/unconfirmed | staging-only design |
| Migration reproducibility | 20 live ledger rows | eight source files missing in inspected trees; dev branch failed | NO-GO |

## 4. Standard integration acceptance tests

Before any adapter is promoted from `discovered` to `tested`, run:
1. Schema compatibility against the live target and a clean isolated database.
2. Authentication: missing, invalid, expired, rotated and replayed credentials.
3. Authorization: owner, creator, assigned user, direction member, workspace member, admin, unrelated authenticated user, anonymous user.
4. Tenant isolation: two workspaces with colliding business identifiers; prove no cross-read/write.
5. Idempotency: same key/same payload, same key/different payload, concurrent duplicate, provider replay.
6. Failure semantics: timeout before write, timeout after commit, retry after unknown outcome, provider 429/5xx.
7. Privacy: no secret, token, raw PII or full webhook payload in logs/traces.
8. Financial atomicity: receipt + conversion + commission all commit or none; reversal/refund and reconciliation.
9. Deployment: exact commit SHA, CI evidence, preview URL, runtime inventory and rollback procedure.
10. Cost: quota/budget ceiling, bounded batch/page size, no paid fallback.

## 5. Next implementation order

**P0 — unblock data trust**
- recover original eight migration source files and provenance;
- repair/replace CRM SELECT policy model in an isolated branch only after ownership decision;
- add two-workspace RLS fixtures and negative access tests;
- verify legacy notes exposure and decide private notes model.

**P1 — unify affiliate contracts**
- align PR #13 ingress with the actual live click handler or design a versioned new endpoint; do not mix contracts;
- stage PR #18 atomic postback schema and concurrency tests against a clean migration baseline;
- reconcile PR #20 branch ancestry/conflict and rerun exact-head CI;
- keep Admitad scheduler disabled until provider auth, deployed bindings and end-to-end replay tests are evidenced.

**P2 — capability runtime**
- implement a minimal provider-neutral adapter interface in an existing runtime;
- reuse the existing registry and contract harness; do not create a second event bus;
- expose read-only health probes first; enable writes only per capability approval.

## 6. Decision record

- No migration, RLS, Auth setting, Edge Function, Worker, route, secret, OAuth scope, webhook or production deployment was changed.
- PR #13 and #16–#22 remain Draft/open/unmerged.
- PR #22 remains the documentation delivery vehicle.
- Do not label a service `connected` merely because its source exists or a deployed Worker exists.
- Do not label an adapter `tested` without exact-head CI and target-environment contract evidence.
- Do not claim production-ready while CRM access, migration provenance or financial atomicity remains unresolved.

**Engineering note:** the most useful next move is not to add more providers. It is to make the existing providers interchangeable without weakening data boundaries. A smaller mesh with explicit contracts, observable failures and proven isolation is more advanced than a larger mesh of unverified connections.

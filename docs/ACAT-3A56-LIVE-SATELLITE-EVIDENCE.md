# ACAT 3A.56 — Live Read-only Satellite Evidence & Refresh Contract

**Статус:** isolated candidate; Draft PR; no provider-side mutations.  
**Родитель:** 3A.55, exact HEAD `bfdad3a94fd5f2df4c9431dd29554cce5d1ae827`.  
**Назначение:** превратить реальные наблюдения GitHub, Cloudflare и Supabase в нормализованные, ограниченные по времени evidence-пакеты, пригодные для дальнейшего межсистемного анализа.

## 1. Инженерная идея

Evolution Core должен взаимодействовать с сателлитами не как набор разрозненных API-скриптов, а как единый контрольный слой:

- каждый провайдер имеет зарегистрированную capability и конкретный resource identity;
- каждое наблюдение содержит источник, способ получения, время, режим доступа и ограничения достоверности;
- данные нормализуются в общий контракт, проверяются на свежесть и целостность;
- любые противоречия и устаревшие наблюдения закрывают путь к автоматическому продвижению;
- результаты сравниваются между сателлитами по correlation/resource/commit lineage, а не по совпадению имён;
- статус интеграции никогда не повышается автоматически только потому, что API отвечает.

**Основной тезис:** подключённый инструмент — это канал наблюдения; адаптер проекта — отдельный runtime-компонент; production authority — отдельное разрешение.

## 2. Уровни зрелости интеграции

Статусы независимы и не подразумевают друг друга:

1. `discovered` — система найдена в инвентаре.
2. `configured` — заданы endpoint и конфигурация без доказательства успешной аутентификации.
3. `connected` — подтверждён безопасный канал аутентификации.
4. `observed` — получено актуальное read-only наблюдение с provenance.
5. `tested` — контракт и негативные сценарии проверены.
6. `preview_verified` — точный commit/resource проверен в Preview.
7. `production_deployed` — точная версия реально опубликована в Production.
8. `production_approved` — отдельно подтверждены безопасность, полномочия, rollback и владелец риска.

Переходы не транзитивны: например, `connected` не доказывает `observed`, а `production_deployed` не доказывает `production_approved`.

## 3. Live baseline, 2026-12-15

Файл `docs/evidence/acat-live-satellite-observations-2026-12-15.json` содержит три свежих read-only наблюдения. Время batch и отдельных наблюдений синхронизировано. SHA-256 рассчитывается локальным verifier; это digest целостности снимка, а не подпись провайдера.

### GitHub

- Canonical repo: `gluetechconclave-cell/kapay-revenue-os-deploy`.
- PR #93 открыт, Draft, mergeable; точный HEAD `bfdad3a94fd5f2df4c9431dd29554cce5d1ae827`.
- Девять связанных workflow runs завершились `success`, включая Application JS, Registry, cryptographic attestation, policy governance, dedicated 3A.55 gate, browser/endpoint smoke, deployment surface audit и persistent runtime recovery.
- Это проверка exact HEAD, а не разрешение на merge.

### Cloudflare

- Основной Pages `kapay-revenue-os`: production branch `main`, Preview для всех веток; production deployment на `adcea1cd596c150acf5866bf9f977177dda98b6b` успешен.
- Preview 3A.55 точного SHA `bfdad3a94fd5f2df4c9431dd29554cce5d1ae827` успешен: [3A.55 Preview](https://3bc58ade.kapay-revenue-os.pages.dev).
- React Preview: `root_dir=react-app`, `npm ci && npm run build`, output `dist`; Production отключён. Preview allowlist содержит только три именованные ветки и не включает ACAT feature branch. Последняя наблюдавшаяся попытка ветки 3A.53 была пропущена с `branch_config`; попытка 3A.55 не подтверждена как успешная.
- В инвентаре обнаружены Workers `acat-github-observer`, `autonomous-crypto-agi-trader`, `kapay-revenue-os-deploy`, `saas-admin-template`. Инвентаризация не доказывает bindings, routes, triggers или фактические caller paths.

### Supabase

- Проект `kapay-revenue-os`, ref `oliyosohbvroweyywzhf`, region `ap-southeast-1`, PostgreSQL 17, `ACTIVE_HEALTHY`.
- Migration ledger: 20 записей.
- Активны `affiliate-click` v1 и `affiliate-postback` v2; обе функции сообщают `verify_jwt=false`.
- Security check вернул открытый warning `auth_leaked_password_protection` (Leaked Password Protection выключена).
- Health checks в запрошенной категории завершились без warning findings. Это не заменяет аудит схемы/RLS и не закрывает ранее выявленные multi-tenant CRM риски.

## 4. Контракт наблюдения

Каждое наблюдение включает:

- `evidence_id`, `provider`, `resource_type`, `resource_id`;
- `observed_at`, `status=observed`, `access_mode=read_only`;
- `source_method`, `facts`, `limitations`.

Verifier:
- разрешает только зарегистрированные providers GitHub, Cloudflare, Supabase;
- отклоняет неизвестные providers, дубли ID, пустые resource references;
- требует read-only и observed, а не configured/connected;
- отклоняет будущее время, возраст более 24 часов и несогласованность времени batch;
- рекурсивно запрещает секретоподобные поля (tokens, passwords, private keys, service-role);
- выдаёт детерминированные SHA-256 digests для каждого observation;
- всегда возвращает `authority_granted=false`, `execution=not_executed`, `provider_mutations=false`, `production_approved=false`.

## 5. Архитектура взаимодействия

```text
       Provider APIs / Connected read-only tools
          | GitHub | Cloudflare | Supabase |
          +----------------+----------------+
                           |
                    Satellite Adapters
                  (capability + provenance)
                           |
                 Observation Normalizer
                           |
                Freshness / Integrity Gate
                           |
               Evidence & Correlation Layer
                  (3A.48 / 3A.49 / 3A.55)
                           |
                 Policy Guardian / Audit
                           |
               Q-Branch candidate comparison
                           |
                  Human review / promotion
```

3A.56 не создаёт второй event bus, queue, ledger, trust registry или credential store. Текущие connected provider tools используются как read-only control-plane channels. Этот этап не размещает новые API credentials в GitHub Actions, Cloudflare Workers или Supabase.

## 6. Q-Branch / «квантовая репликация»

«Квантовый формат» трактуется как инженерная модель параллельных гипотез:

1. Создать изолированные ветки-кандидаты с разными стратегиями нормализации/сопоставления.
2. Прогонять одинаковые immutable fixtures и adversarial cases.
3. Сравнивать детерминизм, false-accept rate, freshness, provenance coverage, latency и стоимость.
4. Переносить только проверенный код, контракты, тесты и документацию с lineage.
5. Не переносить credentials, private keys, customer data, trust state, production permissions и непроверенные решения.

Никакого самокопирования модели или автономного расширения полномочий не предполагается. «Самоулучшение» здесь — измеримый цикл Observe → Diagnose → Design → Test → Verify → Review → Release → Learn.

## 7. Следующие этапы

- **3A.57 — Adaptive Cross-Satellite Correlation:** связывать факты по resource IDs, commit SHA, deployment IDs, timestamps и correlation IDs; выявлять drift и противоречия.
- **3A.58 — Controlled Runtime Adapter Activation:** только после отдельного review — узкие runtime adapters с отдельными credentials, read-only scopes, timeout/rate limits, kill switch и audit.
- **3A.59 — Q-Branch Evaluation & Verified Promotion:** сравнение вариантов и продвижение только при прохождении одинакового набора тестов.

## 8. Ограничения и открытые вопросы

- Observation snapshot — точечный снимок на время сбора, не непрерывный мониторинг.
- SHA-256 без подписи провайдера не подтверждает происхождение данных криптографически; provenance опирается на журнал вызовов источника и сохранённые метаданные.
- Успешный API read не подтверждает, что сервис подключён к приложению как runtime adapter.
- React Preview остаётся ограниченным allowlist; не менять его автоматически.
- Supabase security warning остаётся открытым; CRM RLS и affiliate ingress требуют отдельных remediation stages.
- PR остаётся Draft; merge, production deploy, database migration, RLS, secret rotation, webhook activation и paid operations не входят в scope.

**Правило Evolution Core:** connect capabilities, not credentials; verify evidence, not assumptions; replicate proven behavior, never production authority.


## 9. Дополнительная read-only проверка Worker topology — 2026-12-15

Отдельная Cloudflare architecture discovery выполнена для всех четырёх обнаруженных Workers. Результаты сохранены как дополнительное observation `cloudflare-worker-topology` в evidence batch.

- `acat-github-observer`: workers.dev отключён; logs и traces включены; previews отключены. Наличие Worker не означает доступный публичный API.
- `kapay-revenue-os-deploy`: workers.dev и preview endpoint включены; traces выключены. Наличие endpoint само по себе не подтверждает вызовы из приложения.
- `autonomous-crypto-agi-trader`: workers.dev включён; logs, traces и previews выключены. Для эксплуатационной диагностики отсутствует наблюдаемость logs/traces.
- `saas-admin-template`: обнаружены отдельные D1 `admin-db` и Workflow `saas-admin-template-customer-workflow`. Эти ресурсы принадлежат шаблонному Worker-контексту и не должны копироваться в KAPAY без проверки владельца, данных, billing и границ изоляции.

Cloudflare architecture discovery является конфигурационным снимком. Она не доказывает реальный трафик, бизнес-вызовы, эксклюзивность маршрута или безопасность кода. Категория email triggers в discovery не поддерживается; отсутствие данных в этой категории не является отрицательным доказательством.

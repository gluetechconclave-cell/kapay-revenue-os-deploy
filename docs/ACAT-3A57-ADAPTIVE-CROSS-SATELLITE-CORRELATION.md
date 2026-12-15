# ACAT 3A.57 — Adaptive Cross-Satellite Correlation & Drift Intelligence

**Статус:** isolated candidate; Draft PR; read-only evidence only.  
**Parent:** 3A.56 exact HEAD 813cf750f5928a4e9ff1c12d73349ee312b1c69d.  
**Цель:** превратить независимые наблюдения GitHub, Cloudflare и Supabase в проверяемый граф отношений, который отличает точную связь от простого соседства, конфигурационного наблюдения и отсутствующего lineage.

## 1. Что меняется

3A.56 научил ACAT получать и нормализовать наблюдения. 3A.57 добавляет следующий уровень: **корреляцию между объектами разных провайдеров**.

Система должна доказывать каждую связь:
- PR → точный HEAD commit;
- commit → успешные checks именно этого SHA;
- commit → конкретный Pages deployment с тем же SHA;
- commit → отдельный Preview target, который мог быть успешно развёрнут или пропущен из-за branch policy;
- Supabase project → текущий migration ledger, Edge Functions и schema snapshots;
- commit → migration/function source lineage — только при наличии неизменяемого release manifest.

## 2. Свежий cross-satellite baseline

Evidence snapshot: docs/evidence/acat-adaptive-satellite-drift-2026-12-15.json.

### GitHub — подтверждено
- PR #95 остаётся open, Draft, не merged, mergeable.
- Head commit: 813cf750f5928a4e9ff1c12d73349ee312b1c69d.
- Три проверки на exact SHA завершились успешно: Application JavaScript, ACAT Live Satellite Evidence, Browser & Endpoint Smoke.

### Cloudflare Pages — две разные поверхности
- kapay-revenue-os: Preview deployment 8360a129-f832-4a70-8fe9-a6ca7374685a завершился success и содержит тот же exact commit SHA. Это доказанная связь GitHub → Pages Preview.
- kapay-revenue-os-react-preview: deployment для того же commit пропущен с branch_config. Это отдельный target; он не опровергает успех первого Pages project, но выявляет непокрытую preview surface.
- Production deployment не выводится из Preview. Никакой production promotion в этом этапе нет.

### Supabase — наблюдается, но release lineage не доказан
- Project oliyosohbvroweyywzhf — ACTIVE_HEALTHY, PostgreSQL 17, region ap-southeast-1.
- Migration ledger содержит 20 версий.
- affiliate-click v1 и affiliate-postback v2 активны; обе имеют verify_jwt=false. Для публичного ingress требуется отдельная проверка компенсирующей аутентификации и abuse controls.
- У функций наблюдаются source SHA-256 hashes, но hash без commit/release manifest не связывает функцию с конкретным GitHub commit.
- У public.accounts и public.contacts отсутствуют workspace_id и direction_id; это сохраняет ранее установленный NO-GO для multi-tenant CRM до отдельного ownership/RLS remediation.

**Ключевой разрыв:** текущий Supabase migration ledger и версии Edge Functions наблюдаются, но ни одна из них не связана с 3A.56 commit через неизменяемый release manifest. Поэтому статус release_lineage — unproven, а не matched.

## 3. Граф корреляции

```text
GitHub PR #95
    |
    | exact head SHA
    v
GitHub commit 813cf750...
    |                         |
    | checks on exact SHA     | deployed exact SHA
    v                         v
GitHub Actions PASS       Cloudflare Pages Preview PASS
                              |
                              +---- React Preview SKIPPED
                                    branch_config

Supabase project ACTIVE_HEALTHY
    |                  |                  |
    v                  v                  v
20 migrations     Edge Function v1/v2   CRM schema snapshot
    |                  |                  |
    +------------------+------------------+
                       |
            commit/release lineage
                   UNPROVEN
```

Граф не объединяет всё в один статус. Каждое ребро хранит тип связи, состояние доказательства и evidence references.

## 4. Семантика связей

| Статус ребра | Значение |
|---|---|
| verified | Точное проверяемое совпадение по immutable identifier |
| observed | Провайдер подтвердил наличие/состав ресурса, но не связь с конкретным релизом |
| unproven | Связь ожидаема, но доказательства lineage отсутствуют |
| blocked | Есть противоречие или запрет, требующий остановки |

Запрещено выводить exact release lineage из имени ветки, временной близости, совпадения версии функции или общего статуса ACTIVE.

## 5. Drift Intelligence

Verifier вычисляет findings, а не исправляет их:
- preview_surface_gap — один Pages target пропустил ветку из-за allowlist.
- lineage_gap — нет доказанной связи GitHub commit с migration ledger или deployed function artifact.
- workspace_and_direction_columns_absent — CRM schema snapshot не содержит нужных scoping columns.
- edge_function_auth_posture_review — verify_jwt=false требует проверки фактического ingress auth и rate/abuse controls.

Severity указывает приоритет анализа, не является автоматическим решением об исправлении.

## 6. Verifier contract

Ruby evaluator:
- проверяет уникальность node/edge IDs, endpoints и evidence references;
- проверяет freshness и clock skew;
- проверяет exact SHA для PR→commit, commit→workflow checks и commit→Pages deployment;
- отклоняет deployment correlation, если SHA не совпадает, статус не success или environment не Preview;
- классифицирует branch-config skip отдельно от успешного deployment;
- сохраняет unproven lineage как warning, не превращая его в verified edge;
- обнаруживает secret-like поля;
- рассчитывает детерминированный SHA-256 correlation digest;
- всегда выставляет authority_granted=false, execution=not_executed, provider_mutations=false, production_approved=false.

## 7. Архитектура и Q-Branch

```text
Provider observations (3A.56)
           |
      Normalization
           |
   Identity resolution
           |
   Correlation graph
           |
  Exact-link verification
           |
   Drift / gap findings
           |
   Policy Guardian (3A.52/55)
           |
 Q-Branch compare / review
           |
 Human-approved promotion
```

Q-Branch кандидаты могут экспериментировать с graph matching, conflict resolution, lineage manifests и drift scoring. Все кандидаты получают одинаковые fixtures; сравниваются false-positive/false-negative, доказательная полнота, latency и стоимость. Победитель не получает credentials, trust state или production authority.

## 8. Следующие этапы
- **3A.58 — Controlled Runtime Adapter Activation:** отдельные read-only runtime adapters, health probes, timeout/rate limits, kill switch, provenance и audit.
- **3A.59 — Q-Branch Evaluation & Verified Promotion:** параллельная оценка альтернативных correlation/adapter designs и контролируемое продвижение.
- **3A.60 — Release Lineage Manifest:** подписываемая привязка commit → migration bundle → function artifact → Pages/Worker deployment, с независимой проверкой issuer и rollback metadata.

## 9. Границы
- Snapshot — point-in-time, не непрерывный мониторинг.
- 3A.57 не добавляет runtime API clients и не хранит provider credentials.
- Не выполняются database writes, migrations, RLS/policy changes, Worker changes, Pages allowlist changes, secret changes, webhook activation, merge, production deploy или paid actions.
- Связи Supabase release lineage остаются unproven до появления immutable release manifest и независимого verification.

**Правило:** correlate exact identities, preserve uncertainty, surface drift, never invent lineage.


## 10. Совместимость с ранее созданным 3A.49

Реализация 3A.57 использует отдельные имена файлов `acat-adaptive-satellite-drift-*`. Существующие schema, script, tests и workflow 3A.49 сохранены без изменений. Новая корреляционная модель не подменяет и не ломает прежний evidence correlation contract.

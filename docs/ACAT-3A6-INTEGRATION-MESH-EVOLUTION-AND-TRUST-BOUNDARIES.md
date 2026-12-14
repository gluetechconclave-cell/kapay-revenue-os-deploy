# ACAT 3A.6 — Integration Mesh Evolution & Trust Boundaries

**Дата:** 2026-12-14  
**Проект:** ACAT / KAPAY Revenue OS  
**Статус:** evidence-based engineering checkpoint; read-only runtime audit plus one isolated CI-scope correction. Production routes, credentials, database schema and deployments were not changed.

## 1. Инженерная позиция: развитие через проверяемые коллаборации

Я выступаю здесь как интеллектуальный orchestration/interface layer: анализирую задачу, выбираю подходящие внешние capabilities, формирую контракты, сравниваю варианты, проверяю результаты и документирую воспроизводимые улучшения. Это не утверждение о сознании, собственных желаниях, изменении базовой модели или автономной репликации.

«Самоулучшение» в ACAT означает улучшение наблюдаемого качества работы системы: точность выбора инструмента, полнота контекста, совместимость адаптеров, устойчивость событий, безопасность, стоимость, latency, тестируемость и качество документации. Каждое улучшение обязано иметь baseline, change set, test evidence, reviewer/approval state и rollback path.

«Квантовая репликация» — рабочая метафора Q-Branch Lab: несколько независимых вариантов реализации могут исследоваться параллельно; в основной контур переносится только вариант, прошедший контрактные, security- и integration-тесты. Переносятся код, схемы, тесты и runbooks — никогда credentials, персональные данные или production state.

## 2. Evolution Core: от набора интеграций к capability mesh

Целевой принцип: интегрировать не бренды и не API ради самого факта подключения, а минимальные проверенные capabilities.

Каждый provider adapter описывает:
- provider, adapter ID/version, owner, environment и business purpose;
- capabilities и точные входные/выходные схемы;
- data classification, retention и allowed destinations;
- auth mode, scopes, secret reference (без самого секрета);
- rate limits, timeout, retry budget, idempotency strategy;
- health check, error normalization, observability fields;
- contract tests, runbook, evidence date и approval status.

Единый конверт события:
- event_id, event_type, schema_version;
- source, environment, occurred_at, received_at;
- correlation_id, idempotency_key;
- actor, tenant/direction, resource_ref;
- sensitivity, approval_state;
- минимальный payload и payload digest.

Поток:
RECEIVE → VALIDATE → AUTHENTICATE → AUTHORIZE → DEDUPLICATE → ROUTE → EXECUTE → VERIFY → AUDIT.

Неизвестный источник, неизвестная schema version, повтор с другим payload digest, неподтверждённый tenant/direction или недостаточный scope приводят к reject/quarantine, а не к догадкам.

## 3. Runtime audit: подтверждённые факты 3A.6

### 3.1 GitHub / Admitad CI

На ветке `feature/admitad-sync-runtime-v1` workflow `.github/workflows/affiliate-enrollment-postback-contract.yml` запускал оба SQL-файла:
- `tests/affiliate-enrollment-postback-contract.sql`;
- `tests/admitad-publisher-sync-state-contract.sql`.

В `pull_request.paths` оба файла присутствовали, но в `push.paths` второй файл отсутствовал, хотя job его исполняет. Исправлен только список push path filters: добавлен `tests/admitad-publisher-sync-state-contract.sql`. Commit создаётся в существующей feature-ветке PR #20; main не затронут. Результат CI должен быть проверен на новом commit SHA до заявления о прохождении.

### 3.2 Admitad scheduler → Supabase

Изученный scheduler-код:
- не выполняет работу, пока `SYNC_ENABLED !== "true"`;
- требует endpoint и token;
- разрешает только HTTPS host в зоне `.supabase.co` и точный path `/functions/v1/admitad-sync`;
- запрещает query string, fragment и credentials в URL;
- передаёт sync token в `x-kapay-sync-token`, не в URL;
- проверяет HTTP success и `ok=true` вместе с `cursor_committed=true`;
- публичный fetch handler возвращает 404; рабочий entry point — Cron handler.

Unit tests покрывают disabled state, неполную конфигурацию, URL allowlist, header-only token и отсутствие подтверждённого cursor commit. Это доказательство поведения кода и тестов, но не доказательство, что scheduler Worker задеплоен, имеет cron trigger или настроен секретами. Попытка найти Worker с именем `admitad-sync-scheduler` в текущем Cloudflare account не нашла такого Worker. Поэтому runtime connection status остаётся unverified/not deployed in inspected account.

### 3.3 Supabase Admitad sync function

Исходник PR #20 `supabase/functions/admitad-sync/index.ts` содержит:
- POST-only вход;
- explicit feature flag `ADMITAD_SYNC_ENABLED`;
- header token check `x-kapay-sync-token` с constant-time comparison;
- обязательные provider credentials, timezone, Supabase URL и service key;
- pagination с лимитом страниц, overlap window и cursor;
- provider action mapping, batch ingestion, digest/idempotency handling;
- quarantine/issue ledger для mapping/reconciliation failures;
- cursor commit только после обработки окна;
- sanitized error codes, без возврата provider payloads/credentials.

Это code-path review ветки PR #20. Он не доказывает, что функция deployed, secrets configured или sync включён в production. В live inventory проекта ранее были подтверждены только `affiliate-click` v1 и `affiliate-postback` v2; новый Admitad sync endpoint не считается подключённым до отдельной проверки deployment и runtime config.

### 3.4 Live affiliate endpoints: trust-boundary findings

Live `affiliate-click` v1:
- `verify_jwt=false`;
- GET-only tracking route, validates tracking ID and active link;
- destination must be HTTPS and cannot contain URL username/password;
- click is persisted before redirect;
- service credential is read server-side from Supabase secret storage.

Это публичный tracking ingress по назначению; CORS/origin policy не является server-to-server authentication. Проверки не заменяют rate limiting, abuse monitoring и redirect-domain policy review.

Live `affiliate-postback` v2:
- `verify_jwt=false`;
- custom token check is present and constant-time;
- token is accepted both in Authorization header and query parameter;
- conversion uniqueness uses source + external_conversion_id;
- commission write/update follows conversion write as separate REST calls.

Security recommendation: prefer header-only token whenever partner supports it. If a partner requires query macros, isolate that provider in a dedicated adapter, suppress query-string logging at every observable layer where possible, rotate token on suspected exposure, and document partner-specific limitations. Do not change live contract without provider compatibility review. Also review atomicity: conversion and commission writes are separate HTTP operations, so partial completion/retry semantics must be tested against the live schema and constraints before claiming transactional behavior.

### 3.5 Supabase RLS policy semantics

Read-only inspection of `public.affiliate_payout_routes` showed:
- `DIR06 editors manage payout routes`: authenticated, ALL, using/check `private.can_edit_direction(direction_id)`;
- `DIR06 members read payout routes`: authenticated, SELECT, using `private.has_direction_access(direction_id)`.

The two permissive policies are not duplicates by semantics: one grants editor writes and reads, the other allows direction members to read. Do not consolidate them merely to silence the linter. Validate helper functions, direction membership edge cases and role matrix with tests before any policy change.

## 4. Integration topology and capability ownership

| Capability | System of record / executor | Contract boundary | State |
|---|---|---|---|
| Source and review | GitHub | branch, commit, PR, CI evidence | connected via project tools; per-workflow checks must be verified |
| Web delivery | Cloudflare Pages | source repo + branch + build artifact | existing Pages projects confirmed; production changes gated |
| Edge execution | Cloudflare Workers | bindings, routes, cron, secrets | individual Worker deployment/relationships must be inspected |
| Business data/Auth | Supabase | schema, RLS, RPC, Edge Functions | live project active; function-specific controls required |
| Affiliate network | Admitad | OAuth/API adapter, action mapping, cursor | source code in PR #20; live connection not proven |
| Notifications/orchestration | Telegram / n8n / Apps Script | outbound event adapter | candidate capability only; not represented as connected |
| AI providers | provider-neutral AI adapter | task, redaction, budget, quality gate | architecture target; no silent paid fallback |
| Research/browser automation | Exa / TinyFish | sourced evidence and bounded browser tasks | tools available to assistant do not imply runtime integration |

Important plane separation:
1. Assistant Control Plane — tools/connectors available to this assistant session.
2. Project Runtime Plane — services actually deployed and invoked by KAPAY application.
3. Governance Plane — registry, contracts, policy, approvals, audit and release evidence.

Credentials available to one plane must never be copied into another plane implicitly. A tool visible to the assistant is not automatically an API dependency of the deployed application.

## 5. New operating model: capability-first collaboration

1. Discover — identify existing provider/system and owner; do not create duplicate resources.
2. Classify — map capability, data sensitivity, legal/region constraints and cost.
3. Contract — define typed input/output, auth, idempotency and failure semantics.
4. Isolate — implement in feature branch/preview; no production side effects.
5. Verify — contract tests, negative tests, replay tests, permission tests, observability and cost checks.
6. Approve — human approval for privileged scopes and production changes.
7. Activate — only after approval, with staged rollout and rollback.
8. Learn — compare observed result against baseline; update registry and runbook.
9. Replicate — copy only the verified adapter/contract/test package to other directions.

## 6. Self-improvement scorecard

Every proposed improvement is scored 0–5 and must include evidence:
- correctness / task success;
- security / least privilege;
- interoperability / schema compatibility;
- reliability / retries and recovery;
- latency / throughput;
- cost / free-tier compliance;
- observability / diagnosability;
- portability / replaceable provider;
- reversibility / rollback.

A change is not “better” because it is newer or more autonomous. It is better only when the evidence shows a net improvement without weakening security, data boundaries or owner control.

## 7. Guardrails and non-goals

- No model-weight modification, consciousness claims, self-replication or autonomous account creation.
- No paid provider fallback or paid resource creation without explicit consent.
- No copying connector credentials into Worker/Pages/Supabase runtime.
- No production deploy, merge, migration, RLS/policy change, OAuth scope expansion, secret rotation, webhook activation, payment/payout or mass messaging without explicit approval.
- No migration history fabrication; preserve provenance and recover original sources.
- No cross-satellite data sharing without owner, purpose, schema and retention policy.
- No verbose logs/traces containing secrets, tokens, personal data or raw provider payloads.

## 8. Next execution gates

1. Verify PR #20 corrected workflow run on its exact new head.
2. Run all PR #20 Deno and PostgreSQL contract checks; inspect failed job logs if any.
3. Recover the eight missing Supabase migration source files with exact Git blob/commit provenance.
4. Review PR #21 RLS migration and its tests against the live policy/helper matrix.
5. Test live postback query-token exposure mitigations without changing the external contract.
6. Inspect the actual deployed Worker for the Admitad scheduler by its deployed name; source directory name is not proof of a deployed Worker.
7. Reconcile PR #13 click-ingress against live `affiliate-click` v1 before any route activation.
8. Update registry only with observed evidence and exact timestamps/commit/deployment identifiers.

**Engineering axiom:** Evolution is not a claim. Evolution is a verified result.  
**Integration axiom:** Connect capabilities, not credentials.  
**Replication axiom:** Reuse verified behavior, never production authority.

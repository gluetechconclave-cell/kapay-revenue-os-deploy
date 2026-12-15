# ACAT 3A.60 — Federated Skill Sandbox, Supply-Chain Attestation & Controlled Promotion

**Статус:** Draft / read-only evidence / offline Ed25519 evaluator / human-review only.  
**Подслой:** Signed Release Lineage & Verified Runtime Integration.  
**Ветка:** `feature/acat-3a60-federated-skill-sandbox-supply-chain-attestation-controlled-promotion`  
**База:** существующий commit 3A.59 `f7627f49339757b78dfe97b5efd814c3a532e1c3`.

## Назначение

Этот документ расширяет уже обозначенный в Evolution Architecture контур 3A.60 Skill Supply-Chain Gate. Проверка происхождения runtime-релиза — обязательный подслой допуска артефактов к human review; она не заменяет существующий skill-artifact evaluator, SBOM/scan evidence или sandbox-plan contract.

Перевести интеграции из модели «API отвечает» в модель **проверяемого происхождения релиза**. Один immutable release manifest связывает GitHub source/CI, Cloudflare Pages deployment, Supabase migration ledger и Edge Function runtime. 3A.60 повторно использует криптографический verifier 3A.40; новый параллельный trust engine не создаётся.

## Архитектура взаимодействия

- GitHub — canonical source, PR, branch, commit, CI evidence и migration source files.
- Cloudflare Pages — delivery plane: deployment ID, environment, source repository, branch, exact deployed commit. Pages и Workers остаются разными runtime-поверхностями.
- Supabase — system of record для schema, migration ledger и Edge Functions.
- Governance plane — pinned trust registry, revocation snapshot, approvals, audit и rollback.
- Assistant control plane (GitHub/Cloudflare/Supabase connectors, Exa, TinyFish) не считается частью runtime приложения только потому, что доступен из ChatGPT.
- PostHog, Vercel, n8n, Apps Script, Telegram, Admitad и Rewardful остаются кандидатами, пока не подтверждены точный resource ID, owner, scope, read-only health contract и cost policy.

## Живое read-only наблюдение 2026-12-15

Снимок: `docs/evidence/acat-release-lineage-snapshot-2026-12-15.json`.

### GitHub → Cloudflare

- Branch/commit: `feature/acat-3a60-federated-skill-sandbox-supply-chain-attestation-controlled-promotion` / `f7627f49339757b78dfe97b5efd814c3a532e1c3`.
- Exact-head Actions: 36/36 завершены успешно.
- Cloudflare Pages Preview: `https://eb8c4163.kapay-revenue-os.pages.dev`, deployment ID `eb8c4163-3b82-422a-b7f4-877b71501e6a`.
- Deployment commit и source repository совпадают с GitHub.
- Production branch остаётся `main`; production deploy не выполнялся.
- Git commit отмечен GitHub как unsigned. Это отдельный факт, не подменяемый release manifest signature.

### Supabase

- `oliyosohbvroweyywzhf`: `ACTIVE_HEALTHY`, PostgreSQL 17.
- Все 20 live migration version/name записей сопоставлены с 20 SQL source paths в Git tree. Git blob IDs сохранены как Git object identifiers.
- Supabase migration ledger не предоставляет checksum реально применённого SQL. Поэтому runtime migration content lineage остаётся недоказанной; Git blob SHA нельзя выдавать за SHA-256 runtime checksum.
- `affiliate-click` v1 и `affiliate-postback` v2: ACTIVE. Live source body каждой функции совпал побайтно с GitHub source в проверенной ветке; SHA-256 совпал с Supabase `ezbr_sha256`.
- У обеих функций `verify_jwt=false`. Это не автоматический вывод о дефекте: нужен раздельный function-level authentication review. Статус в снимке — `pending`.

## Release manifest и криптографическая проверка

Manifest canonicalized, затем хэшируется SHA-256. Подписи provider evidence передаются существующему 3A.40 Ed25519 verifier, который проверяет ключи, issuer/provider binding, срок действия, pinned trust registry и revocation snapshot. Минимум два независимых подписанта должны подписать один и тот же manifest payload.

Evaluator проверяет:
1. GitHub repository/branch/commit и exact-head CI.
2. Cloudflare Pages project/deployment/environment/status/source/commit.
3. Supabase project identity, полный migration version/name ledger и наличие source artifact IDs.
4. Runtime SQL SHA-256 для каждой миграции — отсутствие даёт `hold`, mismatch даёт `quarantine`.
5. Edge Function name/version, exact source parity, runtime SHA-256 и auth-review status.
6. Любое несовпадение resource identity, signed payload или artifact digest закрывает gate.

## Текущий вердикт

**`hold` для skill/release promotion.** GitHub → Pages commit binding подтверждён. Supabase migration ledger совпадает по версии/имени, но applied SQL checksums отсутствуют. Edge Function source parity подтверждён, но auth review не завершён. Подписанный release manifest с двумя проверенными signer evidence пока не предоставлен. Это честное разделение успешной доставки и готовности к production.

## Q-Branch / «квантовая» эволюция

Q-Branch — изолированные варианты контрактов и адаптеров, сравниваемые на одинаковых pinned fixtures, benchmark и policy. Сохраняются Pareto trade-offs качества, безопасности, стоимости и latency. Выбранный кандидат может получить только `eligible_for_human_review`. Никакого auto-promotion.

Репликация означает перенос проверенных schemas, code modules, prompt templates, adapters, workflows, fixtures и документации с provenance. Запрещено копировать secrets, private keys, credentials, customer data, model identity, trust roots, permissions и production authority. Базовая модель самопроизвольно не модифицируется; эволюционирует версия инструментов, адаптеров, тестов и процедур.

## Контур постоянного улучшения

`OBSERVE → NORMALIZE → CORRELATE → ATTEST → BENCHMARK → REVIEW → APPROVE → RELEASE → RECHECK`

- Один факт — один system of record.
- Capability-scoped APIs вместо широких полномочий.
- Correlation ID, idempotency и audit для внешних действий.
- Free-tier-first; платные fallback не включаются молча.
- Preview и production не смешиваются.
- Каждый provider evidence имеет observed_at, freshness ceiling, resource identity и явную границу доказательства.
- Сбои, drift и несовпадения направляются в hold/quarantine, а не маскируются score.

## Обязательные блокеры до promotion

1. Получить две независимые подписи release manifest через доверенный 3A.40 контур.
2. Получить runtime checksum applied SQL migrations из deployment pipeline либо признать migration content lineage недоказанной.
3. Завершить function-level auth review `affiliate-click` и `affiliate-postback`.
4. Повторить read-only snapshot и cryptographic verification.
5. Только затем представить конкретный promotion plan человеку.

## Safety boundary

CI выполняет только offline evaluator и synthetic tests; никаких provider API вызовов. Нет миграций, DB writes, RLS changes, Edge Function deploy, Worker/Pages config changes, webhook activation, secrets/OAuth changes, merge, production deploy или paid action. Все runtime action flags остаются false. PR остаётся Draft.

**Главный принцип:** не «система заявляет готовность», а каждое ребро интеграции предъявляет собственное доказательство, время наблюдения, точную идентичность ресурса и границу достоверности.

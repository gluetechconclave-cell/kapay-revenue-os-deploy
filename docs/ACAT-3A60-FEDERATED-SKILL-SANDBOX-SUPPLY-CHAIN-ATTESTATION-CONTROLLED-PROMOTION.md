# ACAT 3A.60 — Federated Skill Sandbox, Supply-Chain Attestation & Controlled Promotion

**Статус:** Draft / offline evidence gate / human-review only.  
**База:** 3A.59 Verified Skill Replication.

## Цель
Контур допуска skill artifacts: inventory → provenance → SBOM → scan evidence → constrained sandbox plan → rollback proof → human approval.

## Контракт
- Allowlist типов из 3A.59; inventory файлов: path, SHA-256 reference, size.
- Provenance: subject digest, source, builder, timestamp, signature reference, pinned trust-root digest.
- SBOM: SPDX 2.3 или CycloneDX 1.6.
- Обязательные evidence: static analysis, dependency audit, malware scan, secret scan. Malware finding → quarantine; неполный, stale или не-clean отчёт → hold.
- Sandbox plan: read-only, CPU/memory/time limits; deny network, credentials, process spawn, provider calls и writes.
- Rollback: previous release digest, validation evidence и owner.

## Граница sandbox
3A.60 не запускает код, контейнеры или артефакты. Проверяются только метаданные и evidence references. Это **не реальная изоляция** и не malware scanner. Настоящий sandbox требует isolated runner, OS/container enforcement, egress deny, ephemeral filesystem, quotas, secretless runtime и независимого security review.

## Решения
- `skill_package_eligible_for_human_review` — только кандидат на human review.
- `hold` — неполные/устаревшие данные.
- `quarantine` — path traversal, запрещённые поля/полномочия, malware finding или subject mismatch.

## Федеративная интеграция
3A.53–3A.54: benchmark/calibration/evidence feedback; 3A.55: human-governed admission; 3A.56: orchestration proposal; 3A.57–3A.58: runtime safety/attestation; 3A.59: artifact/Q-Branch eligibility. 3A.60 — supply-chain gate.

GitHub — source/CI/evidence; Cloudflare Pages и Workers — раздельные поверхности; существующий Supabase — system of record. Новые базы, event bus, scheduler и model registry не создаются. Внешние AI/search/automation сервисы — заменяемые capability-scoped adapters.

## Authority
Нет artifact execution, network, credentials, provider calls, Memory/DB writes, promotion, route/trust/permission/budget mutation, merge, deploy или production mutation. Human approval и rollback plan обязательны.

## Ограничения
Digest не доказывает происхождение/безопасность. Signature reference не проверяется криптографически этим evaluator. SBOM и scanner status — заявленные evidence, не независимая сертификация.

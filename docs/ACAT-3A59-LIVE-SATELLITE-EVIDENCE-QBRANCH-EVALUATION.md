# ACAT 3A.59 — Live Satellite Evidence & Q-Branch Evaluation

**Статус:** Draft / read-only live evidence snapshot + offline deterministic evaluator.  
**База:** PR #103, ACAT 3A.58 Federated Runtime Attestation & Adaptive Resilience.

## Цель

Перевести интеграции из набора отдельных подтверждений в единый evidence graph: GitHub source and CI, Cloudflare Pages delivery, Supabase management/data governance. На каждом ребре фиксируются точная идентичность ресурса, время наблюдения, происхождение данных, статус и ограничение доказательства.

3A.59 также вводит Q-Branch differential evaluation: несколько вариантов адаптера сравниваются на одинаковых synthetic fixtures, с одинаковыми контрактами и safety gates. Победитель может быть только предложен человеку на review; автоматической активации или переноса authority нет.

## Живое read-only наблюдение

Снимок `docs/evidence/acat-live-satellite-snapshot-2026-12-15.json` получен через уже подключённые read-only поверхности GitHub, Cloudflare и Supabase. Новые аккаунты, OAuth scopes, токены, платные сервисы или отдельные базы не создавались.

| Сателлит | Подтверждено | Граница доказательства |
|---|---|---|
| GitHub | PR #103, exact HEAD, 34/34 Actions checks successful | PR remains Draft; CI evidence is commit-bound |
| Cloudflare Pages | Preview deployment `dbe43230` built exact same HEAD and succeeded | Pages Preview does not prove Worker runtime or production approval |
| Supabase | Project ACTIVE_HEALTHY, PostgreSQL 17, 20 migrations, two active Edge Functions | GitHub-to-migration/function source lineage remains unproven |

### Обнаруженные release blockers

- `accounts` and `contacts` do not have `workspace_id` or `direction_id`.
- Their SELECT policies currently check only that `auth.uid()` is not null; they do not enforce workspace/direction isolation.
- Supabase reports leaked-password protection disabled.
- Supabase reports multiple permissive SELECT policies on `affiliate_payout_routes`.
- `affiliate-click` v1 and `affiliate-postback` v2 both have `verify_jwt=false`; their function-level authentication contracts require separate review.
- The migration ledger has 20 entries, but the exact source-to-deployment lineage for migrations and Edge Function versions is not cryptographically bound to the GitHub release commit.

Поэтому общий результат снимка — `hold`, хотя GitHub → Cloudflare Preview commit lineage совпадает точно. Это не ошибка интеграции: это корректное разделение успешной доставки и production readiness.

## Q-Branch scoring

Кандидаты сравниваются по фиксированным весам:

| Критерий | Вес |
|---|---:|
| Contract conformance | 30% |
| Security controls | 25% |
| Test pass rate | 20% |
| Evidence freshness | 15% |
| Exact resource binding | 10% |

Hard gates: synthetic benchmark only, read-only, verified resource binding, secret redaction, exact-head CI pass, no provider mutations, no production approval. A failed gate excludes the candidate regardless of score. Ties and scores below threshold result in `hold`.

Scoring never grants authority. The highest eligible candidate can only receive `best_candidate_for_human_review`.

## Integration topology and collaboration model

- **GitHub** is the canonical source, change history and CI evidence plane.
- **Cloudflare Pages** is the delivery/preview plane; Workers and Pages are different execution surfaces and must not be conflated.
- **Supabase** remains the system of record; schema, RLS, Edge Functions and migration provenance are independently governed.
- **Exa / TinyFish** remain research and browser-agent capabilities in the assistant control plane; they are not assumed to be deployed app runtime dependencies.
- **PostHog / Vercel / n8n / Apps Script / Telegram / Admitad / Rewardful** remain candidates until exact project ownership, auth scopes, live resource identity and a read-only health contract are evidenced.

The assistant control plane, project runtime plane and governance plane stay separate. Tool availability is not the same as an application integration.

## Evolution / self-improvement doctrine

ACAT can evolve its integration behavior through controlled candidate branches, adapters, evaluation fixtures and verified contract transfer. This is engineering-level self-improvement, not self-modification of the underlying model or autonomous replication of credentials or production authority.

`OBSERVE → NORMALIZE → CORRELATE → BENCHMARK → REVIEW → APPROVE → RELEASE → RECHECK`

- Replicate verified behavior, never credentials, identity, customer data or authority.
- Prefer capability-scoped APIs over broad account access.
- One business fact has one system of record.
- Free-tier-first; no silent paid fallback.
- Every external action must have correlation, idempotency and audit evidence.
- No production changes, writes, migrations, RLS changes, Worker activation or webhook activation in this stage.

## Limitations

- The committed snapshot is point-in-time evidence and ages out; it is not continuous monitoring.
- CI validates the committed snapshot structure and synthetic Q-Branch fixtures. CI does not call provider APIs or read credentials.
- A successful provider API read does not prove the application's end-to-end data plane. Manifest and verifier-report digests are references in this stage; the evaluator does not perform cryptographic signature verification.
- Supabase migration/function release lineage requires a signed manifest binding immutable source artifact digests to deployed artifact versions.
- The Q-Branch test scores are synthetic and do not claim measured production latency or throughput.

## Acceptance

- Exact cross-provider commit/repository/branch matching is recomputed, not trusted from a free-form claim.
- Missing, stale, future-dated, mismatched or degraded evidence fails closed.
- Unsafe or ambiguous Q-Branch candidates cannot be selected.
- Deterministic report digest and adversarial tests pass.
- All authority flags remain false; PR remains Draft.

# ACAT 3A.45 — Federated Integration Observability & Capability Alignment

**Status:** Draft / read-only evidence reconciliation.  
**Parent:** ACAT 3A.44 lineage governance, PR #75, exact base `f65165ae0763a0d70989f44d77ab466bbb401c3c`.  
**Purpose:** turn the integration catalogue into a verifiable cross-system operating picture without creating duplicate infrastructure or granting execution authority.

## Executive engineering position

ACAT does not integrate services by collecting credentials or declaring every available tool "connected". It federates narrowly defined capabilities, evidence and contracts. Every satellite remains the owner of its own identity, data, policy and runtime. The ACAT layer correlates observations, checks compatibility and exposes safe next actions for human review.

**Evolution is a verified result, not a capability claim.** The assistant's contribution is orchestration design, research, contract normalization, test generation, comparison and audit explanation. External services provide bounded capabilities through their supported APIs. This does not modify the underlying model, create autonomous model copies or confer authority on the assistant.

## Current evidence snapshot (2026-12-15)

### GitHub
- Repository: `gluetechconclave-cell/kapay-revenue-os-deploy`.
- PR #75 is Draft/open/unmerged; exact HEAD `f65165ae0763a0d70989f44d77ab466bbb401c3c`.
- Exact-head Registry Validation, Application JavaScript and Browser/Endpoint Smoke runs were observed as successful.
- The separate knowledge/Q-Branch branch is currently at `f28a8196739d5a9a04597e01422e1fa58e57e15b`; compare against PR #73 federation line reports **8 ahead / 20 behind**, common ancestor `e41758c65dffa030019f5c08448077c8df208a9b`.
- The knowledge line's latest observed push and pull-request checks, including semantic graph, benchmark, Q-Branch and verified-knowledge gate, completed successfully. This validates those CI jobs on that candidate head; it does not authorize merging it.
- An existing branch named `feature/acat-3a45-federated-alignment-monitor` points to the same candidate commit. It is not a canonical PR and must not be confused with this new PR #75-descended line.

### Cloudflare
- Existing Pages project `kapay-revenue-os` uses production branch `main`, root `/`, output directory `.`, and no build command.
- A Pages Preview for candidate commit `f28a819...` was observed successful. Pages Preview is not a Worker deployment.
- Worker inventory includes `acat-github-observer` and `kapay-revenue-os-deploy`; their deployments are independently versioned from Pages.
- `acat-github-observer`: observability enabled; logs and traces persist; query-string redaction enabled.
- `kapay-revenue-os-deploy`: observability enabled; logs persist; query-string redaction is **disabled**; traces are disabled. This is a configuration risk requiring a separate review of what may enter query strings/logs. This stage does not change it.
- The latest observed deployment for `kapay-revenue-os-deploy` predates the current ACAT candidate line. No Worker deployment for PR #75 or the knowledge candidate was established.

### Supabase
- Previously observed project state was ACTIVE_HEALTHY, but the development `main` migration branch had MIGRATIONS_FAILED and known CRM RLS / affiliate ingress concerns remain open.
- This stage did not refresh Supabase evidence. Therefore current Supabase readiness is **stale/unverified for this snapshot** and cannot be promoted to connected, healthy or production-ready.
- No migration, RLS, data or function configuration was changed.

### Other satellites
- Exa and Context7 are available as research/documentation tool surfaces; TinyFish as an authorized browser workflow surface; PostHog as an analytics tool surface; Vercel as a deployment/tool surface. Tool availability is not proof of KAPAY runtime wiring, tenant configuration, credentials, data flow or production integration.
- n8n, Apps Script, Telegram, Admitad and Rewardful runtime connections were not established by this audit. Their contracts remain planned/unverified.
- No paid service or quota-consuming write action was used.

## Capability federation model

| Plane | Responsibility | Source of truth |
|---|---|---|
| Source & provenance | code, branch, commit, PR, CI artifacts | GitHub |
| Edge/runtime | Worker scripts, versions, routes, bindings, logs policy | Cloudflare |
| Application/data | schema, RLS, functions, migration ledger | Supabase |
| Research | documentation, technical sources, discovery | Exa / Context7 |
| Browser workflows | authorized navigation and extraction | TinyFish |
| Product telemetry | minimized events, funnels, errors | PostHog |
| Deployment alternatives | app build and release metadata | Vercel |
| Orchestration | schedules, retries, human approval, idempotency | n8n / Apps Script (unverified) |
| Notifications | operator signal and approval request | Telegram (unverified) |
| Monetization | attribution, click, conversion, payout contracts | Admitad / Rewardful (unverified) |

No new system of record is introduced. Existing registries, ledgers and provider-native data remain authoritative. ACAT stores references and sanitized evidence summaries only.

## Shared evidence envelope

Each observation should bind:
- provider and exact resource identity;
- operation/capability and read/write classification;
- observation timestamp, expiry/freshness and environment;
- exact commit, deployment/version or schema/migration identity where applicable;
- sanitized claim set, source reference and payload digest;
- authorization provenance and reviewer/approval reference when relevant;
- correlation ID and deterministic report digest.

Evidence states are `observed`, `unavailable`, `stale`, `not_observed` and `not_connected`. Never infer `connected` from tool discovery, `healthy` from a single successful API read, or `production_ready` from a Preview or synthetic test.

## Event and collaboration contract

Future event flow follows:

`DISCOVER → NORMALIZE → VALIDATE → AUTHENTICATE → AUTHORIZE → DEDUPLICATE → ROUTE → EXECUTE (only if approved) → VERIFY → AUDIT`.

A shared envelope carries `event_id`, `correlation_id`, `provider`, `resource`, `capability`, `schema_version`, `occurred_at`, `expires_at`, `idempotency_key`, `classification`, `evidence_ref` and `approval_ref`. Provider adapters must declare exact scopes, data classes, rate/cost ceilings, retry semantics, idempotency support, side effects, compensation and revocation behavior.

Read-only observation is the default. Writes are disabled unless a separate request has exact resource scope, verified identity, current authorization, budget, idempotency/rollback contract and explicit human approval. Unknown or contradictory evidence fails closed.

## Q-Branch evolution and knowledge integration

The semantic evidence graph, cross-satellite benchmark and Q-Branch evaluator are complementary candidate modules. They are not merged by copying their divergent branch history. Porting sequence:
1. pin source commit and artifact digests;
2. retain their original candidate branch unchanged;
3. map each artifact to the canonical 3A.43/3A.44 contracts;
4. adapt shared architecture and registry changes manually in this PR-descended line;
5. run each candidate's tests against pinned fixtures and common policy;
6. compare quality, regressions, cost and latency only when measured evidence exists;
7. require review before any artifact or knowledge promotion.

Parallel branches are the "quantum" metaphor: isolated hypotheses evaluated under the same fixtures and acceptance gates. No model weights, identity, credentials, trust, permissions, customer data, budgets or execution authority replicate.

## Immediate findings and gates

1. **Lineage drift:** 3A.44 snapshot in PR #75 records 6/20, while the live compare now reports 8/20. Refresh the snapshot before canonical promotion.
2. **Worker log hygiene:** query-string redaction is disabled on `kapay-revenue-os-deploy` while logs persist. Review potential sensitive query parameters and redact at source before enabling additional telemetry. No settings changed here.
3. **Pages/Workers separation:** Pages Preview and Worker deployment evidence are distinct. A successful Pages Preview cannot satisfy Worker source/build/deployment checks.
4. **Supabase freshness:** re-read project, migration ledger, RLS policies and Edge Function contracts before any integration promotion. Known CRM and affiliate risks remain release blockers.
5. **Provider wiring:** Exa, Context7, TinyFish, PostHog and Vercel tool availability does not prove that KAPAY app runtime invokes them. Build explicit adapter evidence before making that claim.
6. **Orchestration/monetization:** n8n, Apps Script, Telegram, Admitad and Rewardful remain unverified; do not invent endpoints, tokens, webhook state or successful conversions.

## Next implementation increments

- Add a read-only evidence collector per provider using existing authorized connectors and strict allowlists.
- Add cross-provider drift checks for source SHA ↔ CI SHA ↔ Pages deployment SHA ↔ Worker version provenance ↔ Supabase migration source.
- Add freshness/expiry, revocation and evidence contradiction reporting.
- Add sanitized operational SLOs: availability, latency, error rate, retries, quota headroom and deployment freshness. No raw payloads, query strings, secrets or personal data in telemetry.
- Introduce shadow-only event replay with deduplication and no external side effects.
- Only after evidence and security gates pass, request a separately scoped human approval for any runtime adapter activation.

## Explicit non-actions

No merge, rebase, cherry-pick, branch deletion, production deployment, Worker settings change, secret access, OAuth scope expansion, webhook activation, Supabase migration/RLS/data change, customer messaging, payment or paid action occurred in this stage.

**Engineering principle:** connect capabilities, not credentials; replicate verified artifacts, never authority; preserve uncertainty instead of manufacturing certainty.

# ACAT 3A.48 — Read-Only Runtime Evidence Federation

## Intent

Federate point-in-time operational evidence across GitHub, Cloudflare and Supabase without turning an observation channel into an execution channel. This stage is an offline normalizer and contract: provider reads remain in the authorized control plane; repository code never receives credentials and never calls provider APIs.

## Architecture

`PROVIDER READ (authorized connector) → MINIMIZE → NORMALIZE → VALIDATE → DIGEST → REVIEW`

- GitHub: repository, pull request and workflow-run metadata.
- Cloudflare: Pages project/deployment metadata and Worker configuration evidence.
- Supabase: project health, migration ledger, Edge Function metadata and advisor findings.
- Future satellites (Exa, TinyFish, PostHog, Vercel, n8n, Apps Script, Telegram, Admitad, Rewardful) are capability candidates until a real authorized connector observation is available. Tool surface availability is not proof of project linkage.

## Evidence semantics

- `observed`: an allowlisted, sanitized provider fact was supplied and passed validation.
- `unavailable`: a provider/resource was not observed; this is not a clean bill of health.
- `error`: observation failed or was malformed.
- No result is promoted to `connected`, `tested`, `synchronized` or `production_approved` by this normalizer.
- SHA-256 is an integrity fingerprint, not provider authentication or a digital signature.
- Evidence is point-in-time and expires; consumers must reject stale or future-dated records.

## Trust and data boundaries

- Never include access tokens, API keys, cookies, Authorization headers, secrets, private keys, raw request/response bodies, customer PII or full log lines.
- Prefer identifiers, statuses, timestamps, counts, hashes and bounded enums.
- Provider authentication and authorization are handled outside this repository by approved connectors.
- Read-only observations must not mutate provider state.
- The assistant control plane, project runtime plane and governance plane remain separate.
- Cross-provider disagreement is represented as `unknown`/review-required, not auto-repaired.

## Adaptive collaboration model

Each satellite contributes a bounded capability:
- GitHub: source lineage, PR state and CI evidence.
- Cloudflare: deployment/runtime configuration and delivery evidence.
- Supabase: data plane health, schema/migration and function metadata.
- Exa: external research and source discovery (not a trusted runtime authority).
- TinyFish: explicitly authorized browser workflows (human approval for consequential actions).
- PostHog: product telemetry and behavioral aggregates (privacy-minimized).
- Vercel: build/deployment evidence where actually linked.
- n8n / Apps Script: orchestration candidates with scoped triggers and idempotency.
- Telegram: notification and human-approval surface, never an authorization substitute.
- Admitad / Rewardful: monetization event evidence only after webhook/auth contracts are verified.

## Q-Branch / “quantum replication”

Parallel candidates are isolated branches with identical fixtures, schemas and deterministic tests. Candidate branches do not inherit credentials, production authority or customer data. Promotion requires lineage review, independent tests, evidence freshness, explicit human approval and a verified rollback path. No automatic merge, rebase, deploy or self-modification is performed.

## Acceptance criteria

1. Strict schema and provider/resource allowlists.
2. Recursive secret/PII key exclusion.
3. Stable canonical digest for identical sanitized evidence.
4. Reject duplicate provider-resource-request tuples and invalid timestamps.
5. Missing/expired evidence remains unavailable/unknown.
6. CI validates schema and runs offline tests.
7. No provider network calls, credentials, writes, persistence, scheduler or production mutations in this stage.

## Current known gates

- CRM multi-tenant production remains NO-GO until ownership design and negative RLS tests are complete.
- Migration source recovery remains unresolved; do not synthesize missing migration SQL from names.
- Affiliate click/postback ingress requires contract reconciliation and security review.
- Supabase warnings and Edge Function `verify_jwt=false` configurations require explicit review; this stage does not change them.
- Cloudflare Worker query-string redaction requires a separate approved change.
- Pages Preview evidence is not Worker deployment evidence, and neither is production approval.

## Operational loop

`OBSERVE → MINIMIZE → NORMALIZE → VALIDATE → COMPARE → REVIEW → APPROVE → RELEASE`

**Evolution is a verified result, not a claim. Connect capabilities, not credentials. Replicate verified behavior, never production authority.**

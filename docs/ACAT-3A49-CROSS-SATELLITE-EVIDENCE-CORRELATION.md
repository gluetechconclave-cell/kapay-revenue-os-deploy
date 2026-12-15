# ACAT 3A.49 — Cross-Satellite Evidence Correlation

## Purpose

Build a deterministic, evidence-bound view across provider satellites. 3A.48 normalizes point-in-time observations; 3A.49 correlates those observations without inventing relationships, silently resolving conflicts or granting execution authority.

## Data flow

`AUTHORIZED READ → 3A.48 NORMALIZE → VERIFY DIGEST/FRESHNESS → BUILD NODES → MATCH EXPLICIT REFERENCES → DETECT CONFLICTS → REVIEW`

## Correlation rules

- A node represents one provider/resource observation.
- An edge is created only when two observations share an explicit allowlisted identifier in their facts (for example a Git commit SHA or Cloudflare deployment ID). Similar names, timestamps or inferred relationships do not create edges.
- Conflicting values for the same semantic key are reported as conflicts; no winner is selected.
- Missing, stale, expired, unavailable or incomplete evidence produces `unknown`, not `healthy`.
- The report is deterministic for the same normalized input set.
- Evidence digests are recomputed and checked before correlation. This is integrity validation only; it does not authenticate the provider or the collector.

## Satellite collaboration map

| Satellite | Evidence domain | Correlation purpose |
|---|---|---|
| GitHub | repository / PR / workflow run | source and CI lineage |
| Cloudflare | Pages project / deployment / Worker | deployed artifact lineage |
| Supabase | project / migration ledger / Edge Functions / advisor findings | data-plane state and schema lineage |
| Exa | research source | external knowledge provenance; not runtime authority |
| TinyFish | authorized browser run | workflow observation; consequential actions remain approval-gated |
| PostHog | privacy-minimized aggregate telemetry | operational/product signals |
| Vercel | deployment/build | alternate runtime lineage when linked |
| n8n / Apps Script | orchestration execution | trigger and task provenance |
| Telegram | notification/approval receipt | human decision evidence, never an authorization substitute |
| Admitad / Rewardful | conversion/postback | monetization event provenance after contract verification |

Only GitHub, Cloudflare and Supabase have an implemented evidence allowlist in this stage. Other satellites remain documented capability candidates until observed through authorized integrations.

## Status model

- `correlated`: explicit identifiers link observations.
- `conflict`: same semantic fact has incompatible values.
- `unknown`: insufficient, unavailable or stale evidence.
- `isolated`: valid observation with no explicit cross-provider link.

No status implies `connected`, `tested`, `synchronized` or `production_approved`.

## Governance

- No provider API calls, credentials, writes, persistence, queue, scheduler, auto-repair, merge or deployment.
- No raw payloads, secrets, credentials or customer PII.
- Q-Branch candidates are isolated, use identical fixtures, and cannot inherit production authority.
- Any proposed remediation is a human-review item with impact, evidence, rollback and cost assessment.
- Free-tier-first: no paid service or action is proposed as an implicit dependency.

## Acceptance

1. Validate every 3A.48 evidence envelope and recompute its digest.
2. Reject duplicate evidence identities, stale/future observations and unknown providers/resources.
3. Create links only from explicit allowlisted identifiers.
4. Report semantic conflicts without auto-resolution.
5. Deterministic ordering and report digest.
6. Offline synthetic tests and dedicated CI.
7. No runtime/provider side effects.

**Evolution is evidence-backed coordination, not autonomous authority.**

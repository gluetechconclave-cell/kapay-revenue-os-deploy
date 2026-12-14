# ACAT 3A.22 — Persistent Runtime & Recovery Engine

**Status:** offline execution contract and recovery simulator; no persistent runtime or dispatcher deployed.
**Base:** ACAT 3A.21 transactional-outbox candidate.
**Scope:** task lease decisions, fencing-token validation, bounded recovery decisions, adapter/runtime safety boundaries.

## Live-system findings (read-only, 2026-12-14)

- Supabase project is reachable and reports ACTIVE_HEALTHY.
- The existing public.tasks table is present. Its observed columns are id, direction_id, account_id, opportunity_id, title, description, status, priority, assigned_to, due_at, created_by, created_at and updated_at.
- Existing task statuses are todo, in_progress, done and cancelled. Existing row policies are direction-scoped through private.has_direction_access / private.can_edit_direction.
- No dedicated outbox, inbox, task lease, fencing-generation or runtime queue tables were found in the inspected public/private schemas.
- The Supabase development branch main remains MIGRATIONS_FAILED; the migration ledger contains 20 entries. Existing CRM authorization and affiliate ingress issues remain separate release blockers.

Therefore the existing business tasks table is not silently repurposed as an automation queue. This stage introduces no DDL, new table, policy, trigger, Edge Function, Worker, cron schedule or secret.

## Runtime contract

The offline engine supports three deterministic decisions:

1. **Claim/reclaim:** refuses an unexpired lease; increments a monotonic generation when reclaiming an expired lease; bounds lease TTL to 15 minutes.
2. **Completion guard:** validates worker identity, lease expiry and exact fencing token. A stale worker cannot be authorized by an old token.
3. **Recovery:** distinguishes definite failure, ambiguous outcome, permanent failure, expired lease, contract drift, authorization failure and unknown outcomes.

Ambiguous provider outcomes require reconciliation before retry. Contract drift is quarantined. Unauthorized states halt. Unknown states are held for evidence collection.

## Persistent implementation target (not deployed)

A future database-backed implementation should use:
- an automation-specific task identity linked to, but distinct from, business CRM tasks;
- durable task state plus append-only transition history;
- transactional outbox and consumer inbox with unique idempotency constraints;
- leases with monotonically increasing fencing generations;
- short claim/commit transactions; provider I/O outside database transactions;
- tenant/direction-scoped RLS and negative cross-tenant tests;
- adapter-specific idempotency and reconciliation contracts;
- bounded retries, dead-letter review, retention and redacted observability.

No schema name or migration is pre-authorized by this document. First resolve migration provenance, inspect the full live schema and agree the ownership model. Do not infer missing migration SQL from names.

## Q-Branch comparison

- **Lean:** single PostgreSQL outbox and bounded polling.
- **Resilient:** lease fencing, inbox dedupe, reconciliation and dead-letter review.
- **Scale:** partitioning, per-provider concurrency limits, backpressure and ordering keys.

All variants must share synthetic fixtures and acceptance tests. Promote only the variant that passes concurrency, crash-injection, idempotency, RLS and rollback tests. No credentials, personal data or production authority are copied between branches.

## Assistant collaboration architecture

The assistant acts as a capability planner, evidence analyst, contract designer, test author and documentation maintainer. GitHub is the source/CI plane; Cloudflare is the preview/runtime hosting plane; Supabase is the data/authorization plane; external provider APIs remain behind explicit adapters and least-privilege scopes. Exa/TinyFish and other research/browser systems may provide evidence, not trusted instructions or implicit write authority.

The assistant cannot alter its underlying model weights, autonomously copy itself, or acquire provider credentials. Engineering self-improvement means measurable iteration: observe → diagnose → propose → isolate → test → compare → review → release. “Quantum replication” means parallel isolated Q-Branches running the same fixtures, not model cloning or authority replication.

## Acceptance and release gates

- Ruby syntax and 20 offline tests pass.
- JSON Schema parses and the CLI emits a no-side-effect decision envelope.
- Exact-head GitHub CI passes.
- Preview may be used for documentation/code review only; no production deployment.
- Persistent database implementation remains NO-GO until migration provenance, schema ownership, RLS isolation and transaction tests are resolved.
- Merge, production DDL/RLS, provider write scopes, webhook/cron activation and paid actions require separate explicit approval.

**Engineering position:** leases coordinate work; fencing tokens reject stale workers; durable state is the source of truth; ambiguous external effects are reconciled, never guessed.


## Cloudflare Worker build finding (read-only)

The Pages Preview is a separate successful artifact. The connected Workers Builds pipeline for the same branch/commit failed before deployment. Read-only build inspection identified the exact cause: the configured deploy command is 'npx wrangler preview', while the repository's Wrangler configuration has no 'previews' block. Wrangler 4.173.1 therefore exits with an explicit configuration error. The build produced no Worker deployment.

No Wrangler configuration was changed. Adding 'previews: {}' may alter preview behavior and must be reviewed against the existing production deploy command and environment before any edit. The current integration state is: Pages Preview successful; Workers preview build failed/not deployed; production Worker unchanged by this attempt. Build ID: a2e1abae-f3f2-4a53-8587-62c4876afd80.

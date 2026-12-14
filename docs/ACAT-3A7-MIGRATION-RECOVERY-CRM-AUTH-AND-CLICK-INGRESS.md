# ACAT 3A.7 — Migration Recovery, CRM Authorization & Click-Ingress Reconciliation

**Date:** 2026-12-14  
**Project:** ACAT / KAPAY Revenue OS  
**Execution mode:** read-only production audit; documentation-only changes on the existing ACAT docs branch. No schema, data, Auth, function, Worker, route, secret or webhook changes.

## 1. Executive result

3A.7 strengthens three critical boundaries: database migration provenance, tenant/direction authorization for CRM PII, and compatibility between proposed click-ingress and the live affiliate tracking endpoint. Production remains untouched; unsafe activation paths are explicitly blocked.

## 2. Migration Recovery Engine

A fresh Supabase migration-ledger read returned **20 applied migration records**. The eight source gaps previously identified in 3A.5 remain unresolved in the inspected canonical `main` tree and PR #21 stack tree. Targeted GitHub code search for `initial_revenue_os_core` returned zero indexed results, but GitHub marked the search incomplete; this is not proof that no historical blob, patch, artifact or backup exists.

Known unresolved source versions:
- `20261206063838` — `initial_revenue_os_core`
- `20261206063848` — `grant_private_policy_function_usage`
- `20261206063906` — `tighten_function_access_and_indexes`
- `20261206063918` — `remove_duplicate_contacts_index`
- `20261206134645` — `create_affiliate_revenue_engine`
- `20261206135321` — `add_affiliate_advertisers_tracking_payouts`
- `20261206152526` — `affiliate_application_profiles_per_entity`
- `20261206160503` — `affiliate_foreign_key_indexes`

No SQL was fabricated from names, no historical ledger entries were edited, no migrations were applied, and no development branch was reset/rebased.

Recovery protocol: search all accessible refs, PR patches, commit trees and blobs; recover original bytes with commit/path/blob provenance; compare checksums against authorized artifacts/backups; inspect live catalog effects without reading business data; classify exact/equivalent/source-missing/unresolved. If unrecoverable, plan a separately versioned forward-only reconciliation after review. Never backfill guessed historical SQL or mark a migration applied to hide drift.

## 3. CRM authorization — production compatibility blocker

Read-only live schema metadata confirms:
- `public.accounts` has no `workspace_id` or `direction_id` column.
- `public.contacts` has no `workspace_id` or `direction_id` column.
- `contacts.account_id` links contacts to accounts, but does not establish direction ownership.
- Other CRM objects carry direction references, but inspected foreign keys do not establish a consistent same-direction parent authorization model.

Existing PR #21 review evidence identifies a mismatch: the additive CRM draft adds workspace ownership but not direction ownership, while the related RLS draft references `direction_id`; synthetic fixtures therefore do not prove compatibility with the live baseline. Historical review evidence also identifies broad direct API/SQL access to legacy free-text account/contact notes and absence of dedicated protected notes relations. UI containment is not database authorization.

**Decision: NO-GO for applying the CRM RLS draft as written and NO-GO for multi-user CRM production.**

Before implementation, decide whether account/contact records are workspace-shared, direction-scoped or support multiple direction memberships; define trusted ownership/membership relations; enforce workspace role AND direction capability where applicable; separate sensitive notes into protected relations; and test owner, creator, assigned specialist, direction member/editor, workspace admin, cross-direction, unauthenticated and anonymous-auth cases. Test direct Data API/SQL access, not only UI behavior. No DDL/RLS/data/backfill was applied.

## 4. PR #13 click-ingress — contract mismatch

Current PR metadata:
- PR #13 remains open, Draft, unmerged and `mergeable=false`.
- Base branch: `feature/tenant-data-mapping`, not `main`.
- Head branch: `feature/affiliate-click-ingestion-v2`.

The PR's isolated tests cover proposed Worker behavior, but do not prove production compatibility:
- proposed ingress sends `GET ?tid=` and private `x-kapay-ingress-token`;
- live `affiliate-click` v1 uses a different tracking-ID contract and does not validate that ingress token;
- live `affiliate_clicks` does not contain the draft's `tracking_link_id` field;
- SQL draft/schema prerequisites are not a live schema migration;
- PR base ancestry and shared files must be reconciled before integration.

The PR describes useful controls (disabled-by-default flag, HTTPS-only redirect, rate-limit bindings, privacy minimization, fail-closed behavior), but they do not resolve the contract mismatch.

**Decision: NO-GO for merge-to-production, Worker deployment, route activation or public traffic.**

Required sequence: compare PR base/head ancestry; define one canonical click event schema from live catalog and approved forward migration; test ingress-token authentication, replay, rate limits, redirects and failures in isolated preview; verify privacy-safe logging/retention; then request explicit approval for staged deployment.

## 5. Supabase Auth advisory

Current warning-level security scan reports **Leaked Password Protection Disabled**. The setting was not changed. Review current Auth behavior, user impact and recovery/sign-in communications before enabling it.

## 6. Satellite connectivity matrix

| Satellite / capability | Evidence in this checkpoint | State |
|---|---|---|
| GitHub source, PRs, CI | repository metadata, commits and workflow runs inspected | connected to assistant tooling; runtime app integration not implied |
| Cloudflare Pages | exact Preview deployments succeeded for recent commits | preview verified; production unchanged |
| Cloudflare Worker ingress | PR #13 source and tests inspected; no activation | candidate code only |
| Supabase DB/Auth | live migration ledger and schema metadata inspected | live system; provenance and authorization gaps remain |
| Supabase Edge Functions | affiliate-click/postback inventory previously confirmed | active functions; contracts require hardening |
| Admitad API | PR #20 source/tests; scheduler deployment not proven | code present, live connection unverified |
| Telegram / n8n / Apps Script | no runtime evidence in this checkpoint | candidate integrations only |
| Exa / TinyFish / AI provider tools | assistant-side capabilities available | not project-runtime integrations |

Assistant Control Plane, Project Runtime Plane and Governance Plane remain separate. A connector credential or tool available in the assistant session is never implicitly exported to KAPAY runtime.

## 7. Evolution and collaboration doctrine

The assistant's role is a bounded orchestration and reasoning interface: discover provider capabilities, compare options, draft adapters/contracts, test compatibility, summarize evidence and recommend safe next actions. This is not a claim of independent desires, consciousness, model self-modification or autonomous replication.

Operational self-improvement is measured by task correctness, schema compatibility, least privilege, resilience, latency, observability, cost, portability and reversibility. Q-Branch experimentation means isolated alternatives; replication means reusing reviewed contracts, tests, code and runbooks. Secrets, personal data and production authority are never copied.

No silent paid fallback. No duplicate infrastructure. No production changes without explicit approval.

## 8. Next gates for 3A.8

1. Recover exact original SQL blobs/artifacts for the eight missing migrations.
2. Build CRM ownership decision record and RLS test matrix against actual live schema.
3. Reconcile PR #13 base/head and canonical click contract; preserve disabled state.
4. Verify live Edge Function source and logging behavior with redacted, read-only inspection.
5. Inspect actual Cloudflare Worker inventory and bindings for satellite mapping; distinguish deployed resources from source directories.
6. Update ACAT registry only after each capability's evidence state changes.

**Axiom:** Evolution is a verified result, not a declaration.  
**Axiom:** Connect capabilities, not credentials.  
**Axiom:** Never infer authorization from convenient data relationships.

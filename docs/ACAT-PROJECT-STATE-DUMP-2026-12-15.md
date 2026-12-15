# ACAT Project State Dump — 2026-12-15

**Snapshot branch:** `backup/acat-project-state-2026-12-15`  
**Snapshot parent:** `944e44b1fd836fee7c80c8c3285d4da88bd0ab31` (`feature/acat-3a66-cross-system-runtime-coordination`)  
**Repository:** [gluetechconclave-cell/kapay-revenue-os-deploy](https://github.com/gluetechconclave-cell/kapay-revenue-os-deploy)  
**Observed:** 2026-12-15 16:24 UTC+8  
**Classification:** configuration/lineage evidence; no secrets or business-row payloads.

## 1. What this dump is

This is a versioned, read-only state inventory created before the next 3A stage. It records repository lineage, CI evidence, Cloudflare Pages/Workers configuration, Supabase project identities/schema inventory/security findings, and credential visibility boundaries.

It is **not** a restorable full backup of the databases or provider accounts. No production rows, Auth users, secret values, private keys, API tokens, or binary artifacts were exported. The full structured evidence is in [`docs/evidence/ACAT-PROJECT-STATE-DUMP-2026-12-15.json`](./evidence/ACAT-PROJECT-STATE-DUMP-2026-12-15.json).

## 2. GitHub source and candidate lineage

- Canonical source repository: `gluetechconclave-cell/kapay-revenue-os-deploy`.
- Default branch: `main`, observed HEAD `adcea1cd596c150acf5866bf9f977177dda98b6b`.
- Snapshot base: 3A.66 candidate `944e44b1fd836fee7c80c8c3285d4da88bd0ab31`.
- Observed repository inventory: 118 branches and 108 open pull requests (API pagination at snapshot time).
- PR #114 (3A.66) is Draft/open, unmerged, mergeable; based on PR #113.
- PR #113 (3A.65 Federated Intelligence Observatory) is Draft/open.
- PR #112 (3A.65 Federated Integration Supermesh) is a separate Draft/open candidate based on PR #110. It is not included in the 3A.66 branch and is deliberately recorded as a parallel candidate, not silently merged.
- PRs #108–#111 remain part of the upstream stacked lineage.

## 3. CI and deployment evidence

For exact candidate `944e44b1fd836fee7c80c8c3285d4da88bd0ab31`:
- Cloudflare Pages `kapay-revenue-os` preview succeeded: [preview](https://4872de65.kapay-revenue-os.pages.dev).
- Cloudflare Pages production remains on `main` commit `adcea1cd596c150acf5866bf9f977177dda98b6b`; last observed production deployment succeeded: [deployment](https://ef4e16cf.kapay-revenue-os.pages.dev).
- Cloudflare Workers Builds check failed.
- Supabase Preview was skipped.
- ACAT workflow checks listed for this commit succeeded; this does **not** make the full check set green.

### Worker Build investigation

The exact 3A.66 preview build is `8a671e16-ba0e-4f97-a0fe-269a2900f01c`, for commit `944e44b1fd836fee7c80c8c3285d4da88bd0ab31`, using the branch-specific trigger `feature/acat-3a66-cross-system-runtime-coordination` and deploy command `npx wrangler preview`. Cloudflare's build log identifies the actual failure: Wrangler configuration is missing a `previews` block and explicitly requests `previews: {}`. This is the confirmed cause; the separate main Worker build configuration's `main`-only branch filter is not the cause of this 3A.66 preview failure. No build configuration was changed.

## 4. Cloudflare inventory

### Pages
- `kapay-revenue-os`: root `/`, no build command, output `.`, production enabled, preview inclusion `*`. Broad preview inclusion is a governance risk to review separately.
- `kapay-revenue-os-react-preview`: root `react-app`, build `npm ci && npm run build`, output `dist`, production disabled, preview allowlist limited to three existing branches. 3A.66 was skipped by branch configuration.

### Workers
Observed scripts:
- `acat-github-observer` — tagged read-only observer; logs/traces enabled; query-string redaction enabled; no secret bindings returned.
- `autonomous-crypto-agi-trader` — existing Worker; observability settings were not returned; no secret bindings returned.
- `kapay-revenue-os-deploy` — asset Worker.
- `saas-admin-template` — existing separate Worker with bindings; keep its data plane isolated pending ownership review.

A listed Worker is not proof of a production call path or an approved application integration.

## 5. Supabase inventory

### ACAT: `autonomous-crypto-agi-trader`
- Project ref: `rlyofisciyfxxtgwkctf`; region `ap-northeast-1`; status `ACTIVE_HEALTHY`; PostgreSQL 17.
- Public schema: 11 tables. Private `acat_private` schema: 24 tables.
- Applied migration history: 62 entries.
- Active Edge Functions: 13, including control, event ingest, paper execution, Binance read-only/keygen/live-preflight and research/archivist functions.
- Findings: leaked-password protection disabled; `pg_net` in public schema; 21 RLS-enabled private tables without policies (review intended service-role-only access/grants); 20 unused-index notices (do not remove without workload evidence).
- Public owner-scoped policies also include an email allowlist predicate; validate this identity/ownership design before multi-user expansion.

### KAPAY: `kapay-revenue-os`
- Project ref: `oliyosohbvroweyywzhf`; region `ap-southeast-1`; status `ACTIVE_HEALTHY`; PostgreSQL 17.
- Public schema: 30 tables. Applied migration history: 20 entries.
- Active Edge Functions: `affiliate-click` v1 and `affiliate-postback` v2; both have `verify_jwt=false`.
- Findings: leaked-password protection disabled; multiple permissive SELECT policies on `affiliate_payout_routes`.
- `accounts` and `contacts` have no `workspace_id` or `direction_id` columns in the observed schema. Their SELECT policies allow all authenticated users. This is a tenant-isolation blocker and must be fixed only through a separately reviewed migration and negative RLS tests.

No database row contents, Auth users, Vault values or Edge Function secret values were exported.

## 6. Credential boundary

- GitHub connector access is present, but GitHub Actions secret values are not readable through the inspected connector surface.
- Cloudflare secret-name inspection returned no secrets for `acat-github-observer` and `autonomous-crypto-agi-trader`.
- Supabase Edge Function secret values were not queried or exported.
- Proposed automation secret names are not evidence of token issuance, storage, authorization or connectivity.

## 7. Preservation and recovery limits

The branch preserves a point-in-time source reference and machine-readable infrastructure evidence. It does not replace:
- a Supabase-managed backup/PITR snapshot;
- an export of Cloudflare Pages/Workers code and bindings;
- a GitHub repository archive of all refs and Actions artifacts;
- provider-side secret rotation/recovery procedures.

These operations require separate, provider-specific verification and may have plan/cost implications. No paid backup or new resource was created.

## 8. Change authority during snapshot

No secrets were read or changed; no database rows/schema/RLS/Auth were changed; no Cloudflare Worker/Pages settings were changed; no merge or production deployment occurred. The only intended mutation is this versioned snapshot branch and its Draft PR for review.

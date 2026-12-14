# ACAT 3A.15 — Authorized Evidence Federation

**Date:** 2026-12-14  
**Implementation branch:** \`feature/acat-3a15-authorized-evidence-federation\`  
**Mode:** authorized read-only collection in the assistant/control plane; deterministic offline normalization in the repository.  
**Production mutations:** none.

## Mission

3A.15 connects the evidence lifecycle to real provider observations without moving provider credentials into the project runtime. The assistant's authorized connectors act as read-only collection ports. The repository receives only a minimized, allowlisted evidence envelope.

\`AUTHORIZED READ → MINIMIZE → NORMALIZE → FEDERATE → HASH → REVIEW → RETAIN\`

This separates provider authority from application authority. A connected connector is not automatically a production integration, and an observation is not a health guarantee.

## Collection performed during this stage

### GitHub
- Inspected existing Draft PR #23, its exact head commit and workflow results.
- The PR remains open, draft and unmerged.
- Exact head \`75eca1a3240fed80969d0f4b7b41e917be3d2736\` has successful ACAT registry validation, application JavaScript validation and browser/endpoint smoke checks.
- Evidence source: GitHub repository/PR/Actions read-only connector.

### Cloudflare
- Authenticated read-only profile identity confirmed.
- Read Pages project metadata and deployment history for existing \`kapay-revenue-os\` and \`kapay-revenue-os-react-preview\`.
- Main Pages project points to the existing GitHub source \`gluetechconclave-cell/kapay-revenue-os-deploy\`, production branch \`main\`, production deploys enabled, previews enabled for all branches.
- A recent preview for the 3A.14 branch completed successfully. The latest observed production deployment is older (2026-12-08); a successful preview does not prove the production site has been updated.
- React preview project uses \`react-app\`, \`npm ci && npm run build\`, output \`dist\`; production deployments are disabled. Do not treat its historical production records as an active production pipeline.
- Worker inventory includes \`acat-github-observer\`, \`kapay-revenue-os-deploy\`, \`autonomous-crypto-agi-trader\` and \`saas-admin-template\`. Inventory presence alone does not establish ownership, runtime health or permission to reuse. In particular, do not import resources from \`saas-admin-template\` into KAPAY without an ownership and data-boundary review.

### Supabase
- Existing project \`kapay-revenue-os\` is \`ACTIVE_HEALTHY\`, region \`ap-southeast-1\`, PostgreSQL 17.12.0.002.
- Live migration ledger contains 20 entries; latest version \`20261206171051\`.
- Public schema inventory contains 30 tables; all tables returned by the inventory call report RLS enabled. This is a coarse control, not proof that policies are correctly scoped.
- Active Edge Functions: \`affiliate-click\` v1 and \`affiliate-postback\` v2; both currently report \`verify_jwt=false\`.
- Development branch \`main\` remains \`MIGRATIONS_FAILED\`; its preview project reports \`ACTIVE_HEALTHY\`.
- CRM accounts/contacts ownership and SELECT-policy mismatch remains a release blocker. RLS enabled does not mean tenant-safe.
- No SQL, migrations, Edge Function code, auth settings, secrets or production data were changed.

## Implementation in this PR

- Extended the existing capability adapter allowlist for GitHub PR metadata, Cloudflare Pages project/deployment and Worker inventory metadata.
- Added \`scripts/acat-evidence-federation.rb\`: offline deterministic federation of provider observations.
- Added \`tests/acat-evidence-federation-test.rb\`: 8 tests for cross-provider aggregation, field minimization, duplicate source rejection, stale/future timestamps, unsupported sources, stable digest and empty coverage.
- Added \`docs/schemas/acat-evidence-federation-snapshot.schema.json\`.
- Added a sanitized, point-in-time read-only snapshot at \`docs/evidence/ACAT-READONLY-FEDERATION-SNAPSHOT-2026-12-14.json\`.
- CI validates the new schema and runs the federation tests.

## Evidence contract and minimization

The collector must emit only stable resource metadata and explicitly allowlisted facts. Never persist:
- API tokens, OAuth refresh/access tokens, cookies, passwords, service-role keys or connection strings;
- full environment variables, Worker secrets/bindings values or deployment secret values;
- raw customer, affiliate, financial, contact or personal data;
- unfiltered logs, request bodies, headers or webhook payloads.

Evidence status is always \`observed\`. The snapshot records provider, resource type, timestamp, facts and a SHA-256 digest. Unknown provider/resource combinations are rejected. The current Ruby normalizer does not make network requests and cannot read credentials.

## Scheduling and retention design

Use existing GitHub Actions or an already approved automation runner only after a repository owner confirms schedule, provider scopes and rate limits. Do not create a new Worker, database, bucket, cron trigger or paid service for this feature.

Suggested cadence:
- GitHub PR/workflow metadata: on relevant PR events and daily reconciliation.
- Cloudflare Pages deployments/Worker inventory: daily, plus post-deployment event where already available.
- Supabase project/function/migration/schema metadata: daily and after approved migrations.
- Drift analysis: after every snapshot and before any release gate.

Retention proposal (not activated): keep compact daily snapshots for 30 days and weekly rollups for 90 days, subject to owner approval, storage availability and data-minimization review. Never retain raw provider responses.

## Governance

- Provider credentials stay in their existing connector/account boundary.
- Use read-only scopes; no token minting, scope expansion or OAuth re-consent initiated here.
- Rate-limit and paginate by provider contract; record partial coverage instead of treating missing pages as empty inventory.
- A provider 401/403 means authorization unavailable, not resource absent.
- A timeout means observation unavailable, not provider down.
- Missing evidence means unknown, not healthy.
- Do not infer runtime health from inventory metadata.
- Any write, deploy, merge, RLS change, schema migration, secret update, route activation or paid action requires separate explicit approval.

## Next evolution

3A.16 — Event-triggered Evidence Refresh & Health SLOs: connect already existing GitHub events and Cloudflare deployment events to snapshot refresh; add source freshness objectives, partial-coverage states, backoff and alert routing. Supabase remains read-only until migration and CRM authorization blockers are resolved.


## Verification — 2026-12-14

- GitHub PR #23 is open, Draft and unmerged; its exact head is `75eca1a3240fed80969d0f4b7b41e917be3d2736`.
- PR #24 is open, Draft and unmerged, based on `feature/acat-3a14-evidence-drift-observatory`; its latest fully inspected checkpoint was `0b504ad81ac06e6b6b8fdaf33593340dd72e485e`.
- At that checkpoint, ACAT registry validation passed (9 tests, 23 assertions), application JavaScript validation passed, browser/endpoint smoke tests passed, and Cloudflare Pages Preview succeeded for the branch.
- The separate Cloudflare Workers Build check failed for `kapay-revenue-os-deploy`. This is not the successful Pages Preview pipeline. The previously documented Wrangler configuration/root-path issue remains unresolved; do not change Worker build settings or deploy configuration until the selected config path and production target are confirmed.
- Supabase Preview was skipped because this Git branch is not associated with a Supabase Branch. This is not a production test and does not validate live RLS behavior.
- Current read-only Supabase checks confirm project `ACTIVE_HEALTHY`, PostgreSQL 17.12.0.002, 20 migration ledger entries, and active `affiliate-click` v1 / `affiliate-postback` v2 Edge Functions with `verify_jwt=false`.
- Supabase advisors report leaked-password protection disabled and multiple permissive authenticated SELECT policies on `public.affiliate_payout_routes`. These existing warnings are not repaired by 3A.15.
- Cloudflare Pages project/deployment/Worker metadata is represented in the committed snapshot observed at `2026-12-14T06:27:23Z`; refresh it before any release decision. Snapshot metadata is not proof of runtime health.

**Verified scope:** offline federation normalizer, snapshot contract, schema syntax, contract tests, application validation, browser smoke tests and Pages Preview. **Not verified:** live scheduled collection, event-triggered refresh, provider runtime health, tenant-safe CRM RLS, public affiliate ingress, Worker build/deploy readiness or production readiness.

No production resources, database schema, RLS policies, secrets, OAuth scopes, routes, bindings, schedules, deployments or provider state were changed. PR #24 remains Draft and unmerged.


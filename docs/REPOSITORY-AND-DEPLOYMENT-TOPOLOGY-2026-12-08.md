# Repository and deployment topology — 2026-12-08

**Status:** read-only audit and consolidation decision. No production, Cloudflare, or Supabase settings were changed.

## Executive decision

Use **`gluetechconclave-cell/kapay-revenue-os-deploy` as the canonical application repository** for the current KAPAY Revenue OS. It already contains the deployed legacy application, its Supabase migrations and Edge Functions, a React migration, CRM/sales/operations/monetization modules, workspace-isolation contracts, and the existing Cloudflare Pages integration.

The separate repository `gluetechconclave-cell/kapay-revenue-os` and its PR #2 are a parallel React starter. They should be retained as an audit/technical spike but **not merged or extended with product features** unless a later explicit consolidation decision says otherwise. Do not create another repository, Pages project, Worker, Supabase project, or copy of business data.

## 1. GitHub source-of-truth map

| Repository / branch | Observed role | Decision |
|---|---|---|
| `kapay-revenue-os-deploy:main` | Current production source for the existing static application; PR #7 was merged on 2026-12-07 | Preserve as production baseline |
| `kapay-revenue-os-deploy:migration/react-foundation` (PR #8) | React + TypeScript + Vite migration baseline with CRM, sales, operations, analytics and monetization modules | Keep as the migration foundation; Draft |
| `kapay-revenue-os-deploy:feature/affiliate-workspace-ui-v1` (PR #21) | Latest inspected feature branch in the dependent Draft chain; adds workspace-first affiliate enrollment UI and tracking URL contract | Current feature-review branch; Draft |
| `kapay-revenue-os:feature/react-foundation` (PR #2) | Separate minimal React/Auth starter created in a second repository | Park; do not merge or duplicate modules here |

PRs #8–#21 form a dependent sequence of Draft pull requests. PR #21 is based on PR #20's branch; PR #20 depends on PR #19 and so on. Do not merge a later PR independently of its prerequisites. PR #7 is already merged into `main`; PRs #8–#21 remain unmerged.

## 2. Cloudflare Pages topology — verified read-only

### Existing production Pages project: `kapay-revenue-os`

- Connected repository: `kapay-revenue-os-deploy`.
- Production branch: `main`.
- Root directory: repository root.
- Build command: empty.
- Output directory: `.`.
- Production deployments: enabled.
- Latest observed canonical Production deployment on 2026-12-08 used commit `da179f6d` from `main`.
- This project serves the root static application; its successful preview check on a React branch does **not** mean the React app under `react-app/` is being built by this project.

### Existing isolated React Preview project: `kapay-revenue-os-react-preview`

- Connected repository: `kapay-revenue-os-deploy`.
- Root directory: `react-app`.
- Build command: `npm ci && npm run build`.
- Output directory: `dist`.
- Preview branch allowlist includes:
  - `migration/react-foundation`
  - `feature/affiliate-catalog-ownership-v1`
  - `feature/affiliate-workspace-ui-v1`
- Production deployments are disabled.
- Latest inspected PR #21 check reports a successful React Preview deployment for commit `8d25117`.
- Branch Preview URL: https://feature-affiliate-workspace.kapay-revenue-os-react-preview.pages.dev

The branch allowlist is intentionally narrow. Intermediate branches such as `feature/tenant-data-mapping` are not in the allowlist and their Pages preview attempts are skipped with `branch_config`. The current PR #21 branch is allowlisted and its Preview check succeeded.

### Separate Workers Builds pipeline

The Cloudflare Workers Builds integration for Worker script `kapay-revenue-os-deploy` reports a failed check on the inspected React branches. The retained build logs identify the exact command as `npx wrangler preview` and the error as a missing `previews` block in the Wrangler configuration. This is separate from the Pages Preview build, which succeeded. The repository's scheduler config currently has `workers_dev = false`, a 15-minute cron, and `SYNC_ENABLED = "false"`; do not assume this is the config selected by the Workers Builds project until its configured root/config path is verified. A fix requires confirming the intended Worker/config path, then adding the required Preview configuration and validating a disabled preview. Do not change the Workers Builds trigger, enable the scheduler, or deploy a Worker as part of this documentation-only step.

The account also contains a separate `kapay-revenue-os` Worker that was previously identified as an inactive reuse candidate. No Worker resources, routes, bindings, triggers or secrets were changed in this audit.

#### Workers Builds API verification — 2026-12-08

A read-only Cloudflare API inspection now confirms the exact Worker Build configuration for script `kapay-revenue-os-deploy` (script tag `f60303241c8344b49d6bd04cbe441928`):

- Git source is this canonical GitHub repository; production branch is `main`.
- Production build root is `/`, deploy command is `npx wrangler deploy`, and automatic builds are enabled.
- Worker Previews are enabled. The preview build root is also `/`, with deploy command `npx wrangler preview`.
- The most recent read-only inspected Production build for `main` completed successfully. This does not establish that a PR Preview is healthy.
- The PR #21 Preview build `05a6f4d9-b2dd-450b-9d34-4e1906e8fc75` log confirms Wrangler `4.171.1` exits specifically because the configuration selected by that command has no top-level `previews` block. The older build `25e27e57-4dc8-46cd-93aa-e30cf752bd33` has the same error.
- Read-only GitHub checks found no root-level `wrangler.toml`, `wrangler.json`, or `wrangler.jsonc` on either `main` or the inspected feature branch. The known repository config is nested at `cloudflare/admitad-sync-scheduler/wrangler.toml`; it currently has no `previews` block, has `workers_dev = false`, and keeps `SYNC_ENABLED = "false"`.
- Cloudflare's Build API reports root `/` and does not expose a separate config-file path in the returned build settings. Therefore, although the failure is now verified end-to-end, the relationship between the root build command and the nested scheduler config is not yet proven. Do not add a new root Wrangler config or change the Cloudflare Build settings until the intended Worker entrypoint/config is reconciled with the deployed script. Such a change could alter what the Production `wrangler deploy` command deploys.

No Cloudflare Build settings, Worker versions, Preview resources, deployments, routes, triggers, secrets, or environment variables were changed during this verification.

## 3. Supabase and preview safety boundary

- The React branch's `react-app/.env.production` references the existing Supabase project `oliyosohbvroweyywzhf` through `VITE_SUPABASE_URL` and a publishable key. No service-role key is present in that file.
- `VITE_ENABLE_WORKSPACES` and `VITE_ENABLE_TENANT_DATA` are not set in that file; the React workspace provider enables these features only when the respective value is exactly `true`. The workspace/business-data gates therefore remain off by default.
- The Cloudflare Preview is not backed by a Supabase Preview Branch. GitHub's Supabase Preview check is explicitly skipped because this Git branch is not associated with a Supabase Branch.
- The React Preview therefore must not be treated as an isolated end-to-end database environment. Avoid testing business writes, applying migrations, or enabling workspace/tenant flags against the existing Production Supabase project.
- The preview Auth client also points at the Production Supabase Auth service. Self-service signup is hidden unless `VITE_ENABLE_SIGNUP=true`, but any sign-in/session operation uses the live Auth project. Do not run signup, password-reset, account mutation, or business-write experiments from this preview; use a separately approved test environment first.
- Workspace identity, tenant data mapping, affiliate catalog ownership, enrollment, tracking and postback SQL in the dependent branch chain remain draft/preflight artifacts unless independently verified as applied. The inspected PR #21 explicitly states no Production migrations or live writes.

## 4. PR #21 validation snapshot

For head `8d251178b506daadd815674455ea5b16e1d17aad`:

| Check | Result |
|---|---|
| React Preview Pages deployment | Success |
| Legacy Pages branch preview | Success (root static app, not React build) |
| React quality / lint / unit test / build checks | Success |
| PostgreSQL tenant RLS contract tests | Success |
| PostgreSQL affiliate contract tests | Success |
| Deno / function validation | Success |
| Browser and endpoint smoke tests | Success |
| Cloudflare Workers Builds check | Failure |
| Supabase Preview Branch check | Skipped — no linked Supabase branch |

The PostgreSQL contract checks run against disposable PostgreSQL in CI. They are useful validation, but they do not prove that the live Supabase Production project has the draft schema or that its deployed RLS policies match the branch.

## 5. Affiliate click-ingress release blocker

The existing branch documentation `docs/CLOUDFLARE-AFFILIATE-CLICK-INGRESS.md` records a live-function/schema discrepancy:

- The deployed `affiliate-click` Edge Function was observed to use a path-based tracking ID and not require the new private ingress token.
- The branch's proposed Worker sends `/r?tid=...` and an application-level ingress token.
- The draft event schema adds `tracking_link_id`, which was absent from the live table in the prior read-only audit.

These are incompatible contracts. The public click-ingress Worker must remain disabled until the live function, table schema, secrets, and staging tests are reconciled. Do not expose or route public traffic to a partially migrated handler.

## 6. Consolidation plan

1. Keep `kapay-revenue-os-deploy:main` and the existing production Pages project unchanged.
2. Continue feature development only in the canonical repository's existing dependent PR chain; keep PRs Draft until prerequisites and tests are reviewed.
3. Use `kapay-revenue-os-react-preview` for the React branch Preview only. Keep its Production deployment setting disabled.
4. Resolve the missing Supabase staging environment before enabling tenant/workspace data or performing live create/edit tests. Do not substitute disposable PostgreSQL CI tests for a real Supabase RLS test.
5. Review the Workers Builds failure separately from Pages; do not deploy ingress until the Supabase function/schema contract and secrets are ready.
6. Reconcile the minimal parallel starter repository `kapay-revenue-os` as documentation-only/parked. Preserve it for traceability; do not merge PR #2 or copy more features into it.
7. Only after the React migration passes authenticated Preview tests and the owner approves a cutover, prepare a separate Production release plan with rollback steps.

## 7. Explicit non-actions

No PR was merged or closed. No GitHub branch was deleted or retargeted. No Cloudflare Pages/Workers project, build trigger, deployment, route, binding, DNS record or secret was changed. No Supabase schema, data, Auth, RLS, Edge Function, secret or configuration was changed. No external partner application, campaign, payment, payout or public tracking route was activated.

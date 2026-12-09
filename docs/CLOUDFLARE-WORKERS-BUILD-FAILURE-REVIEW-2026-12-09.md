# CI and Cloudflare preview status — 2026-12-09

## Commit checked
`f3eb26de00c8055d20c83728c5f2eec9fcb852e3` on `feature/affiliate-workspace-ui-v1`, PR #21 (Draft).

## GitHub Actions
All 10 workflow runs associated with this commit completed successfully:
- Tenant RLS contract tests
- Affiliate postback atomic contract
- Affiliate enrollment postback contract
- Affiliate catalogue ownership contract
- React quality gates / React app quality gate
- Release browser and endpoint smoke tests
- Validate application JavaScript
- Affiliate click function checks (both workflows)

The Tenant RLS job's isolated PostgreSQL step completed successfully, including the updated workspace × direction intersection test.

## Cloudflare Pages
Both Pages checks completed successfully:
- `kapay-revenue-os`
- `kapay-revenue-os-react-preview`

The React Preview Pages deployment is the relevant isolated preview for the application. Production deployments remain disabled per the existing project safety configuration.

## Cloudflare Workers Builds — failed, exact cause identified
The separate Workers Builds check for `kapay-revenue-os-deploy` failed at commit `f3eb26de...`.

Read-only build detail and logs show:
- Trigger branch: `feature/affiliate-workspace-ui-v1`
- Root directory: `/`
- Build command: empty
- Deploy command: `npx wrangler preview`
- Result: Wrangler 4.172.1 exits because the Worker Wrangler configuration has no `previews` block.

The repository has no root `wrangler.toml`; the only inspected Wrangler config is `cloudflare/admitad-sync-scheduler/wrangler.toml`. That nested file configures a separate scheduled Worker, not the root Workers Builds service. The root service trigger therefore appears misaligned with the repository layout and its current Worker configuration.

## Recommended resolution — not applied
Do not add an arbitrary root Wrangler config or point the build at the nested scheduler: either could create an unintended Worker deployment. The safe choices are:
1. If this Workers Builds service is not an intended product runtime, disable or detach its build trigger only after explicit owner approval.
2. If it is intended, first define the exact Worker entrypoint and its bindings/environment contract, then add a dedicated reviewed configuration and preview-only command. Do not publish/deploy Production from this remediation.

No Cloudflare settings, triggers, secrets, routes, DNS, Worker deployments, or Production assets were changed during this investigation.

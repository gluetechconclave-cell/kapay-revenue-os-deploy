# React Data Access Standardization — G64

Date: 2026-12-08
Branch: `feature/tenant-data-mapping`

## Delivered

1. Fixed an authentication bootstrap race in `react-app/src/features/auth/AuthProvider.tsx`. An auth event (for example, SIGNED_IN) can arrive before the initial getSession() promise resolves. The provider now records whether an auth event was received and does not allow the older initial snapshot to overwrite the newer event.
2. Added `tests/validate-react-query-scope-g64.mjs`, a static architecture guard for seven workspace-aware data hooks, the directions catalog, and affiliate workspace access contract.
3. Exposed the guard as `npm run architecture:check` in `react-app/package.json` and added it to `.github/workflows/react-quality.yml`.
4. The guard verifies explicit projections (no wildcard select), user-aware query context, workspace scope helpers and workspace predicates, direction catalog projection, affiliate finance query context, and the fail-closed affiliate event/write allowlist.

## Audit findings

- Seven workspace-aware hooks were reviewed: accounts, contacts, activities, leads, opportunities, tasks, and delivery projects. Each uses an explicit projection, user-aware query key/context, workspace scope helpers, and a workspace predicate.
- Directions is a separate authenticated catalog query with an explicit `id,code,name` projection and user-scoped query key.
- Affiliate commission/payout queries use a key containing user, direction and workspace and retain the workspace fail-closed guard. Affiliate clicks/conversions remain server-ingested; browser writes remain limited by the allowlist to campaigns, content and tracking links.
- These client checks are defense-in-depth only. They do not establish live tenant isolation or replace database RLS.

## CI evidence

- On commit `ec3ed2084bd7df976af7da8b05680042ac696ff9`, TypeScript and ESLint passed, but unit tests exposed three failures in AuthProvider tests. The cause was the stale initial getSession snapshot overwriting the SIGNED_IN event.
- The race fix was committed as `36cbcf9036c59cb3a06880f4553f45d869703438`.
- The first architecture-guard run exposed an overly strict source-text matcher (false negative for equivalent compact formatting). The matcher was corrected to accept whitespace variation.
- On the latest observed run for commit `0a130d7b2432447b0167625b29a226b37d29c013`, TypeScript, ESLint, the new architecture guard, unit tests, and production build were all reported successful. Chromium installation/browser tests were still in progress at the last check; no overall workflow success is claimed here.

## Release and safety status

- PR #11 remains open and Draft; no merge was performed.
- No live Supabase DDL/DML, RLS, Auth settings, secrets, Cloudflare production settings, deployment, paid services, payment execution or external communication was changed.
- Tenant activation remains blocked until the live schema and two-user RLS/API acceptance tests are verified.

## Next

1. Confirm the complete React quality workflow, including Chromium/browser tests.
2. Review cancellation and stale-response behavior during workspace changes.
3. Extend data-access contract coverage to remaining monetization and private-finance surfaces without broadening their access allowlists.
4. Keep all live tenant schema and RLS changes behind explicit approval and verified rollback plans.

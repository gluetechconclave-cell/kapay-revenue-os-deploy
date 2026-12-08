# React App Standardization — G63

Date: 2026-12-08
Branch: `feature/tenant-data-mapping`

## Scope

G63 standardizes user-facing error handling in the React CRM and activity forms and records a focused query/data-access review. No production deployment, live database mutation, Auth configuration change, secret change, or paid resource was used.

## Changes

- Added `react-app/src/shared/safeErrorMessage.ts` as a shared allowlisted error-to-message mapper.
- Added `react-app/src/shared/safeErrorMessage.test.ts` with coverage for permission failures, duplicate records, invalid data, network failures, cancellation, and unknown errors.
- Updated Accounts, Contacts, and Activities forms to pass caught errors through the shared mapper. Raw provider messages are not rendered; unknown failures use each form's existing generic fallback.

## Data-access review

Reviewed the React hooks for Accounts, Contacts, Activities, Leads, and Directions.

- All five reviewed read hooks use explicit column projections rather than `select('*')`.
- User-scoped query keys are present in the reviewed hooks.
- Workspace-enabled CRM/Activities/Leads queries include user and workspace in their query keys and add a workspace filter to the request. The workspace filter is client-side defense-in-depth; RLS remains authoritative.
- Accounts/Contacts mutations invalidate the resource prefix with the user ID, which also matches the longer workspace-scoped keys.
- Directions remains a readable active catalog and selects only `id,code,name`.
- This is a focused review of the listed hooks, not a certification of every feature module or live authorization behavior.

## CI status and limitations

The repository contains `.github/workflows/react-quality.yml`, which runs typecheck, lint, unit tests, build, and browser tests on qualifying pull-request changes. Its push trigger is limited to `migration/react-foundation`. The latest G63 commit was queried for a push-triggered workflow run and none was returned. Therefore G63 tests have been added but are **not reported as executed or passing**.

The current PR #11 remains open and Draft. No merge or deployment was performed. Tenant data remains gated until schema migration and two-user RLS/API acceptance tests are completed.

## Next steps

1. Expand the query-key and explicit-projection audit to all feature hooks, especially monetization and finance.
2. Add tests for workspace-switch cache isolation and request cancellation.
3. Resolve why the React quality workflow is not producing runs for the current PR path/base combination before relying on CI as a release gate.
4. Keep live CRM ownership semantics and RLS policy changes blocked until the sharing model is explicitly approved.

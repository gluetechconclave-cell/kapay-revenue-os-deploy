# G58 — Frontend data minimization and safe error handling

**Status:** source patch and regression-test file committed to the existing feature branch; automated execution is not yet verified.
**Branch:** `feature/tenant-data-mapping`
**Scope:** existing static Cloudflare Pages frontend only. No Production deployment, database mutation, auth/Cloudflare setting, secret, or paid service was changed.

## Changes made

1. Replaced broad `select('*')` reads for `user_financial_profiles`, `user_financial_instruments`, and `user_tax_scenarios` with explicit column lists.
2. Replaced the profile upsert's broad returned row with an explicit column list based on the currently observed schema.
3. Kept only fields required by the current UI for instrument and tax-scenario list rendering; the profile retains the currently defined fields needed to populate its edit form.
4. Changed unknown backend errors to a stable generic user-facing message. Known authentication, authorization, duplicate-key, foreign-key and invalid-format cases retain safe localized explanations.
5. Routed CRM load failures and signup errors through the same safe formatter instead of displaying raw backend messages.
6. Added `tests/security-helpers.test.mjs` with four Node built-in test cases covering HTML escaping, nullish values, known safe errors and non-disclosure of unknown backend details.

## Schema basis

A read-only query to `information_schema.columns` inspected the three finance tables' column names and order. No business rows or sensitive values were queried. The explicit profile projection matches the observed profile schema; the instrument and tax projections are limited to fields used by current list rendering and sorting.

## Verification

- Static source assertions after commit: no remaining `select('*')` on the three named finance tables; profile upsert no longer returns `*`; raw CRM/signup error display patterns are absent.
- Test file contains four regression tests. **The Node test runner has not been executed in this environment**, so these are added tests, not passing test results.
- GitHub Actions returned zero workflow runs for the test-file commit; no CI execution is claimed.
- No live API, two-user RLS, XSS browser, or end-to-end tests were run.

## Remaining gates

- Run `node --test tests/security-helpers.test.mjs` in a checkout of this branch.
- Add/execute authenticated owner-vs-non-owner PostgREST tests in a verified disposable staging project.
- Review all write payloads and all dynamic HTML sinks; this patch does not certify the full frontend against XSS.
- Keep `noindex,nofollow`; do not merge, deploy, or change Production without the required owner approval and completed security gates.

## Change log

- Frontend source patch committed on the existing feature branch.
- Added standalone Node regression tests; execution pending.
- Added this stage report.
- No database, Production, Cloudflare configuration, credentials, secrets, external communications or paid resources changed.

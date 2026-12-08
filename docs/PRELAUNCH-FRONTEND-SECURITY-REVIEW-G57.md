# G57 — Pre-launch frontend and sensitive-data exposure review

**Status:** read-only source/schema review completed; no code or database changes.
**Branch:** `feature/tenant-data-mapping`
**Decision:** keep the application non-indexed and internal-preview only. This review is not a penetration test or production security certification.

## Scope and method

Reviewed the existing deployment repository `index.html` source and Supabase metadata only. No business rows, customer records, tax profile values, payout instrument values, secrets or credentials were queried. No authenticated attack simulation, browser execution, dependency audit or external penetration test was performed.

## Positive observations

1. The current frontend initializes Supabase with a publishable browser key. A publishable key is expected to be public; it is not an authorization boundary. No service-role key string or service-role credential pattern was found in the inspected HTML.
2. The inspected source contains no direct `eval()` or `new Function()` calls.
3. Dynamic HTML rendering uses an `esc()` helper that escapes ampersand, angle brackets, quotes and apostrophes in several user/data-derived text positions.
4. Supabase Auth password sign-in and signup are used; the UI states that a new user does not self-assign administrator permissions.
5. The financial profile, financial instrument and tax scenario tables have RLS enabled and policies restricted to the authenticated row owner via `auth.uid() = user_id`. Instrument inserts also verify the referenced profile belongs to the same authenticated user.
6. The payout-route reference table has RLS enabled with direction-access read policy and direction-editor write policy.
7. The page currently declares `noindex,nofollow`; this must remain until the public release gate is approved.

## Findings and recommendations

### F-01 — Sensitive finance and tax UI is present in the same browser application

The HTML contains screens and client queries for user financial profiles, financial instruments, tax scenarios and affiliate payout routes. These are sensitive workflows even when row-level security is present.

**Required before public pilot:**
- review every column and form field for data minimization;
- ensure bank/account identifiers, credentials and full payment details are never stored unless strictly required and protected by a dedicated design;
- prefer opaque provider references over raw credentials;
- test owner isolation with two authenticated users using direct PostgREST requests;
- review exports, logs, error messages, browser storage and backups for sensitive values;
- separate tax guidance from professional tax advice and show jurisdiction/time validity.

### F-02 — Broad `SELECT *` is used for personal finance records

The frontend loads personal finance profile, instrument and tax-scenario rows with `select('*')`, filtered by the current user ID. RLS is the server-side control, but broad selection makes future schema additions automatically visible to the browser.

**Recommendation:** replace with explicit column allowlists, review write payload allowlists, and add schema-change review so newly added sensitive columns are not automatically exposed. Do not change this in Production without a reviewed patch and regression tests.

### F-03 — Error display can include raw backend error text

The shared error formatter appends the raw backend message to a user-visible failure message. Backend errors can contain schema, constraint or implementation details.

**Recommendation:** show stable user-safe messages in the UI; send redacted diagnostics with correlation IDs to restricted logs. Never include tokens, SQL values or personal data in diagnostic output.

### F-04 — Dynamic HTML rendering requires regression coverage

The source uses `innerHTML` for tables and dashboard panels. An escaping helper is present and several interpolated values are escaped, but a source inspection cannot prove every path is safe.

**Recommendation:** add tests for HTML/script payloads in every user-controlled text field, including names, notes, URLs, labels and imported data. Prefer DOM `textContent`/node construction for untrusted values and strict URL allowlists for links. Preserve `noopener noreferrer` on external links.

### F-05 — Browser-side authorization is not independently proven

The frontend filters selected direction and current user in queries. These filters improve UX but do not enforce access. The backend policies are the actual boundary.

**Recommendation:** run direct authenticated API tests for every table and RPC under owner, non-owner, direction member, direction editor and anonymous roles. Include changed IDs, omitted filters, nested relations and stale sessions. Do not treat a hidden UI control as authorization.

### F-06 — Static HTML deployment has no verified public release boundary

The current README describes static Cloudflare Pages hosting with no build command. The application currently remains `noindex,nofollow`.

**Recommendation:** keep indexing disabled; do not promote the feature branch or change SEO metadata until tenant security, legal/privacy documentation, test evidence and owner approval are complete.

## Supabase metadata evidence

Read-only metadata confirms:
- `user_financial_profiles`: RLS enabled; authenticated owner-only ALL policy.
- `user_financial_instruments`: RLS enabled; authenticated owner-only ALL policy with profile ownership check on writes.
- `user_tax_scenarios`: RLS enabled; authenticated owner-only ALL policy.
- `affiliate_payout_routes`: RLS enabled; direction-access SELECT and direction-editor ALL policies.

FORCE RLS is not enabled on these tables. This review did not test behavior under service-role, table-owner, SECURITY DEFINER or administrative contexts. Do not interpret the policy inventory alone as proof of complete isolation.

## Release blockers

- Tenant/workspace ownership and membership enforcement for CRM, Operations and affiliate entities remains unverified.
- G52 end-to-end and direct API role-matrix tests have not been executed in a verified disposable staging environment.
- No independent penetration test or full frontend security test suite was run.
- Sensitive finance/tax screens require a dedicated data minimization and threat-model review.
- Public privacy/retention/support terms and license remain unapproved.
- Keep `noindex,nofollow`; no public launch.

## Recommended remediation order

1. Verify a disposable staging Supabase project and pin schema/migration versions.
2. Build direct API RLS tests for the four sensitive tables and all CRM/affiliate tables.
3. Replace `select('*')` with explicit select/write allowlists in a reviewed feature-branch patch.
4. Sanitize user-visible errors and introduce redacted correlation-based diagnostics.
5. Add XSS regression tests for every HTML-rendering template and URL field.
6. Run two-user/two-workspace security tests and G52 integration tests.
7. Complete privacy/legal and independent security review.
8. Only then request approval for pilot or public launch.

## Change log

- Documentation-only G57 pre-launch source and schema review.
- Supabase inspected at metadata/policy level only.
- No source code, database schema, data, credentials, secrets, auth settings, Cloudflare settings, indexing metadata, production deployment, paid services or external communications changed.

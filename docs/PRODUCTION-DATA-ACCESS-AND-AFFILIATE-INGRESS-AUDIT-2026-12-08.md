# Production data-access and affiliate ingress audit — 2026-12-08

## Scope and safety

Read-only inspection of the existing Supabase project `oliyosohbvroweyywzhf`, its public table metadata, RLS policies and deployed Edge Function source. This audit does not change Production schema, data, Auth, RLS, Edge Functions, secrets, Cloudflare resources or repository deployment settings.

## Findings

### 1. Global authenticated read on CRM directory tables — policy/model mismatch

The live Production database has RLS enabled on both `public.accounts` and `public.contacts`, but their SELECT policies are:

- `accounts_read_authenticated`: `auth.uid() IS NOT NULL`
- `contacts_read_authenticated`: `auth.uid() IS NOT NULL`

This means any authenticated user can read all rows in those tables, subject to table grants; the policy does not restrict visibility to creator, owner, administrator or members assigned to the relevant business direction.

This conflicts with the intended hybrid CRM access model documented for this project: shared company directory with scoped contact access, including creator/owner/admin/assigned direction members. The contact table contains email, phone, job title and free-text notes, so broad authenticated read has material privacy impact.

RLS is enabled, but `FORCE ROW LEVEL SECURITY` is false on these tables. That does not bypass RLS for ordinary authenticated requests, but privileged roles may bypass it as designed.

**Release gate:** do not expose CRM contacts to a multi-user production audience until a reviewed access matrix is implemented and tested using distinct authenticated identities. Decide explicitly whether account/company directory fields are globally shared while contact PII and notes remain scoped. A safe design may separate public/shared company metadata from restricted contact details or apply direction-membership predicates to contacts.

No policy changes were made.

### 2. Other inspected public tables

The read-only metadata query found RLS enabled on all inspected public application tables. Most direction-scoped tables have SELECT/INSERT/UPDATE/DELETE policies using `private.has_direction_access(direction_id)` and `private.can_edit_direction(direction_id)`. User financial profile/instrument and tax scenario tables use owner-bound `auth.uid() = user_id` checks, including ownership checks for linked instruments.

This is a metadata/policy-definition review, not a proof of effective access behavior under multiple real user JWTs. CI disposable PostgreSQL tests do not replace staging tests against the actual Supabase policy environment.

### 3. Live affiliate click contract

The deployed `affiliate-click` Edge Function is ACTIVE, version 1, with JWT verification disabled. It currently:

- Accepts GET requests and derives the tracking identifier from the final URL path segment.
- Looks up `affiliate_tracking_links.tracking_id` where status is `active`.
- Uses `SUPABASE_SECRET_KEYS.default` server-side for REST reads/writes.
- Inserts a row into `affiliate_clicks` with `click_ref`, direction/campaign/offer IDs and attribution metadata.
- Redirects to the configured destination after requiring HTTPS and rejecting URL credentials.
- Allows requests without an Origin header; when an Origin is supplied, it restricts it to `https://kapay-revenue-os.pages.dev`.

The live `affiliate_tracking_links` table contains `tracking_id`; the live `affiliate_clicks` table contains `click_ref`. The inspected schema does not contain `tracking_link_id` in `affiliate_clicks`.

This is incompatible with any un-reconciled Worker proposal that assumes a query parameter such as `tid`, a different public route shape, or a `tracking_link_id` event column. Keep that Worker ingress disabled until the route, lookup, persistence and deployment contracts are aligned.

Because JWT verification is disabled, the tracking identifier functions as a public bearer-like lookup value. Before broader launch, validate its entropy/non-enumerability, abuse/rate controls, bot filtering, replay expectations and operational monitoring. The HTTPS destination check is useful but is not a substitute for ingress abuse controls.

### 4. Live affiliate postback contract

The deployed `affiliate-postback` Edge Function is ACTIVE, version 2, with JWT verification disabled. It accepts GET and checks a shared `AFFILIATE_POSTBACK_TOKEN` supplied either as a Bearer Authorization header or as a `token` query parameter. It then resolves `click_ref`, upserts a conversion on `(source, external_conversion_id)`, and upserts or updates the related commission.

The query-string token path can expose a credential through request logs, analytics, browser history or intermediary systems. Before production partner onboarding, prefer an Authorization header or signed request (timestamp + nonce + HMAC), define rotation/revocation, and test replay protection. If a partner only supports query parameters, use a scoped, rotatable per-partner credential and treat URL logging/redaction as a release requirement.

### 5. Supabase development branch

The only listed development branch is `main`, with status `MIGRATIONS_FAILED`; its preview project reports `ACTIVE_HEALTHY`. The production project itself reports `ACTIVE_HEALTHY`. This is a release blocker for migration/staging validation, not evidence that Production itself is unhealthy.

Do not reset/delete/rebase/merge the branch or run migrations until the failed migration and branch state are diagnosed and a disposable safe recovery path is established.

### 6. Follow-up exposure-surface inspection and account-notes remediation draft

A follow-up read-only catalog inspection found no public views or materialized views whose definitions reference `accounts` or `contacts`, and no public functions/procedures whose stored definitions reference those table names. This narrows the immediately visible PostgREST exposure surface; it does not rule out dynamic SQL, indirect helper calls, exports, application-side queries or external integrations.

The live access state was rechecked: RLS remains enabled but not forced on `accounts` and `contacts`; `authenticated` still has table-level SELECT privilege; the two broad SELECT policies still use only `auth.uid() IS NOT NULL`. No Production access policy or grant was changed.

A non-deployable review draft now exists at `docs/sql/ACCOUNT-PRIVATE-NOTES-TENANT-DRAFT.sql`. It creates a separate one-to-one restricted notes relation, binds each note to its account/workspace through a composite foreign key, and limits access to active workspace owner/admin/manager/operator roles. Its backfill is non-destructive and verifies copied values; it deliberately does not clear `accounts.notes`.

The isolated PostgreSQL 17 contract `tests/account-private-notes-tenant-contract.sql` passed in GitHub Actions on commit `13d4abf95a1568126e4070f0938d0871958e996f`. It covers role-based read/write denial, suspended and cross-workspace membership, parent/workspace mismatch, and preservation of legacy notes. This is disposable CI evidence only, not validation against the live Supabase project.

**Production status remains NO-GO for multi-user CRM PII.** The original `accounts.notes` and `contacts` tables are still subject to the broad authenticated SELECT policies described above until a separately approved and validated migration is deployed.

## Recommended next actions

1. Build a CRM access matrix for company/account fields, contact PII, notes, and direction-specific business records.
2. Add two-or-more-user RLS tests for cross-direction access, owner/creator access, admin access, updates and attempted ownership reassignment.
3. Diagnose the failed Supabase branch without destructive reset; identify the first failed migration and compare its migration history to Production.
4. Reconcile the Worker ingress route with the exact live click function/table contract.
5. Harden the postback credential contract and add replay/idempotency tests.
6. Keep public click activation, new partner onboarding and Production migration rollout blocked until the above checks pass.

## Evidence boundary

This audit reports deployed source and policy definitions retrieved read-only on 2026-12-08. It does not claim that end-to-end authorization or partner attribution has been successfully exercised. No Production changes were made.

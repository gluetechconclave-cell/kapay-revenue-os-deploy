# React migration feature-parity register

Updated: 2026-12-07

## Current release boundary

- The legacy application in the repository root remains the production source of truth.
- React is isolated under `react-app/` and deployed only to the separate Cloudflare Pages Preview project.
- The Preview project accepts the `migration/react-foundation` branch only; production deployments are disabled.
- This register distinguishes migrated read/write workflows from functionality that still needs parity work.

## Implemented in React Preview

| Area | Current implementation | Data access |
|---|---|---|
| Overview | Active directions list | Read-only, authenticated |
| CRM | Accounts and contacts, company association | Read-only, existing authenticated RLS |
| Sales | Leads and opportunities: create/edit, status and pipeline-stage updates, account/contact association, shared direction selector | Authenticated writes through existing direction-scoped RLS |
| Operations | Tasks and delivery projects create/edit; task status/priority updates; activity create/edit; company/deal associations | Authenticated writes through existing direction-scoped RLS |
| Monetization | Advertisers, affiliate offers, campaigns, UTM tracking links, partner applications and affiliate content: create/edit; commissions and payouts remain read-only | Authenticated writes through existing direction-scoped RLS; no payout or payment actions |
| Analytics | Lead/deal/conversion/commission KPIs; weighted pipeline forecast; affiliate clicks, conversions, approved conversion value, commission totals, source mix and link-level clicks | Read-only, direction-scoped RLS; refreshes on focus; cached data becomes stale after 60 seconds |

## Affiliate analytics implementation boundary

- Reads `affiliate_clicks`, `affiliate_conversions`, `affiliate_commissions`, and `affiliate_tracking_links` using the authenticated Supabase browser client, with the selected `direction_id` filter and existing RLS.
- Excludes `is_test=true` click events from click totals, source mix, and conversion-rate denominator.
- Conversion rate is explicitly calculated as approved conversions divided by non-test clicks. Approved conversion amounts and commission amounts are displayed grouped by currency, never summed across different currencies.
- A conversion is considered attributed only when `click_id` is populated. Link-level clicks are a best-effort exact match of `click_ref` to `tracking_id`; the schema does not enforce this relation, so unmatched events remain in overall click totals and matched counts must not be treated as guaranteed attribution.
- Commission data is read-only. No conversion, commission, payout, payment, or financial record is created or changed by analytics.
- The Supabase production project remains unchanged; no synthetic records are inserted into it. A separate `/demo` workspace provides 85 clearly marked synthetic fixtures (five each across 17 categories) for visual and workflow test planning. Demo fixtures are static, are never sent to Supabase, and must not be interpreted as live business metrics. The real analytics workspace continues to read only actual database records.
- This is a reporting surface, not a tracking redirect or event-ingestion service. Tracking links currently store UTM URLs; click capture from external traffic and conversion imports/webhooks are not enabled by this stage. Data refreshes when the query becomes stale (60 seconds) and the user returns focus to the page; it is not a continuous polling feed.

## Legacy functionality still requiring migration

The current legacy `index.html` contains additional workflows that are not yet implemented in React:

- Record forms and mutations: `openForm`, `closeForm`, `save`, `removeRecord`.
- Direction task workflows: `createDirectionTask`, `directionTaskText`.
- AI assistant and AI task creation: `renderAssistant`, `createAiLeadTask`.
- Affiliate task creation and filtering: `createAffiliateTaskOnce`, `applyAffiliateFilters`.
- Financial profile workflows: `loadFinancialProfile`, `renderFinancialProfile`.
- Table preferences and personalization: `installTablePreferences`, `tableKey`.
- Additional dashboard rendering and category-specific widgets.

The legacy `payments.html` contains a separate payment-center workflow that is not migrated:

- Payment instrument and route presentation: `instrumentCard`, `routeFor`, `settingsFor`.
- Partner and payout readiness presentation: `renderPartners`, `partnerCard`, `renderReadiness`.
- Financial profile/session helpers: `fillProfile`, `showSession`.
- Affiliate payout route/profile data and associated settings.

## Recommended migration sequence

1. **Parity audit:** map every legacy form, table action, filter, status transition, and Supabase payload to a React feature contract.
2. **CRM delete and role-aware controls:** delete policies are admin-only; add explicit role-aware affordances only after a trusted role lookup. Do not weaken RLS.
3. **Sales writes:** migrate lead/opportunity creation and status transitions, preserving direction membership checks.
4. **Operations writes:** task/project/activity create/edit and status/priority changes are implemented in React Preview; destructive actions remain unavailable.
5. **Monetization workflows:** advertiser, offer, campaign, tracking-link, partner application and affiliate-content create/edit are implemented in Preview. Keep commission and payout lifecycle read-only until financial semantics and permissions are separately verified.
6. **Financial profile and payment center:** isolate this as a high-risk migration. No real transfer, payout, payment-method change, or financial setting mutation during Preview.
7. **Regression and release gate:** compare legacy and React behavior, test authorization boundaries, and request separate approval before any Production switch.

## Safety requirements

- Do not change Supabase schema or RLS policies merely to simplify the frontend.
- Never expose a Supabase service-role/secret key in browser code.
- CRM company/contact, Sales lead/opportunity, Operations task/project/activity, and Monetization advertiser/offer/campaign/tracking-link/application/content create/edit are enabled in Preview through the user's authenticated Supabase client and existing RLS policies. The app never bypasses RLS.
- CRM delete remains unavailable in the UI; existing delete policies are admin-only.
- Operations task/project/activity create/edit are enabled in Preview through authenticated Supabase client and existing direction-scoped RLS. Monetization advertiser/offer/campaign/tracking-link/application/content writes use existing RLS; commission and payout writes remain disabled pending separate review.
- Do not trigger real payment or payout actions from Preview.
- Do not change the existing Production Pages project or `main` as part of this migration.
- Test with fixtures and a dedicated non-production user before claiming end-to-end authenticated parity.

Partner applications enforce the existing database rule that exactly one target (network or program) is selected, and use the existing application-status and next-action-owner constraints. Affiliate content follows the existing content-status constraint and includes disclosure-required / disclosure-checked fields; publishing status is a workflow record only and does not publish to external platforms.

Tracking-link records store the destination URL and a generated UTM-decorated URL. This is not a redirect service, URL shortener, or click-event collector; those require a separately reviewed server-side tracking implementation.

## Current validation boundary

GitHub Actions currently validates TypeScript, ESLint, unit tests, production build, and the browser authentication gate. Cloudflare Preview builds and deploys the isolated React app. A real authenticated user session has not yet been exercised, so live Supabase data rendering remains pending user-session verification.


## Isolated demo dataset

- The React Preview navigation includes a dedicated **Тестовые данные** workspace. It contains five deterministic synthetic records in each of 17 categories: CRM accounts/contacts; sales leads/opportunities; operations tasks/projects/activities; monetization offers/advertisers/campaigns/tracking links/partner applications/affiliate content; analytics clicks/conversions; and finance commissions/payouts.
- All fixture IDs begin with `DEMO-`; the workspace is read-only and uses static TypeScript fixtures. It does not call Supabase, write to any table, create fake revenue in the real analytics panel, or initiate external actions.
- Unit tests enforce five records per category, unique IDs, and the expected total of 85 records.

# React migration — quality-first execution plan

Status: foundation / compatibility baseline  
Created: 2026-12-07  
Source branch: feature/responsive-category-navigation  
Source commit: 152c0e568f8c8beb3f71ac54b69c51cb3d495389

## Objective

Move KAPAY Revenue OS toward a maintainable React application without reducing existing product capability, changing business rules, weakening security, or interrupting the current Cloudflare Pages deployment.

This is an incremental migration. The current static application remains the behavioral reference until each React module passes parity checks. No production cutover is part of this branch.

## Non-negotiable invariants

1. Preserve all six top-level categories: Overview, CRM, Sales, Operations, Monetization, Analytics.
2. Preserve all current sub-sections, DIR-01—DIR-06 modules, tables, filters, forms, modal flows, and user-visible disclosures.
3. Preserve Supabase Auth session behavior and the existing project connection. Browser code may use only the publishable/anon key protected by RLS; never expose service_role or secret keys.
4. Preserve database schema, RLS policies, Edge Functions, payment configuration, payout profiles, and stored records. UI migration must not require schema changes by default.
5. Preserve the payment center route and its existing behavior until a dedicated payment-module parity suite is green.
6. Do not introduce paid services, duplicate integrations, new OAuth connections, or new external data pipelines.
7. Keep current static Cloudflare Pages deployment intact while the React app is developed and verified separately.
8. Do not switch Production or main as part of the migration branch.

## Existing frontend inventory

| Area | Current implementation | React target |
|---|---|---|
| Authentication | Existing Supabase browser client and auth UI | Auth provider + protected routes |
| App shell | Header, top category navigation, sidebar | AppShell, TopNavigation, CategorySidebar |
| Category landing | openCategoryLanding and category copy | CategoryLanding route/page |
| Workspaces | Existing sections moved into workspace container | WorkspaceLayout + module routes |
| CRM | Leads, accounts, contacts, touchpoints | Feature modules with service adapters |
| Sales | Opportunities and offers | Feature modules with service adapters |
| Operations | Projects, tasks, activities | Feature modules with service adapters |
| Monetization | Directions, Affiliate Engine, financial profile, payouts | Monetization modules |
| Payments | payments.html embedded in the payments workspace | PaymentCenter route, migrated only after parity |
| Tables and dialogs | Existing custom DOM components | Reusable DataTable, ColumnSettings, Dialog |
| Backend | Existing Supabase project, RLS, Edge Functions | Same backend contracts; no service-role client |

## Target architecture

```text
src/
  app/
    App.tsx
    router.tsx
    providers/
      AuthProvider.tsx
      QueryProvider.tsx
  layouts/
    AppShell.tsx
    WorkspaceLayout.tsx
  components/
    navigation/
    data-display/
    forms/
    dialogs/
    feedback/
  features/
    overview/
    crm/
    sales/
    operations/
    monetization/
      directions/
      affiliate/
      financial-profile/
      payments/
    analytics/
  lib/
    supabase/
      client.ts
      auth.ts
    api/
  styles/
    tokens.css
    globals.css
  test/
    contracts/
```

## Migration sequence and release gates

### Gate 0 — Baseline (this branch)
- Record existing navigation, authentication, payment, data, and security contracts.
- Add dependency-free static contract tests to catch accidental removal of critical routes and integration points.
- Keep existing HTML application deployable and unchanged in Production.

### Gate 1 — React foundation
- Add a pinned React/Vite toolchain and lockfile.
- Add TypeScript strict mode, linting, formatting, and unit/component test tooling.
- Create an isolated React entry point and app shell; do not replace the current root entry point yet.
- Build and test the React app in CI before wiring it into Cloudflare Preview.

### Gate 2 — Shared shell and navigation
- Implement all six categories, landing pages, category sidebar, active sub-section, responsive mobile navigation, keyboard support, and reduced-motion support.
- Compare desktop/mobile behavior against the current reference.
- Verify direct links, refresh behavior, unknown routes, and authenticated/unauthenticated states.

### Gate 3 — Data and auth adapters
- Wrap existing Supabase operations behind typed service adapters.
- Preserve table names, payload shapes, filters, sort order, error handling, optimistic updates, and authorization assumptions.
- Test session restoration, login, logout, expired session, and user isolation.
- Never bypass RLS or move privileged keys to the browser.

### Gate 4 — Feature-by-feature migration
- Migrate one bounded module at a time.
- Keep a documented parity checklist for every form, table, action, empty/loading/error state, and modal.
- Do not delete the legacy implementation for a module until its React equivalent passes the same acceptance tests.

### Gate 5 — Payment center
- Treat payouts and payment settings as high-risk functionality.
- Preserve all existing provider settings, financial profile fields, status transitions, audit information, and confirmation guards.
- Verify with non-production/test data only. No real payout, KYC submission, or payment action is part of UI migration.

### Gate 6 — Preview release and cutover decision
- Run unit, component, accessibility, static, browser, API-contract, and responsive tests.
- Verify no unexpected Supabase schema/function changes.
- Compare legacy and React behavior for all migrated modules.
- Deploy only to a dedicated Preview target. Production cutover requires a separate explicit approval.

## Required quality gates

- TypeScript strict build with no type errors.
- Lockfile committed; dependency versions pinned and vulnerability review recorded.
- No secrets in source, built assets, source maps, or client environment variables.
- RLS remains the enforcement boundary for user data.
- All six categories and every existing sub-section have route coverage.
- Desktop and mobile layouts have no unintended horizontal overflow.
- Keyboard navigation, visible focus, semantic labels, and reduced-motion behavior work.
- Critical flows pass end-to-end tests with seeded test accounts/data.
- Existing payment flows pass regression tests without initiating real transfers.
- Build output is reproducible and Cloudflare Preview deploys successfully.
- Rollback to the existing static application remains available until cutover is approved.

## Current limitations / work not claimed

This branch establishes the migration plan and compatibility checks only. It does not yet contain a React runtime, migrated React modules, a new production build, or a Production deployment. The existing app remains the source of truth until the relevant gates are completed.

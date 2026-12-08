# G61 — Product domain map and entity registry

## Purpose and evidence boundary

This document consolidates the observed public-schema inventory into a maintainable domain map. It is based on read-only catalog inspection of Supabase project `oliyosohbvroweyywzhf`, not on business-row data. The machine-readable counterpart is `tests/fixtures/product-domain-registry-g61.json`.

The inventory contains **30 public tables** across CRM, sales, operations, monetization, attribution, finance, identity, configuration and governance. Scope columns below are observed column names; their presence does not prove effective authorization.

## Domain map

| Domain | Tables | Default handling |
|---|---|---|
| CRM | accounts, contacts | Shared entity model unresolved; keep tenant modules gated |
| CRM & sales | leads, opportunities | Direction scope; enforce linked entity scope |
| Operations | activities, tasks, delivery_projects, touchpoints | Direction scope; validate every parent link |
| Sales | offers | Direction scope; commercial data |
| Monetization | affiliate_advertisers, affiliate_applications, affiliate_campaigns, affiliate_content, affiliate_networks, affiliate_offers, affiliate_programs, affiliate_tracking_links | Direction scope; separate operational access from provider secrets |
| Attribution | affiliate_clicks, affiliate_conversions | Server-ingested events; deduplicate and preserve provenance |
| Finance operations | affiliate_expenses | Restricted workflow; approval and audit |
| Finance ledger | affiliate_commissions, affiliate_payouts | Server-controlled, immutable evidence, maker-checker |
| Finance routing | affiliate_payout_routes | Restricted; never expose credentials or full payment details |
| Personal finance | user_affiliate_payout_profiles, user_financial_instruments, user_financial_profiles, user_tax_scenarios | User-owned; strict owner isolation and field minimization |
| Identity | profiles | Auth identity relation; verify trigger and policies |
| Configuration | directions | Authenticated catalog read is current behavior; keep catalog metadata non-sensitive |
| Governance | audit_log | Server-owned, append-only, redacted |

## Scope model chosen for architecture

Use a layered scope contract:

1. **Workspace is the tenant boundary** for customer-owned business data.
2. **Direction membership is a narrower capability boundary** inside that workspace.
3. **User ownership** remains the boundary for private tax, financial profile, instrument and payout-profile data.
4. **Server-only ingestion/posting** governs behavioral event and financial ledger writes.
5. **Public/authenticated catalogs** are exceptions only when their fields are deliberately non-sensitive.

This is the target architecture, not a statement that the current schema already implements it. Current catalog inspection shows no `workspace_id` on any of the 30 public tables. Direction scope exists on most business/affiliate records, but not on accounts and contacts. Those two tables must not be treated as tenant-isolated until an explicit ownership/access mapping is approved and implemented.

## Entity relationship rules

- A contact must belong to an account in the same workspace.
- A lead/opportunity/activity/touchpoint that references an account or contact must have a valid access path to both the entity and the direction-scoped record.
- A delivery project, task or activity cannot create an indirect disclosure of an inaccessible account/contact.
- A direction ID from the browser is a requested scope, never proof of permission.
- Workspace switching clears tenant-scoped query caches before displaying the next workspace.
- Cross-workspace references are rejected at the database layer using validated constraints, not merely hidden in UI filters.
- Personal financial data must never be copied into shared CRM entities or aggregate dashboards.

## Required extension convention for new modules

Every future entity must declare:
- domain and owning aggregate;
- primary key and parent relationships;
- workspace ownership source;
- direction access requirement, if applicable;
- personal/business/financial sensitivity;
- permitted read roles and write capabilities;
- lifecycle state machine and terminal states;
- audit event requirements;
- idempotency key for retriable operations;
- retention/deletion policy;
- export and reporting rules;
- API projection allowlist;
- RLS and negative-test coverage.

A module is not ready for activation if any of these are unknown for sensitive data.

## Release gates

- Keep workspace and tenant data feature flags disabled until migration, RLS, grants, composite FK and two-user negative tests pass in isolated staging.
- Do not backfill unknown owners or workspace IDs by guesswork.
- Do not expose financial raw rows to general operators or analysts by default.
- Do not infer the names or business meaning of the five configurable directions; preserve the catalogue as data-driven.
- Reconcile the existing failed development migration branch before any staging rollout.

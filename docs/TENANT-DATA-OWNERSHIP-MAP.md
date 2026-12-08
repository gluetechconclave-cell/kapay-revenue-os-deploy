# KAPAY Revenue OS — verified tenant data ownership map

**Audit date:** 2026-12-07  
**Source:** live Supabase project, read-only SQL metadata and aggregate queries  
**Branch:** feature/tenant-data-mapping  
**No row-level personal or business content is reproduced here.**

## Executive decision

The existing database can be migrated to a **single restricted legacy workspace** for the one currently registered user, but only after the additive workspace identity schema and two-account test harness are validated outside Production.

This is an evidence-based migration candidate, not permission to apply it now.

Why this is currently supportable:
- Auth contains 1 user; profiles contains 1 row; private.user_roles contains 1 global admin role.
- private.direction_memberships contains 5 rows for 1 user across 5 of the 6 active directions.
- CRM accounts and contacts each contain 3 rows; all have non-null created_by, each table has one distinct creator, and all contact → account links are valid. Contact creator/account creator mismatches: 0.
- Leads (3), opportunities (3), projects (3), tasks (8) and activities (3) are associated with one distinct owner/creator where the corresponding field exists. The operational rows use 3 directions: DIR-01, DIR-02 and DIR-04.
- No evidence of a second customer/user currently exists in the live Auth dataset.

Important qualification: the current admin can see beyond ordinary direction membership because `private.is_admin()` is an explicit bypass in the existing helper functions. The one-user result does not prove how a second account would experience every current RLS policy.

## 1. Live identity and direction picture

| Object | Current observed state | Target treatment |
|---|---:|---|
| Auth users | 1 | Provision one personal legacy workspace for this existing user |
| Profiles | 1 | Keep as identity/profile; do not replace |
| Global roles | 1 admin | Map to workspace owner/admin only after explicit role mapping; retain global operator role separately if needed |
| Direction memberships | 5 rows, 1 user | Translate to module access evidence, not tenant ownership |
| Direction definitions | 6 active | Shared reference catalog; not tenant rows |
| Workspace memberships | 0 | Additive identity layer, not present yet |

The six directions:
- DIR-01 — advertising and traffic management
- DIR-02 — analytics and tracking
- DIR-03 — SEO and website development
- DIR-04 — AI and business automation
- DIR-05 — platform monetization
- DIR-06 — affiliate traffic monetization

The current user has direction memberships for DIR-01 through DIR-05, but not DIR-06. DIR-06 contains 88 affiliate records and is accessible to the current global admin through the existing admin bypass. This must not be interpreted as an existing workspace membership.

## 2. Row ownership evidence

### CRM and sales

| Table | Rows | Ownership evidence | Direction relationship | Proposed migration |
|---|---:|---|---|---|
| accounts | 3 | All created_by set; one distinct creator | No direction_id | Assign to restricted legacy workspace after owner ID is verified against the sole Auth user |
| contacts | 3 | All created_by set; one distinct creator; no creator/account mismatches | Via account_id | Same legacy workspace; composite tenant-safe account FK |
| leads | 3 | One distinct owner; no null owner | DIR-01, DIR-02, DIR-04 | Legacy workspace; validate account/contact references |
| opportunities | 3 | One distinct owner; no null owner | DIR-01, DIR-02, DIR-04 | Legacy workspace; validate account/contact references |
| delivery_projects | 3 | One distinct owner; no null owner | DIR-01, DIR-02, DIR-04 | Legacy workspace; validate account/opportunity/offer references |
| tasks | 8 | One distinct creator; no null creator or assignee | DIR-01, DIR-02, DIR-04 | Legacy workspace; account is optional; two rows currently have no account |
| activities | 3 | One distinct creator; no null creator | DIR-01, DIR-02, DIR-04 | Legacy workspace; validate optional account/contact/opportunity references |
| touchpoints | 3 | No user owner field; all 3 rows link to an account and contact; no orphaned links | DIR-01, DIR-02, DIR-04 | Derive workspace from the verified CRM graph and keep composite same-workspace account/contact references |
| offers | 3 | No user owner field | Three distinct directions | Treat as tenant-owned commercial catalogue until confirmed otherwise; do not expose globally |

All CRM contact → account links are present and resolve. No orphaned contacts were found. The current data graph is small, but tenant migration must preserve all relationship edges.

### Affiliate / monetization records

| Table | Rows | Ownership evidence | Proposed treatment |
|---|---:|---|---|
| affiliate_networks | 7 | created_by is null for all; DIR-06 | Restricted legacy workspace; possible reusable catalogue only after content review |
| affiliate_programs | 30 | created_by is null for all; DIR-06 | Restricted legacy workspace; do not publish globally by default |
| affiliate_offers | 30 | created_by is null for all; DIR-06 | Restricted legacy workspace; future “copy to workspace” template action, never shared live rows |
| affiliate_advertisers | 5 | created_by is null for all; DIR-06 | Restricted legacy workspace; advertiser/contact details may be personal/business-confidential |
| affiliate_applications | 3 | created_by is null for all; DIR-06 | Restricted legacy workspace; contains business, audience and contact-related fields; treat as confidential |
| affiliate_campaigns | 5 | created_by and owner_id are null for all; DIR-06 | Restricted legacy workspace |
| affiliate_content | 5 | created_by is null for all; DIR-06 | Restricted legacy workspace |
| affiliate_payout_routes | 3 | DIR-06 | Restricted reference data until source and publication rights are verified |
| affiliate_tracking_links | 0 | Empty | Future tenant-owned |
| affiliate_clicks | 0 | Empty | Future tenant-owned event telemetry |
| affiliate_conversions | 0 | Empty | Future tenant-owned attribution records |
| affiliate_commissions | 0 | Empty | Future tenant-owned finance/commission records |
| affiliate_expenses | 0 | Empty | Future tenant-owned finance records |
| affiliate_payouts | 0 | Empty | Future tenant-owned payout records; execution remains disabled |

There are 88 rows across the first eight populated DIR-06 tables. All have no creator/owner attribution where those fields exist. They are not safe to classify as public catalogue content. Keep them in a restricted legacy workspace until the user confirms their provenance, licensing and confidentiality.


All observed affiliate relationship checks currently return zero orphans for campaign→offer, offer→program, program→network and application→program/network. This validates the present graph's referential integrity, not its ownership or right to publish. The three rows in `public.offers` span three directions and have no creator field; keep them tenant-owned until their intended sharing model is confirmed.

**Product improvement:** for future accounts, provide an explicit “Copy catalogue to this workspace” workflow that copies only reviewed, licensed, non-personal reference records and rewrites all dependent IDs. Never grant direct cross-workspace reads to a shared operational table merely to reuse seed data.

### Personal finance and identity

| Table | Rows | Data class | Proposed scope |
|---|---:|---|---|
| profiles | 1 | Personal profile | User identity; preserve existing table and trigger |
| user_financial_profiles | 0 | Highly sensitive personal/financial/tax context | User-owned, not automatically shared with workspace members |
| user_financial_instruments | 0 | Financial instrument/payment details | User-owned, explicit field-level access only |
| user_tax_scenarios | 0 | Tax/residency information | User-owned and confidential |
| user_affiliate_payout_profiles | 0 | User payout preference + direction/program references | User-owned; workspace context may be linked, but never broaden visibility by default |

These financial tables should remain user-scoped unless a future product requirement and access model explicitly define delegated finance access. Workspace roles such as finance_viewer must not automatically grant access to legal names, tax residence or payment instrument details.

### Audit and shared references

| Table | Treatment |
|---|---|
| directions | Shared immutable module catalogue; workspace enables/disables modules through a separate join table |
| audit_log | Preserve legacy rows; future events need workspace_id and actor identity; append-only to ordinary browser roles |
| private.direction_memberships | Legacy authorization source during transition; do not delete until dual authorization and reconciliation pass |
| private.user_roles | Existing global roles; map admin capability deliberately, do not equate global admin with every workspace owner |

## 3. Critical current RLS issue

The live policies on `accounts` and `contacts` are broader than tenant isolation:

- SELECT permits every authenticated user.
- INSERT and UPDATE call `private.can_edit_any_direction()`.
- That helper returns true for a global admin **or any user with a direction_manager/specialist role in any direction**. Since accounts and contacts have no direction_id, the write predicate cannot restrict the row to the user's assigned direction.
- DELETE is admin-only.

This creates both read and write cross-direction exposure for any future non-admin manager/specialist account. Do not open unrelated customer registration while these policies remain the active authorization boundary.

The current user has the global admin role, so the existing one-user test environment cannot prove the behavior for non-admin members. Two-account tests must include at least one non-admin manager and one operator/analyst role.

## 4. Direction membership is not tenant membership

Current direction usage:
- DIR-01: 1 membership; 1 lead, 1 opportunity, 4 tasks, 1 activity and 1 project
- DIR-02: 1 membership; 1 lead, 1 opportunity, 2 tasks, 1 activity and 1 project
- DIR-03: 1 membership; no CRM/operations rows observed
- DIR-04: 1 membership; 1 lead, 1 opportunity, 2 tasks, 1 activity and 1 project
- DIR-05: 1 membership; no CRM/operations rows observed
- DIR-06: 0 ordinary memberships; 88 affiliate records

A direction represents a functional module, not a customer boundary. Multiple workspaces may enable the same direction. The new model must be:

`workspace → workspace_direction_access → shared direction catalogue`

Operational rows then belong to a workspace and may optionally reference a direction. Never map `direction_id` directly to `workspace_id`.

## 5. Safe migration strategy

### Legacy workspace
- Create exactly one personal workspace for the sole existing Auth user.
- Assign the current user's CRM and operations rows to that workspace after verifying every owner/creator reference equals the Auth user.
- Assign the 88 unowned DIR-06 affiliate rows to the same restricted legacy workspace as confidential legacy content; do not infer that null creator means public.
- Preserve the six shared direction definitions.
- Map existing direction memberships to workspace module access only after confirming whether DIR-06 should be enabled for the legacy workspace. Admin bypass alone is not evidence of an enabled module.
- Keep user financial tables user-owned; no data exists there currently.

### New registrations
- A signup provisions a personal workspace and owner membership idempotently.
- The existing `on_auth_user_created → public.handle_new_user()` profile trigger must remain intact; workspace provisioning should be a separately reviewed, ordered trigger or a single carefully composed function with rollback semantics.
- Do not rely on user-editable user_metadata for authorization.
- A failed workspace provision must never create a broadly authorized account. Either fail the signup transaction safely or create a recoverable onboarding state with zero operational access.

### Tenant-safe relationships
- Add workspace_id to tenant-owned tables only after the classification is approved.
- Add unique (workspace_id,id) constraints on referenced tenant entities and composite foreign keys for same-workspace references.
- Examples: contacts(account_id), leads(account_id/contact_id), opportunities(account_id/contact_id), tasks(account_id/opportunity_id), activities(account_id/contact_id/opportunity_id), delivery_projects(account_id/opportunity_id/offer_id), affiliate campaigns/offers/programs/network links.
- Null optional relationships remain valid; non-null references must resolve inside the same workspace.
- Audit events must retain historical identity even if a workspace is later archived.

## 6. Required negative tests

Two independent auth users in two workspaces:
1. User A cannot SELECT B's accounts, contacts, leads, opportunities, tasks, activities, projects, affiliate data, audit events or finance records.
2. User A cannot INSERT/UPDATE a row with B's workspace_id.
3. User A cannot attach a B-owned account/contact/opportunity/offer to an A-owned record.
4. Changing workspace_id during UPDATE is rejected by WITH CHECK.
5. A member removed from a workspace loses access on the next database request, independent of stale client-side workspace selection.
6. An analyst cannot write; an operator cannot manage memberships or security settings; a finance viewer cannot access personal tax/payment instrument fields or execute payouts.
7. A global platform operator is separately controlled, fully audited and not represented as a normal workspace owner.
8. Failed signup provisioning does not leave a user with access to any operational row.
9. Repeated signup/provisioning events do not create duplicate workspace or membership rows.
10. Demo snapshot assignment does not copy operational/customer data or widen workspace access.
11. Shared catalogue copy creates new tenant-owned rows with remapped IDs; no foreign key points back into another tenant.
12. RPCs, exports, analytics, storage paths and background jobs enforce the same workspace boundary as table RLS.

## 7. Current decision / blockers

**Decision:** proceed with an additive workspace identity layer and restricted legacy workspace. Do not yet write a Production migration or alter existing RLS.

Before a deployable SQL migration:
- create/obtain an isolated non-production Supabase environment;
- verify exact owner IDs against Auth identities without copying identifiers into docs;
- validate every FK and relationship, including affiliate tables and nested dependencies;
- review grants/EXECUTE on SECURITY DEFINER helpers and function owners;
- design migration order around the existing profile trigger;
- run two-user pgTAP/integration tests and advisor checks.

No schema, policy, trigger, grant, Auth setting, secret or Production deployment was changed in this stage.

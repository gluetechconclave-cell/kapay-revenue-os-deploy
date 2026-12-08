# G37 — SQL compatibility audit

**Scope:** static source review of the current G12–G35 SQL artifacts and release dependencies.
**Decision:** do not assemble or apply a combined migration yet.

## Findings requiring resolution before a real migration

### 1. G7 and G30 commission terms overlap

- G7 proposes `public.affiliate_commission_terms_versions` with a set of immutable terms fields and workspace/program/offer relationships.
- G30 is a later finance terms design and its tests define the current target contract.
- G28's early notes refer to G7 terms versions, while the later finance architecture refers to G30.
- These are not two sequential tables or two migrations. A single canonical model must be selected. Reconcile schema location, naming, effective interval semantics, revocation behavior, version uniqueness for NULL offer scope, parent composite FKs, and references from conversions/commissions. Preserve G7 as historical design evidence; do not apply both.

### 2. Design fragments are not executable migration files

G28, G29, G30, G31 and the G32 settlement concurrency refinement contain illustrative SQL/comments and pseudocode fragments. They intentionally omit complete object definitions, grants, indexes, triggers, preflight guards and migration transaction boundaries. Their contract tests prove selected invariants in disposable fixtures, not deployability. Convert them into a complete canonical migration only after all referenced tables and functions exist.

### 3. Workspace identity and Auth trigger composition

The identity draft adds a separate `after insert on auth.users` trigger and deliberately preserves `on_auth_user_created → public.handle_new_user()`. The target Supabase environment must confirm exactly one existing profile trigger/function and test both triggers in the same signup transaction. Test duplicate/retry behavior, trigger failure rollback and profile creation. The G12 rollback is safe only for an empty, isolated workspace identity installation with no downstream dependencies; it is not a general rollback after tenant data exists.

### 4. CRM additive phase is not isolation

CRM additive SQL leaves `workspace_id` nullable and adds composite FKs with PostgreSQL's default MATCH SIMPLE behavior. Rows with NULL tenant keys can bypass composite relationship checks. Do not enable tenant data access or feature flags until every in-scope row has evidence-backed ownership, all tenant keys are non-null, all FKs are validated, and two-user RLS tests pass. The RLS draft uses restrictive policies that intentionally intersect with existing permissive direction policies; the effective policy set and table grants must be tested together. Existing broad CRM policies remain a blocker until this gate is met.

### 5. Audit model/producer ordering

The G20 producer draft is additive to the G19 workspace audit read model and expands its event-type contract. Apply the read model first, then producer changes and producer-specific triggers in dependency order. Verify the event type allowlist, role fields and source table columns are identical to the contract tests. The finance audit trigger writes to existing admin-only `public.audit_log`; it is not a substitute for workspace audit events and must not be exposed as a workspace feed.

### 6. Finance audit trigger and append-only ledgers

The finance audit trigger draft listens to INSERT, UPDATE and DELETE for commissions/payouts and logs a redacted allowlist of fields. Later G29–G35 architecture treats payout and financial history as immutable/append-only. Before deployment, reconcile this mismatch: destructive DELETE should be denied by the final finance model, and corrections should be compensating entries. Keep this audit trigger admin-only unless a separately reviewed workspace audit producer is implemented.

### 7. Affiliate inbox prerequisites and state evolution

G5 inbox requires tenant-owned `affiliate_clicks` with a unique, unambiguous click reference and composite workspace key. G6 then extends inbox state/lease semantics and adds retry recovery. Do not install G6 before the final G5 table and transition guard are agreed. Confirm that the deployed state check includes every state used by G6, including retry waiting, and that terminal states cannot reopen. Service-role execution grants are deferred and must be narrow.

### 8. Private schema and extension assumptions

Identity and membership drafts rely on the `private` schema; G15 requests `pgcrypto` in the `extensions` schema. Verify the target database's extension installation/schema and grants rather than assuming the extension can be relocated. Verify private schema USAGE and function EXECUTE grants for each exact caller role. Never grant direct browser access to private membership, rate-limit, inbox or payout tables.

### 9. Ownership and provenance gates

- CRM creator/owner evidence must be reconciled with every parent/child relation.
- DIR-06 affiliate legacy records remain restricted until approved row-level mapping.
- Finance ownership cannot be inferred from direction, email, profile metadata or related account names.
- Personal payout profiles and financial instruments remain user-owned, not workspace-owned.

### 10. Provider and callback contract

G31 payout settlement sketches and G35 reconciliation require provider/account/execution references and an official statement line identity. No provider is selected. Do not invent provider-specific fields or enable a generic payout adapter before a provider's official webhook/signature and statement schema are documented. HMAC secret setup, rate-limit namespace verification and deployment are separate approvals.

## Compatibility classification

| Artifact family | Current classification | Safe next action |
|---|---|---|
| G12 identity core | Executable review draft | Disposable Supabase-compatible integration test; no live apply |
| G15/G16/G17/G18 membership | Executable review drafts | Consolidate exact RPC/table grants and lifecycle tests |
| G19/G20 audit | Executable review drafts | Align event catalog/read model/producers and verify transaction atomicity |
| CRM additive/RLS | Executable review drafts | Resolve ownership and nullable-key staging before any exposure |
| Touchpoints | Executable review draft | Validate parent-derived workspace and null/dual-parent behavior |
| G5/G6 inbox/processor | Executable review drafts | Reconcile schema/state evolution and run two-session tests |
| G7/G28–G31 finance SQL | Design sketches | Produce canonical schemas from contracts, not by concatenation |
| G32 SQL fragment | Algorithm fragment | Implement inside complete tested function/migration |
| G33–G35 | Contract/documentation layer | Keep as downstream invariants; implementation depends on canonical finance schema |
| G12/G21/G27/G36 preflights | Read-only diagnostics | Run only against explicitly identified environment; no automatic GO |

## G37 gate

The SQL package is **not ready for a unified migration bundle**. A unified registry and static guard are ready, but implementation must remain staged by dependency. The next engineering step is to resolve the canonical finance schema and then build an executable disposable integration migration set for the identity/membership/CRM foundation, with Supabase-specific Auth/PostgREST/RLS behavior explicitly represented.


## G40 resolution — canonical commission terms model

G40 resolves finding 1 above. G30 is selected for effective-time and revocation semantics; compatible G7 evidence and calculation fields are incorporated into one future canonical schema named `public.affiliate_commission_terms_versions` with append-only `public.affiliate_commission_terms_revocations`. The historical G7/G30 SQL sketches remain unmodified and neither is a migration. V1 prohibits retroactive approval, uses exact offer scope without program fallback, and preserves the G30 no-fallback behavior after revocation. Adjustment policy is explicit and snapshot-linked to G34. See `docs/FINANCE-COMMISSION-TERMS-CANONICAL-G40.md`; implementation and concurrency tests are deferred to G41.


## G41 progress — canonical terms contract and multi-entity test fixture

G41 adds a disposable PostgreSQL contract for the G40-selected canonical terms semantics: evidence-backed independent approval fields, explicit G34 adjustment policy, minimum/maximum formula controls, currency/precision, fixed qualified-event and percentage sale calculations, exact offer scope, future-effective boundaries, cross-workspace parent rejection, and no fallback after revocation of the latest applicable version. This contract remains isolated under `finance_g41`; it is not a live schema migration and does not yet implement hosted Supabase grants/RLS or trusted approval RPCs.

The project now also has a synthetic multi-entity test graph with two isolated workspaces, role coverage and multiple records in each of the 17 product categories. Relationship edges are checked for dangling targets and cross-workspace references. Click/conversion metrics are synthetic aggregates, commissions are forecast/manual-review only and payouts are non-payable. The fixture is not auto-imported into Supabase. The existing 17-record shared demo snapshot remains untouched until workspace-scoped snapshot migration is designed and tested.


## G42 review — approval trust boundary and workspace-scoped QA

- The G42 behavioral contract uses SECURITY INVOKER RPCs and derives the actor only from auth.uid(); no caller-supplied actor/workspace/role is accepted. A private membership helper determines active workspace capability.
- Terms, revocations and calculation snapshots use ENABLE + FORCE ROW LEVEL SECURITY in the disposable contract. Maker-checker prevents self-approval, operators cannot approve, approval evidence is required, and approved terms/snapshots/revocations are immutable.
- The two-session G42 race harness checks one terminal approval outcome and no duplicate approval. It is an isolated race fixture, not proof of concurrency behavior in the final hosted Supabase schema.
- The G41 synthetic graph now also models one analyst identity belonging to both workspaces. The validator checks that changing active workspace only changes the visible row scope, while analyst and finance_viewer remain read-only. It does not seed Supabase or represent a live multi-account test.
- OPEN REVIEW POINT: G42 test schema is a behavioral reference, not yet a composable migration. Before staging, reconcile composite program/offer FKs, private helper ownership, SECURITY DEFINER hardening, exact grants and role semantics with the final Workspace Foundation. Run two-user Auth/PostgREST tests against a Supabase-compatible staging database.


## G43 review — frontend cache and active-workspace isolation

- React tests now verify that switching workspace membership clears cached tenant data before rendering the newly selected scope; membership results remain cached.
- An arbitrary workspace ID not present in the authenticated membership list cannot become the active workspace.
- All 17 product-category cache keys are checked for user/workspace separation.
- These tests protect against stale UI data and accidental cross-tenant cache reuse only. They do not authorize access: hosted RLS and server-side authorization remain mandatory. Every module-specific hook still needs end-to-end validation against the eventual staging schema.


## G44 review — multi-workspace identity and client-claim spoofing

- The active workspace ID is deliberately not an authorization input. RLS derives access from authenticated user identity and private membership records.
- A user with valid memberships in Alpha and Beta may access both, with role capabilities evaluated independently in each workspace. A client-supplied workspace claim cannot grant access to a third workspace.
- Workspace identity is immutable on tenant rows, even if the same user belongs to both workspaces.
- The contract is a generic disposable RLS fixture; every final business table still needs its own tenant-safe FKs, RLS policy and hosted two-account tests.


## G45 review — operator assignment-level access

- Operator role capability is not workspace-wide CRM/sales write. The RLS contract scopes SELECT/UPDATE to records whose assignee equals auth.uid(); INSERT requires self-assignment.
- WITH CHECK prevents an operator from transferring a record to another assignee. Composite `(workspace_id, assignee_user_id)` FK prevents cross-workspace assignee references.
- Manager remains able to assign to another active workspace member; analyst remains read-only; finance_viewer receives no operational detail.
- This generic table contract is not sufficient for rollout. Apply and test the same semantics on each final CRM/sales relation, including assignment provenance, status changes, audit events and composite FKs, in hosted staging.


## G46 review — UI permission parity and conservative operator behavior

- Mutation controls are hidden/guarded in CRM, sales, operations and monetization panels according to the closed workspace permission map.
- Operator is not granted CRM/sales UI writes merely because the role matrix contains assigned-only capabilities. Existing accounts/contacts use `created_by`; leads/opportunities expose `owner_id`, whose exact assignment semantics have not yet been approved. Therefore operator write controls stay hidden until explicit assignment mapping and RLS are complete.
- Operator retains operations writes through `operations.write`; analyst and finance_viewer are read-only outside their defined summary/audit scopes. Monetization configuration is restricted to owner/admin.
- Legacy mode bypasses workspace-only gates to preserve existing behavior.
- These are UI hints and client-side guards. They cannot replace database policies; direct PostgREST calls remain a staging RLS test requirement.


## G46 review — React role/UI parity

- G45 assigned-only semantics are reflected in CRM/sales UI: accounts/contacts remain full-write-only; leads/opportunities may use `sales.write.assigned` only when the separate `operatorAssignmentReady` gate is true (both tenant data and `VITE_ENABLE_OPERATOR_ASSIGNMENT_UI`). Create controls still require full `sales.write` until a trusted self-assignment insert contract is available.
- Submit handlers re-check create vs edit capability. This reduces accidental UI exposure but does not replace database policies.
- Operations and monetization controls align with the six-role matrix. Real-table RLS and hosted browser tests remain blocked on staging/schema readiness.


## G47 review — real CRM/sales ownership columns

- Generated Supabase types confirm accounts/contacts have nullable `created_by` but no `owner_id`/`assigned_to`; leads/opportunities have nullable `owner_id` and no `created_by`/`assigned_to`.
- Therefore the G45 generic `assigned_to` test is a policy model, not a direct schema mapping. Do not equate `created_by` with assignment.
- G47 uses `owner_id` for lead/opportunity assignment, with a composite workspace membership FK and authenticated-user checks for operator insert/update. Accounts/contacts stay full-write-only until a separate assignment model exists.
- Hosted staging and real table policy verification remain mandatory before enabling the dedicated operator assignment flag.


## G47 hardening — active owner, creator provenance and operator read scope

- The disposable CRM/sales contract now validates that lead/opportunity owner assignments target active memberships; composite workspace FKs reject cross-workspace owners, and a trigger rejects suspended members.
- Accounts/contacts creator provenance is derived from `auth.uid()` on INSERT and immutable afterward. Separate INSERT/UPDATE policies avoid a broad `FOR ALL` policy; no DELETE grant/policy is present.
- Operator SELECT is intentionally workspace-wide per G14 `crm.read`/`sales.read`; operator writes remain self-assigned on leads/opportunities. Accounts/contacts remain non-writable for operators.
- Positive self-assignment INSERT and negative other-user/suspended-member assignment tests are included. Hosted Supabase RLS and real data provenance remain release gates.


## G48 — current Supabase Production readiness evidence

- Read-only inspection of project `oliyosohbvroweyywzhf` (PostgreSQL 17.12, ACTIVE_HEALTHY) confirms no `workspaces`, `workspace_memberships`, `workspace_direction_access` tables and no `workspace_id` on CRM/sales/operations tables.
- RLS is enabled but FORCE RLS is disabled on accounts, contacts, leads, opportunities, tasks, activities and delivery_projects.
- Accounts/contacts SELECT is authenticated-wide; their write predicates use `can_edit_any_direction()`. Leads/opportunities use direction access/edit predicates and do not enforce owner_id assignment in the current live policies.
- All three leads and opportunities have non-null owner_id, but only one distinct owner exists in each table. This is not enough evidence to enable operator assignment UI.
- Private `direction_memberships` and `user_roles` have no anon/authenticated table privileges; the Supabase linter's no-policy warning is not evidence of direct Data API exposure.
- Supabase Security Advisor reports Leaked Password Protection disabled; this setting was not changed.
- Decision: NO-GO for workspace tenant rollout and operator assignment flag until staging migrations, broad CRM policy fixes, FORCE RLS and multi-user tests are complete.


## G49 review — Supabase advisor findings

- Security advisor: leaked-password protection disabled; private direction membership/user-role tables have RLS enabled with no policies but no anon/authenticated table privileges.
- Performance advisor: multiple permissive SELECT policies on `affiliate_payout_routes`; unindexed `user_affiliate_payout_profiles.direction_id` and `network_id` FKs; 56 unused-index notices that should not be acted on without representative workload.
- Health advisor: no findings. These are review items, not applied fixes. Auth setting, SQL policies and indexes remain unchanged pending staging and explicit approval.

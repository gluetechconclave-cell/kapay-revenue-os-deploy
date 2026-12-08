# G21 — Workspace audit producer readiness and coverage

**Status:** review specification and read-only preflight only. No SQL applied.  
**Branch:** `feature/tenant-data-mapping`  
**Production:** unchanged.  
**Purpose:** establish a defensible release gate before enabling the workspace audit feed.

## 1. G20 membership producer status

| Source | Event coverage in draft | State |
|---|---|---|
| `private.workspace_invitations` | `member.invited`, `member.invitation_revoked` | Draft trigger producers; disposable PostgreSQL contract |
| `private.workspace_memberships` | `member.activated`, `member.role_changed`, `member.suspended`, `member.reactivated` | Draft trigger producers; disposable PostgreSQL contract |
| Invitation data | Email, token, token digest excluded from feed | Schema exclusion assertion in G20 contract |
| Transaction semantics | Source write and event share transaction | Rollback and no-op assertions in G20 contract |

These producers are not installed in Supabase. The test proves behavior in an ephemeral PostgreSQL fixture, not the live project.

## 2. G21 read-only release preflight

SQL: `docs/sql/WORKSPACE-AUDIT-PRODUCER-PREFLIGHT-READONLY-G21.sql`

It inspects without changing schema or data:
- existence, RLS enabled/forced state and policies for the feed and membership sources;
- actual non-internal triggers and their attached function definitions;
- trigger function `SECURITY DEFINER`, owner and owner's `BYPASSRLS` attribute;
- function `proconfig` and fixed empty `search_path`;
- explicit function EXECUTE ACL entries, including PUBLIC;
- browser-role table privileges for SELECT/INSERT/UPDATE/DELETE;
- audit-feed columns and a flagged list of invitation/PII/credential-like columns;
- event constraints and expected G20 trigger presence.

**Interpretation:** missing relations/triggers are reported as missing, not treated as passing. Function ownership must be reviewed against the actual trusted migration role. Never weaken FORCE RLS to make a trigger pass. If an owner lacks the required bypass behavior, stop and redesign the append path rather than changing RLS to accommodate it.

## 3. Producer coverage matrix

| Domain | Source group | Candidate events | Current tenant evidence | Release gate |
|---|---|---|---|---|
| Security | Workspace memberships/invitations | invited, revoked, activated, role changed, suspended, reactivated | G20 producer draft; identity/lifecycle SQL still review-only | Apply only in isolated staging; verify function owner, ACL, RLS and immediate membership revocation |
| Operations | CRM accounts and contacts | created, updated | Existing creator/relationship audit; no live `workspace_id` | Tenant backfill with explicit mapping; composite FK; RLS and two-workspace isolation |
| Operations | Sales leads and opportunities | created, updated, status changed | Existing rows and relationships audited; no live `workspace_id` | Tenant-safe parent links; status allowlist; no deal notes/value unless separately approved |
| Operations | Tasks, activities, delivery projects | created, updated, status changed | Existing rows audited; no live `workspace_id` | Tenant mapping and composite FK; no descriptions or free-form notes |
| Operations | Touchpoints | created | Existing references resolve; no live `workspace_id` | Tenant mapping; prove contact/account references share workspace; omit contact details and content |
| Operations | Affiliate campaigns/content | created, updated, status changed | Partial tenant boundary drafts; legacy rows restricted | Complete source ownership and legacy mapping; redact destination URLs, tracking identifiers and private campaign details |
| Finance | Affiliate conversions | recorded, corrected/reversed | Tenant/event identity contract is draft; live conversion table lacks workspace ownership | Signed provider callback, durable idempotency, click-derived workspace, correction/reversal semantics |
| Finance | Commissions | status changed, approved/reversed | Live commission table lacks workspace and immutable terms version | Approved terms snapshot, tenant-safe conversion FK, immutable ledger and reconciliation tests |
| Finance | Payouts | status changed, reconciled | Live payout table lacks workspace; payout relationship must be revalidated | Workspace ownership, explicit conversion/commission reconciliation, no bank/tax/payment data |
| Finance | Expenses | status changed, approved/rejected | Live table lacks workspace ownership | Tenant ownership and finance RLS; amount/currency deltas only; no receipts or notes |
| Security | Trusted exports | data exported | No approved trusted export producer established | Server-side export job/RPC, actor authorization, request ID only, never include exported content |

## 4. Required tests for every new producer

1. **Ownership:** workspace is derived from the persisted source row, never accepted from a browser payload.
2. **Isolation:** a member of workspace A cannot cause an event to appear in workspace B; composite FK or equivalent invariant rejects cross-tenant links.
3. **RLS and roles:** owner/admin, manager, analyst, finance_viewer and operator receive only their documented event domains; suspended/invited users receive none.
4. **Revocation:** membership revocation/suspension takes effect on the next database read; UI filtering is not authorization.
5. **Redaction:** no email, phone, raw JSON, free-form notes, destination URL, raw callback, token, tax data or payment-instrument data.
6. **Transactionality:** failed source mutation rolls back the audit event; failed audit insert rolls back the source mutation.
7. **No-op behavior:** unchanged fields produce no event.
8. **Event taxonomy:** only fixed event names and domains are accepted; no client-supplied event type.
9. **Function hardening:** fixed empty `search_path`, schema-qualified references, minimal EXECUTE grants, trusted owner, verified FORCE RLS behavior.
10. **Concurrency:** concurrent updates do not create contradictory or duplicate events; ordering semantics are explicit.
11. **Retention:** retention/export policy is defined without silently deleting the authoritative platform audit ledger.
12. **Observability:** failures are detectable without logging secrets, PII or raw payloads.

## 5. Safe enablement order

1. Establish a viable isolated staging database. The current Supabase dev branch is failed and creating another branch is not approved under the free-resource constraint.
2. Apply workspace identity and membership lifecycle drafts only to that isolated staging database after independent review.
3. Run the G21 read-only preflight; inspect all catalog results, especially trigger owner/BYPASSRLS, ACLs, FORCE RLS and missing trigger inventory.
4. Run membership producer tests and role/cross-workspace/revocation tests against staging.
5. Add CRM/sales/operations producers only after their tenant columns, parent-child constraints and RLS are live and verified.
6. Add finance producers last, after conversion ingestion, immutable commission terms, ledger and reconciliation contracts are staged.
7. Enable the audit UI feature flag only after the feed table, policies, producers and browser tests are verified in staging.

## 6. Explicit non-actions

- No Production SQL, migration, DDL/DML, backfill, grant, trigger, secret or setting changed.
- No audit UI feature flag enabled.
- No Cloudflare Worker/Pages or Supabase Edge Function deployed.
- No paid resources or new Supabase branch created.
- PR #11 remains Draft and unmerged.

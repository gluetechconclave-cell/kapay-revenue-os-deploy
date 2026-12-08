# Affiliate campaign/content tenant ownership

**Status:** review-only design; no Production schema or RLS changes.

## Scope

This stage tenant-scopes only:
- `affiliate_campaigns` — workspace-owned operational campaign.
- `affiliate_content` — workspace-owned content record.

It deliberately does not migrate affiliate offers/programs/networks, applications, tracking links, click/conversion events, commissions, expenses, payouts or payout routes. Those require separate ownership contracts.

## Evidence from live schema (read-only)

- Campaigns: 5 rows; `created_by` populated on 0, `owner_id` populated on 0.
- Content: 5 rows; `created_by` populated on 0.
- Both tables have legacy `direction_id` and permissive direction-based RLS.
- Content has optional `campaign_id`; campaign has optional `offer_id`.
- Campaign → offer points to `affiliate_offers`, whose ownership remains unresolved.
- Campaign/content legacy records cannot be assigned to a workspace based on direction or creator.

## Proposed ownership contract

1. New campaigns must carry an active workspace_id and pass both workspace membership and existing direction authorization.
2. Content linked to a campaign inherits workspace_id and direction_id consistency from that campaign via a BEFORE trigger.
3. Content without campaign_id must provide workspace_id; the membership + direction RLS policies still gate it.
4. Composite FK `(workspace_id,campaign_id) → affiliate_campaigns(workspace_id,id)` prevents content from referencing another workspace's campaign.
5. Trigger function is private, SECURITY DEFINER with empty search_path, no browser EXECUTE. It only derives workspace/direction from the referenced campaign.
6. Existing rows with NULL workspace_id are denied by the restrictive tenant SELECT policy until explicit mapping. No automatic backfill.
7. Legacy direction policies remain permissive and intersect with the new restrictive policies; neither policy layer can bypass the other.
8. `offer_id` remains a legacy direction-scoped relationship for now. Do not treat affiliate_offers as a shared/global catalogue.

## Role policy

- SELECT: active workspace members.
- INSERT/UPDATE/DELETE: owner, admin, manager, operator through the existing `private.can_write_workspace`.
- Analyst and finance_viewer: read-only.
- Suspended/invited members: no access.
- Existing direction authorization is an additional required condition.

## Cutover gates

- [ ] Explicitly map all 5 legacy campaign and 5 legacy content rows after owner review.
- [ ] Resolve any campaign/content direction mismatch and orphan relation.
- [ ] Apply drafts only in disposable/staging first.
- [ ] Pass two-workspace RLS + trigger integration tests.
- [ ] Validate composite FK, set workspace_id NOT NULL, validate constraints.
- [ ] Confirm UI writes always include workspace scope or link to a campaign.
- [ ] Separate catalogue ownership before migrating offer_id.
- [ ] Request explicit Production approval; no automatic merge or deployment.

## Files

- `docs/sql/AFFILIATE-CAMPAIGN-CONTENT-TENANT-DRAFT.sql`
- `docs/sql/AFFILIATE-CAMPAIGN-CONTENT-PREFLIGHT-READONLY.sql`
- `tests/affiliate-campaign-content-tenant-contract.sql`


## Verification checkpoint

- `tests/affiliate-campaign-content-tenant-contract.sql` passed in isolated PostgreSQL 17 CI on PR run 47831364139.
- The first run correctly surfaced a fixture gap: the analyst had no legacy direction membership, so the existing direction SELECT policy denied rows before the workspace policy was evaluated. The fixture now grants direction read-only access, preserving the intended test of the workspace role boundary.
- React quality run 47831364115: TypeScript, ESLint, unit tests and production build completed successfully; browser stage was still running at last poll.
- Browser/read-only smoke run 47831364307 passed.
- App fail-closed allowlist: only `affiliate_campaigns` and `affiliate_content` are treated as workspace-scoped. Applications, offers, networks, programs and tracking links are blocked in workspace mode until their separate ownership contracts are complete.

# G50 — financial contour and monetization ownership readiness

**Status:** read-only hosted schema audit plus release-boundary record. No financial data was read or modified.
**Branch:** `feature/tenant-data-mapping`
**Decision:** NO-GO for workspace finance activation, commission finalization, or payout execution.

## Hosted project

- Supabase project: `oliyosohbvroweyywzhf`
- Status: `ACTIVE_HEALTHY`
- PostgreSQL: 17.12, region `ap-southeast-1`

## Read-only schema findings

Fifteen monetization/finance tables were inventoried by metadata only:

- Affiliate catalogue and enrollment: advertisers, applications, networks, programs, offers.
- Marketing operations: campaigns, content, tracking links.
- Event attribution: clicks and conversions.
- Financial ledger/operations: commissions, expenses, payout routes, payouts.
- Personal payout profile: `user_affiliate_payout_profiles`.

All 15 tables have RLS enabled, but FORCE RLS is off. All 15 are direction-scoped and none has a `workspace_id` column. The live policies for the direction-scoped affiliate tables use `has_direction_access(direction_id)` for reads and `can_edit_direction(direction_id)` for writes; this is not workspace isolation.

The personal payout profile is structurally different: it has `user_id`, no `workspace_id`, and an owner-only policy requiring `auth.uid() = user_id`. Its linked financial instrument is also checked against the same user. This ownership boundary must remain user-scoped and must not be converted to shared workspace data.

## Finance-specific blockers

1. Commissions, payouts, expenses, conversions and payout routes have no workspace ownership key.
2. Direction-level write policies are not a substitute for workspace role authorization or maker-checker approval.
3. The G40/G41/G42 commission-terms work is a review/contract model, not an installed migration. G42 approval/revocation RPCs and immutable calculation snapshots have only isolated PostgreSQL behavioral coverage.
4. Provider click/postback drafts and affiliate enrollment drafts remain unmerged and not deployed. Provider activation, live callbacks, payout credentials and settlement operations are not authorized by this audit.
5. The existing UI must continue to hide finance/commission/payout access in tenant mode until every relevant table and relationship has verified ownership and server-enforced policies.
6. Finance viewer must receive only the explicitly approved aggregate summary; never raw payout instruments, personal tax/payment data, or direct ledger mutation.

## Required future model

- Keep personal payout/tax/payment instruments owned by the individual user.
- Define workspace ownership for business affiliate catalogue, campaigns, click/conversion attribution and finance ledger rows only after explicit legacy mapping and product-owner sign-off.
- Use composite workspace foreign keys across conversion → click/campaign/offer, commission → conversion/terms version, payout → commissions, and expenses → campaign/program as applicable.
- Make provider events server-ingested and idempotent; no browser write access to clicks, conversions, commissions or payouts.
- Keep commission terms immutable after approval, require independent owner/admin maker-checker approval, append-only revocation, and immutable calculation snapshots.
- Keep payout execution behind separate authorization and a human-approved settlement gate.

## Safe next steps

1. Keep tenant finance panels disabled and all providers disabled.
2. Complete explicit ownership/rights mapping for the 14 direction-scoped business tables; do not infer workspace ownership from `created_by`, direction membership, or a current global administrator.
3. Validate the G42 model against a disposable Supabase-compatible staging project, including actual Auth JWT, PostgREST, grants, FORCE RLS, two independent approvers, approval race and snapshot immutability.
4. Validate conversion/commission/payout relationships and reconciliation against synthetic, non-payable fixtures.
5. Verify personal payout profiles remain inaccessible to other workspace members.
6. Only after staging gates pass, request separate approval for Production migration, provider activation, secrets, webhooks, or payout operations.

## Change log

- Documentation-only G50 audit record.
- No live DDL/DML, backfill, financial ledger writes, payout execution, provider credentials, secrets, Auth settings, Cloudflare changes, Production deployment, or paid resources were used.

# Affiliate postback — atomic ingestion contract

**Status: review-only SQL and isolated PostgreSQL tests. Not deployed.**

## Transaction boundary

One trusted server-side call processes one verified provider event:

1. Check a server-controlled provider allowlist.
2. Insert a receipt uniquely keyed by provider and provider event ID; persist only SHA-256 of the exact raw body.
3. Same event ID and digest returns duplicate; same ID with a different digest returns conflict without overwriting.
4. Resolve click_ref and derive workspace, direction, campaign and offer from the click/campaign/offer relationship.
5. Create a conversion or verify its immutable identity.
6. Enforce monotonic transitions: pending → approved/rejected/refunded; approved → refunded; rejected/refunded terminal.
7. Create/update the linked commission in the same transaction; tenant, amount and currency are immutable.
8. Mark receipt processed. Any exception rolls back all writes.

## Security

- SECURITY INVOKER, private schema, fixed search_path.
- EXECUTE revoked from PUBLIC, anon and authenticated; only service_role receives execute.
- Receipt and allowlist tables have RLS enabled and FORCE RLS; no browser policies or grants.
- Provider allowlist entries are disabled by default.
- No workspace, direction, campaign, offer or financial identity is trusted from the webhook payload.
- No raw payload, IP address, notes or PII is stored in the receipt ledger.

## Release blockers

1. Live project currently lacks workspace_id on affiliate clicks, conversions and commissions. Preflight intentionally fails until the workspace-aware schema is staged.
2. Live affiliate_clicks still lacks tracking_link_id; click-ingestion schema and this contract must be reconciled in staging.
3. The RPC assumes the Edge Function already verified the provider signature and normalized the event. It does not verify HMAC.
4. Rewardful's reviewed signature contract does not include a signed timestamp; replay protection relies on stable provider event IDs and durable uniqueness.
5. click_ref must remain globally unique: partner callbacks do not carry trusted workspace context. The tracking-event draft now preflights this invariant and must not replace it with workspace-only uniqueness.
6. service_role is privileged and must never reach the browser.
7. Provider identity must be selected by a server-side adapter, not caller-controlled source.
8. Staging migration, tenant-safe constraints, database advisors, real provider test delivery and explicit owner approval remain mandatory.

## Isolated tests

The PostgreSQL contract covers first delivery, exact duplicate, changed-payload conflict, valid lifecycle update, invalid backward transition, cross-workspace attribution, test-click rejection, rollback after simulated commission failure, disabled provider and browser privilege denial.

## Not done

No live SQL, migration, DDL/DML, backfill, secret read/rotation, Edge Function deployment, provider activation, webhook subscription, Cloudflare route or paid service.

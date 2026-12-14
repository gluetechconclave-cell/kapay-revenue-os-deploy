# CRM account-notes UI containment — 2026-12-09

## Finding
The account directory React hook previously selected `accounts.notes`, and the company form rendered and wrote that field. The Production table still has a broad authenticated SELECT policy, so row-level tenant scoping alone cannot protect a sensitive free-text column from roles that can read the account row.

The protected `account_private_notes` table exists only as a review draft and ephemeral PostgreSQL contract. It is not present in Production. The legacy `accounts.notes` source column is intentionally preserved by the draft backfill and must not be assumed protected.

## Change made on PR #21
- `react-app/src/features/accounts/useAccounts.ts`: removed `notes` from the account summary/input types and from the PostgREST SELECT projection.
- `react-app/src/features/accounts/AccountsPanel.tsx`: removed the account notes editor and stopped submitting notes through the general account table.
- `react-app/src/features/accounts/AccountsPanel.test.tsx`: added a regression assertion that a supplied legacy note string is not rendered and no notes field appears in the general account form.

This is application-layer containment only. It reduces accidental UI exposure and normal application data transfer; it does not replace database authorization. Direct API clients and other consumers may still read `accounts.notes` under current Production policies.

## Required before re-enabling account notes
1. Verify the private-notes draft against the exact staged workspace schema and membership role model.
2. Complete isolated PostgreSQL and isolated Supabase Preview tests with separate authenticated identities.
3. Inventory all SQL/API/view/RPC/export/report consumers of `accounts.notes`.
4. Back up and checksum source values; run the non-destructive backfill; verify exact row counts, workspace matches and content equality.
5. Only in a separate approved cutover, clear legacy notes after verified backfill and explicit rollback planning. Do not drop the old column until all consumers and restoration paths are proven.
6. Build a dedicated private-notes UI path that calls the protected relation only for authorized roles.

## Release status
Production unchanged. CRM multi-user release remains NO-GO while broad Production CRM policies and the legacy `accounts.notes` column remain. No migration, backfill, data clearing, grant, RLS, Auth or deployment operation was performed.

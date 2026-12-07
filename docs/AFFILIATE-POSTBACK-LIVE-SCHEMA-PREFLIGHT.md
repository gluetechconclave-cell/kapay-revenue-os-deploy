# Affiliate postback — live schema preflight

**Status: read-only catalog inspection. No rows, secrets or financial values were read. No schema was changed.**

Project: `oliyosohbvroweyywzhf`  
Inspection scope: column metadata, constraints and index definitions for `affiliate_clicks`, `affiliate_conversions`, `affiliate_commissions` and `affiliate_payouts`.

## Confirmed schema facts

### affiliate_clicks
- Required: `id`, `direction_id`, `click_ref`, `clicked_at`, `is_test`, `created_at`.
- Optional: campaign/offer, UTM fields, country/device, landing path and referrer host.
- Unique key: `click_ref`.
- No `workspace_id` and no `tracking_link_id` in the live catalog inspected.
- Existing FKs point to direction, campaign and offer. Campaign/offer deletion sets those references to NULL.

### affiliate_conversions
- Required: `id`, `direction_id`, `conversion_type`, `occurred_at`, `status`, `created_at`.
- Optional: campaign/offer/click, external conversion ID, amount, currency, source and notes.
- Unique indexes currently include `(source, external_conversion_id)` and `(offer_id, external_conversion_id)`.
- `click_id` is nullable and its FK uses ON DELETE SET NULL.
- No `workspace_id`, durable provider delivery ID, signature verification result or provider receipt ledger is present in the inspected table.

### affiliate_commissions
- Required: `id`, `direction_id`, `amount`, `currency`, `status`, timestamps.
- Optional: conversion, offer, expected payout, paid date, external reference, notes and payout.
- Unique index exists on `conversion_id`.
- Amount must be nonnegative; statuses are pending, approved, rejected, paid and reversed.
- `conversion_id` is nullable and its FK uses ON DELETE SET NULL.
- No `workspace_id` or provider receipt identifier is present.

### affiliate_payouts
- Required: id, direction, amount, currency, status and timestamps.
- Optional: network, payout reference, payment method, dates, notes and creator.
- Statuses: pending, processing, paid, failed and cancelled.
- No `workspace_id` or postback receipt linkage is present.

## Consequences for the secure write path

1. Existing uniqueness on conversion fields is useful but is not a substitute for a provider delivery receipt. The server must assign the provider namespace; a caller must never choose `source`.
2. The current click table cannot prove which tracking-link record created a click. The proposed click-ingestion branch expects `tracking_link_id`; its schema draft must be reconciled before the new click handler can be deployed.
3. Current nullable click/conversion/commission foreign keys and ON DELETE SET NULL semantics can erase attribution links. A tenant migration should review deletion semantics and composite same-workspace constraints before accepting financial events.
4. A durable provider event ledger should be unique on a server-derived key such as (provider_id, provider_event_id), store a payload digest and verification metadata, and be written in the same transaction as conversion and commission changes.
5. Atomicity requires one database transaction or one carefully permissioned RPC. Two separate PostgREST requests can leave a conversion committed while its commission fails.
6. Workspace IDs must be derived from the verified click and campaign chain, not from the webhook payload or the existing direction ID alone.

## Next isolated implementation step

- Reconcile the click-ingestion draft with the live click schema, especially `tracking_link_id`.
- Design an additive provider-receipt ledger and a single transactional RPC against the final workspace-aware schema.
- Add isolated PostgreSQL contract tests for duplicate delivery, conflicting duplicate payload, replay, cross-workspace click, invalid status transition and rollback after simulated commission failure.
- Keep all drafts outside production migrations until explicit rollout approval.

## Explicitly not done

No data rows were queried, no PII or secret values were read, no DDL/DML/migrations/indexes/policies were changed, and no live endpoint was modified.

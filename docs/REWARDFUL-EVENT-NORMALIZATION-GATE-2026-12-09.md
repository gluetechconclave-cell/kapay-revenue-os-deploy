# Rewardful event type ↔ normalized operation gate — 2026-12-09

Status: design/contract gate, intentionally fail-closed. This document is not a provider mapping approval and does not alter the SQL RPC.

## Why a strict gate is required

The current draft `private.ingest_rewardful_event_v1` validates only the KAPAY-normalized `kind` value. It does not prove that `p_event_type` and that normalized operation describe the same provider fact. A trusted service-role caller could therefore submit an event label that disagrees with the operation. The edge adapter must not be the only enforcement point.

The current test fixtures also use synthetic labels such as `normalized.sale.created` and `normalized.commission.adjusted`. These are test vocabulary, not Rewardful's documented webhook event names. They must not be mistaken for provider payload evidence.

## Provider event inventory and current disposition

| Rewardful event type | Intended KAPAY operation | Current gate | Reason |
|---|---|---|---|
| `sale.created` | Immutable sale + related commission facts | BLOCKED pending merchant sample | Need exact webhook object nesting, referral ID, amount/currency fields and commission relationship |
| `sale.updated` | Sale lifecycle reconciliation | BLOCKED | Requires confirmed authoritative object `updated_at` and state semantics |
| `sale.refunded` | Append-only sale refund adjustment(s) | BLOCKED / QUARANTINE | Aggregate refund amount does not establish per-refund delta or stable refund ID |
| `sale.deleted` | Sale tombstone | BLOCKED | Need actual object shape and terminal/deletion semantics |
| `commission.created` | Immutable commission basis linked to sale | BLOCKED | Need standalone event object and authoritative parent sale identity |
| `commission.updated` | Commission lifecycle reconciliation | BLOCKED | Need actual event sample and transition semantics |
| `commission.paid` | Provider commission state = paid + `paid_at` | BLOCKED | Public field docs support state/paid_at, but exact event object and timestamp presence need sample |
| `commission.voided` | Provider commission state = voided | BLOCKED | Need exact event object and void timestamp semantics |
| `commission.deleted` | Commission tombstone | BLOCKED | Need actual object shape and terminal/deletion semantics |

## Current allowlist

**No Rewardful event type is approved for Production ingestion yet.**

This is deliberate. Public event names and object references are not sufficient to approve the exact normalization and financial effects. The adapter must reject or durably quarantine every event until its row in the matrix has been approved with redacted merchant deliveries and tests.

The KAPAY normalized `kind` values (`sale`, `sale_adjustment`, `commission_adjustment`) are internal implementation vocabulary. They are not aliases for Rewardful event types.

## SQL boundary requirements before enabling any row

1. Add an explicit SQL `CASE`/mapping table for `p_event_type` → allowed normalized `kind` and operation.
2. Reject mismatched pairs before inserting a receipt or touching business rows.
3. Keep unsupported-but-authentic provider event types distinguishable from malformed/mismatched input: persist a durable quarantine receipt only when the envelope and digest are valid, without any business mutation.
4. Never map `sale.refunded` to an adjustment until refund delta/identity/correction semantics are evidenced.
5. Route lifecycle event types through lifecycle reconciliation inside the same transaction as receipt ingestion; do not call a second HTTP RPC.
6. Keep provider Commission state validation to the documented allowlist `pending`, `due`, `paid`, `voided`. Do not invent a Sale state allowlist.
7. Add a table-driven negative test for every event type × normalized kind mismatch, plus one positive test per approved mapping.
8. The SQL contract must verify that rejected/quarantined events create no sale, commission, or adjustment rows and cannot mutate lifecycle fields.

## Required merchant evidence bundle

Ask the merchant to export redacted test deliveries for every event type listed above. Preserve:
- top-level `object`, `event`, and `request` structure;
- `event.id`, `event.type`, `event.created_at`, `event.api_version`, `request.id`;
- business object IDs and nested parent-child IDs;
- all amount values, currency codes, state fields, and timestamps;
- refund identifiers, amounts, and ordering for multiple partial refunds and corrections.

Remove names, email addresses, physical addresses, payment method details, secrets, authorization headers, and `X-Rewardful-Signature`. Do not redact or replace the identifiers and numeric/timestamp fields needed to test idempotency and reconciliation.

## Release decision

NO-GO for live Rewardful onboarding, automatic refund posting, and Production lifecycle mutation. Continue only with disposable PostgreSQL contracts and documentation until merchant evidence and migration provenance are available.

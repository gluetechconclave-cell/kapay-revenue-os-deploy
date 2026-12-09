# Rewardful provider lifecycle reconciliation contract — 2026-12-09

## Status and boundary

Design contract only. This is not a migration, implementation, or authorization to change Supabase. It is intended to guide the next disposable-PostgreSQL implementation and tests. The current `private.ingest_rewardful_event_v1` remains insert-or-identity-check for sale objects; do not route `sale.updated`, `sale.deleted`, `commission.updated`, `commission.paid`, or `commission.voided` into it as if lifecycle reconciliation were supported.

## 1. Immutable facts vs mutable provider state

The following are immutable after first accepted provider object identity:
- sale: provider ID, provider sale ID, referral attribution, click/workspace/direction lineage, amount_minor, currency, minor_unit_scale, occurred_at (unless provider contract explicitly establishes correction semantics);
- commission: provider ID, provider commission ID, parent sale, amount_minor, currency, minor_unit_scale.

A mismatch in any immutable field is quarantined as an identity/basis conflict. It is never repaired by overwriting the original row. Corrections to financial amounts require separately identified append-only adjustment records and an explicit reconciliation rule.

Provider lifecycle fields are mutable only through a guarded reconciliation operation:
- sale: provider_state, provider_deleted, provider_updated_at;
- commission: provider_state, provider_deleted, paid_at, provider_updated_at.

Provider lifecycle state is not KAPAY's internal approval, payable eligibility, payout instruction, or payout completion. In particular, provider `paid` must never set internal `payable_eligible` or authorize a KAPAY payout.

## 2. Ordering and stale-event protection

The existing schema stores `provider_updated_at` but does not persist an event-order watermark. Before implementation, add reviewed draft fields for the accepted provider event watermark, at minimum:
- `provider_event_created_at timestamptz`;
- `provider_event_id text`.

Compare incoming lifecycle candidates lexicographically by the tuple:

`(object.provider_updated_at, event.created_at, event.id)`

Rules:
1. An incoming non-null object `updated_at` greater than stored `provider_updated_at` may advance provider state.
2. A lower object `updated_at` is stale: retain current lifecycle state and watermark. The receipt is still durably processed with outcome `stale_ignored`.
3. If object `updated_at` is equal, compare the provider envelope `event.created_at`. A later event timestamp wins.
4. If both timestamps are equal, compare the opaque provider event ID by bytewise/C collation order. This is only a deterministic convergence tie-breaker, not a claim that lexical IDs represent provider chronology.
5. If timestamps are missing, do not infer chronology from local receipt time. Quarantine lifecycle mutation for manual reconciliation, while retaining the durable receipt.
6. If the full tuple is equal but normalized lifecycle values differ, quarantine as a same-watermark semantic conflict. If values are identical, treat as idempotent no-op.
7. A stale event must never clear a deletion tombstone or revert paid/voided state established by a newer accepted event.

The adapter must preserve the provider envelope's `event.created_at` and the object's `updated_at` separately. Local `received_at` is diagnostic only and is not an ordering input.

## 3. Deletion tombstones

Deletion is monotonic unless the provider's documented contract explicitly defines restoration:
- `provider_deleted=true` is set only by an accepted newer delete event;
- ordinary updates cannot change true back to false;
- a restore/un-delete transition requires a separately reviewed explicit event mapping and tests;
- deletion does not physically delete ledger rows, adjustments, receipts, or attribution lineage.

## 4. Commission state and paid_at

Normalize only documented provider states. Rewardful commission object documentation currently identifies states such as pending, due, paid, and voided; map exact values and timestamps from the verified object, not guessed event names.

- accepted `paid` state requires a valid provider `paid_at` timestamp if the provider object contract requires it;
- accepted `voided` state remains provider state only and does not erase commission identity or adjustments;
- transitions may move in either direction only if a newer authoritative provider object explicitly reports the new state; do not impose an assumed state rank without provider documentation;
- never derive `paid_at` from webhook receipt time;
- never change KAPAY internal payout fields in this provider ingestion RPC.

## 5. Event-to-kind contract

The current RPC accepts normalized kinds `sale`, `sale_adjustment`, and `commission_adjustment`, but does not itself enforce a strict event-type ↔ kind matrix. The adapter and RPC must jointly enforce exact allowlisted pairs.

Candidate event catalog names from Rewardful documentation (verify exact payloads before enabling):
- `sale.created`, `sale.updated`, `sale.deleted`;
- `commission.created`, `commission.updated`, `commission.paid`, `commission.voided`, `commission.deleted`;
- `sale.refunded`.

Do not assume every catalog event carries a full object snapshot. Unknown events, unsupported lifecycle event types, and mismatched kind/type pairs must be rejected before business writes. A valid but not-yet-supported event may be durably quarantined only under an explicit adapter policy; it must not silently become a successful no-op.

## 6. Refund semantics remain a separate gate

Do not map `sale.refunded` to an append-only adjustment until a redacted real merchant delivery confirms:
- whether refund amount is cumulative snapshot or per-refund delta;
- whether a stable refund object ID exists and its scope;
- how partial, multiple, reversed, and corrected refunds are represented;
- whether refund amount is expressed in the sale currency and minor-unit scale.

If only a cumulative snapshot is available, a future reconciler must compare it against the already recorded total while holding the sale parent lock and append only a proven positive delta with a deterministic, replay-safe identity. Never create an adjustment keyed only by webhook event ID if distinct events can describe the same refund object. Never treat a cumulative total as a new additive refund.

## 7. Required isolated tests

Before enabling lifecycle events, test the actual RPC using independent PostgreSQL sessions:
1. Newer sale update advances lifecycle state and watermark, while immutable sale basis remains unchanged.
2. Older sale update is acknowledged as stale_ignored and changes no provider state.
3. Equal object timestamp + later event.created_at advances; earlier event.created_at is stale.
4. Equal timestamps + deterministic event-ID tie-breaker converge to the same final row regardless of delivery order.
5. Exact same watermark and same lifecycle values is idempotent.
6. Exact same watermark and conflicting values is quarantined; no state overwrite.
7. Sale deletion creates a tombstone; older update cannot clear it.
8. Commission paid updates provider state/paid_at only; KAPAY payable_eligible remains unchanged.
9. Commission voided/deleted update cannot mutate financial basis or erase adjustment history.
10. Concurrent newer and older events serialize on the same provider object row; final state is the maximal accepted watermark.
11. Immutable amount/currency/scale/parent/attribution mismatch is quarantined.
12. Missing provider timestamps cannot be ordered using local receipt time.

Tests must run against the same function definition and schema as the target branch, on disposable PostgreSQL 17. They must not connect to the Supabase Production project.

## 8. Evidence still required

Request redacted Rewardful merchant test deliveries for:
- `sale.created`, `sale.updated`, `sale.deleted`;
- `sale.refunded` including partial and repeated refund;
- `commission.created`, `commission.updated`, `commission.paid`, `commission.voided`, `commission.deleted`.

Keep IDs, object nesting, amounts, currencies, timestamps, and event envelope structure intact; redact names, email, address, customer metadata, API keys, signatures, and other PII/secrets. Without these samples, event-specific normalization remains unverified.

## Release gate

Rewardful adapter and Production cutover remain NO-GO until event payload semantics are evidenced, lifecycle ordering is implemented and race-tested, migration provenance is restored, workspace-aware schema is validated in isolated staging, and the user explicitly approves any Production action.

# Rewardful RPC lifecycle and concurrency review — 2026-12-09

## Scope

Read-only review of the Rewardful normalized ingestion RPC, target ledger DDL, integrity triggers, existing adjustment-race harness, and CI workflow on PR #21. This document records design findings; it does not authorize deployment or migration.

## Identity and concurrency coverage added

Added `tests/rewardful-ledger-identity-concurrency.py` and wired it into `.github/workflows/affiliate-postback-atomic-contract.yml`. It uses independent PostgreSQL sessions and the disposable fixture created by `tests/rewardful-ledger-concurrency-setup.sql`.

The new race cases exercise the actual `private.ingest_rewardful_event_v1` RPC:

1. Two distinct event IDs for the same provider sale ID and commission ID: both events should process, while only one sale and one commission row exist.
2. Two distinct event IDs for the same provider adjustment ID and identical financial content: both receipts should process, but only one adjustment row may exist.
3. Same event ID and same SHA-256 digest concurrently: exactly one processing result and one duplicate result.
4. Same event ID with different digests concurrently: exactly one processing result and one conflict result, with one durable conflict row.

The test script was added to the existing disposable PostgreSQL 17 workflow. The workflow's existing path filter `tests/rewardful-ledger-concurrency-*` includes the new file.

These are source-level test additions only. They have not yet been executed by GitHub Actions against the current PR head.

## RPC review findings

### Safe behavior observed

- SHA-256 input is required to be exactly 32 bytes.
- Receipt uniqueness is scoped to provider + event ID.
- Matching digest redelivery returns duplicate.
- Different digest for the same event ID is recorded in the conflict ledger.
- Sale and commission financial bases are checked for immutability on duplicate provider object identity.
- Referral attribution is resolved from a verified server-side mapping; tenant IDs and click IDs are not accepted in the normalized payload.
- Adjustment processing locks its parent sale/commission row before insertion, matching the trigger lock mode and avoiding lock upgrades.
- Sale and commission adjustment identities are unique by provider + adjustment ID.
- Exceptions abort the transaction, preventing a partially committed sale/commission/receipt unit.

### Lifecycle gap — not release-ready

The RPC currently handles `kind='sale'` as an insert-or-identity-check operation. When a provider sale already exists, it validates the immutable financial basis but does not apply a newer provider lifecycle state or compare `provider_updated_at`. Similarly, an existing commission is checked for sale/financial identity, but its lifecycle fields (`provider_state`, `provider_deleted`, `paid_at`, `provider_updated_at`) are not reconciled.

Consequences:
- `sale.updated` and `commission.updated` cannot yet be considered fully supported.
- Event ordering and stale-update monotonicity are not implemented.
- A late-arriving older event must not overwrite a newer provider state; no such guarded update currently exists.
- Provider status must remain distinct from KAPAY internal payable/approval state. In particular, a provider's `paid` state must not by itself authorize internal payout.

Do not map provider `updated` events to this RPC until lifecycle semantics are explicitly designed and covered by tests.

### Refund and adjustment mapping remains blocked

The provider's `sale.refunded` event payload semantics are not confirmed from a real merchant delivery. The current RPC expects a normalized, uniquely identified adjustment amount; it must not be fed a cumulative refund snapshot as a new adjustment without a stable provider refund identity and delta/reconciliation rule.

## Next implementation gate

Before writing the Deno webhook adapter:

1. Confirm Rewardful sale and refund payload shape with redacted merchant test deliveries.
2. Define an explicit event-to-normalized-kind allowlist and reject unsupported or mismatched event/kind pairs.
3. Add provider lifecycle reconciliation with monotonic `provider_updated_at` handling and an explicit tie-breaker for equal timestamps.
4. Keep provider lifecycle fields separate from KAPAY payable approval and payout states.
5. Add tests for newer update, stale update, equal timestamp conflict, deleted tombstone, and paid/voided state transitions.
6. Run all Rewardful SQL and independent-session tests on the exact PR head in isolated PostgreSQL 17.

## CI and release status

- PR #21 remains Draft and unmerged.
- GitHub Actions has not yet published a run for the current connector-created commit sequence. A rerun of an older failed job would test the older SHA and is not evidence for these changes.
- No Supabase SQL, migration, Auth/RLS change, Production data write, Cloudflare deployment, Worker route, binding, secret, or DNS change was performed.
- Rewardful Production cutover remains NO-GO pending migration provenance recovery, isolated tenant-aware schema validation, merchant payload confirmation, lifecycle/reconciliation tests, and explicit Production approval.


## Follow-up — current CI evidence and lifecycle contract (2026-12-09)

The identity/concurrency test file described above has now run on PR #21 HEAD `14a20b3f6c8df6b45466a92d00d27a718f124b67`. GitHub Actions run `48219022674`, job `148014149178`, completed successfully; specifically, step `Run Rewardful identity and idempotency races` completed successfully. The following PR checks also completed successfully on that head: catalogue ownership (`48219022697`), tenant RLS (`48219022671`), React quality (`48219022676`), and browser/endpoint smoke (`48219022669`). This corrects the earlier status note above, which was written before the runs finished.

A separate design-only contract was added at `docs/REWARDFUL-PROVIDER-LIFECYCLE-RECONCILIATION-CONTRACT-2026-12-09.md` (commit `ba72f7b05057398a893cd28bd9140762f134de4a`). It defines immutable financial facts, provider lifecycle watermark ordering, stale-event handling, deletion tombstones, paid/voided separation from KAPAY payout authorization, and required independent-session tests. It deliberately does not alter the current RPC or claim lifecycle support.

The lifecycle implementation remains blocked on redacted merchant test deliveries and review of exact event/object timestamp semantics. No migration, Production SQL, webhook adapter, or deployment was performed.


## Follow-up — lifecycle RPC draft and contract tests (2026-12-09)

Added `docs/sql/REWARDFUL-PROVIDER-LIFECYCLE-RECONCILIATION-DRAFT.sql`. It adds provider event watermark columns to the target ledger and a service-role-only, row-locking reconciliation RPC. Its comparison order is provider object update timestamp, envelope event creation timestamp, then bytewise event ID. It returns explicit outcomes for stale updates, equal-watermark semantic conflicts, missing objects, and attempts to clear a deletion tombstone. Commission `paid` requires provider `paid_at`; the function does not alter KAPAY `payable_eligible`.

Extended `tests/rewardful-ledger-target-contract.sql` with newer/stale/equal-watermark/tombstone/commission-paid assertions, and extended `tests/rewardful-ledger-identity-concurrency.py` with a two-session stale-vs-newer lifecycle race. The disposable concurrency setup loads the lifecycle draft. The CI workflow path filter now includes the lifecycle SQL and identity race test.

Important: this is still a draft and is not wired into `ingest_rewardful_event_v1`; the future adapter must call receipt ingestion and lifecycle reconciliation in the same database transaction. No merchant payload assumptions are enabled. GitHub Actions has not yet published a run for the new connector-created head, so these new tests are pending execution; the earlier success applies only to the prior head and test set.

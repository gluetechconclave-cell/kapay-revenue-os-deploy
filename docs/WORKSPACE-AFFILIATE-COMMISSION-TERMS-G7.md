# G7 — tenant-safe conversion finalization and commission terms

**Status: architecture and test contract only. Not a migration. Not applied to Supabase.**

## Live schema facts

Read-only Supabase catalog inspection on 2026-12-08 confirms:
- `affiliate_conversions` currently contains direction/campaign/offer/click IDs, external_conversion_id, conversion_type, occurred_at, amount, currency, status, source, notes and timestamps. It has no `workspace_id`, provider key, provider event ID, or click/workspace composite ownership key.
- Its current uniqueness is `(offer_id, external_conversion_id)`, which is not a provider-scoped tenant identity.
- `affiliate_commissions` currently contains direction/conversion/offer IDs, amount, currency, status, payout dates, external reference, notes and timestamps. It has no `workspace_id` or commission-terms version reference.
- `affiliate_programs` and `affiliate_offers` have mutable commission_type/value/currency fields and descriptive payout_terms. They are not immutable effective-dated terms snapshots.
- The G5/G6 inbox and worker SQL remain drafts; no live inbox table exists.

## Financial invariant

A callback amount is provider evidence, not a payable amount. A payable commission must be calculated from an approved terms version and an explicitly defined basis. Never silently fall back to mutable current offer/program values.

## Proposed data model

### `affiliate_commission_terms_versions`
Immutable version rows scoped to a workspace and program/offer:
- identity: `id`, `workspace_id`, `program_id`, optional `offer_id`, `version_no`;
- lifecycle: `status` (`draft`, `approved`, `superseded`, `revoked`), `effective_from`, `effective_to`, `approved_by`, `approved_at`, `created_at`;
- formula: `commission_type` (`fixed`, `percentage`), `commission_value`, `currency`, `basis` (`sale_amount`, `qualified_event`), `rounding_mode` (`half_up`), `precision` (currency minor units);
- controls: `minimum_basis_amount`, `maximum_commission_amount`, `allow_reversals`, `terms_source_url`, `evidence_digest`, `notes`.

Constraints:
- unique `(workspace_id, program_id, offer_id, version_no)` with a deliberate null-offer uniqueness strategy (separate partial indexes or normalized scope key);
- composite FK to workspace-owned program/offer;
- positive/non-negative value constraints by commission type;
- `effective_to > effective_from` when non-null;
- only approved versions are eligible for calculation;
- no overlapping approved effective intervals for the same workspace/program/offer scope;
- approved rows immutable; corrections create a new version, never UPDATE formula fields;
- no currency conversion or cross-currency aggregation in the commission engine.

### Conversion identity and ownership
- Add `workspace_id`, `provider_key`, `provider_event_id`, `click_ref`, `terms_version_id`, `basis_amount`, `basis_currency`, `calculated_commission_amount`, `calculated_commission_currency`, `calculation_version`, `finalized_at`.
- Workspace is derived from the stored inbox/click relationship, never from callback JSON.
- Unique provider event identity is provider-scoped and tenant-safe; preserve provider-native identity and a digest of the exact signed raw body.
- Composite FK `(workspace_id, click_id)` must reference `affiliate_clicks(workspace_id,id)`.
- Composite FK `(workspace_id, terms_version_id)` must reference the same workspace's approved terms version.
- Existing legacy conversions require explicit mapping; no email/user metadata inference and no guessing from direction.
- Existing `(offer_id, external_conversion_id)` uniqueness must be reviewed and migrated without weakening existing duplicate protection.

### Commission ledger and audit
- Commission row stores `workspace_id`, conversion, terms version, formula/basis, amount, currency, calculation version and immutable calculation evidence.
- Commission amount is generated server-side only. Callback-supplied commission is never trusted.
- Conversion state and commission lifecycle changes append an audit event; no destructive overwrite of financial history.
- Reversals are compensating entries, not mutation/deletion of a paid commission.
- Payout linkage remains separate and guarded by finance role; callback processor cannot initiate payout.

## Formula contract (v1)

For a percentage term:
`commission = round(basis_amount × commission_value / 100, precision, half_up)`

For a fixed term:
`commission = round(commission_value, precision, half_up)`

Then apply approved minimum/maximum commission limits. Basis must be non-negative, currency must match the approved terms currency, and the event must be within the effective interval. A fixed `qualified_event` commission does not require a sale amount; a `sale_amount` percentage does. If any required field or approved version is absent, quarantine for review rather than guessing.

## Atomic finalization transaction

1. Lock inbox event and verify `state='processing'`, current lease token and unexpired lease.
2. Resolve workspace/click from stored inbox relationship; never accept tenant identity from the provider payload.
3. Validate provider adapter output and provider event uniqueness.
4. Resolve exactly one approved effective terms version using event occurred_at.
5. Validate basis and currency; calculate commission server-side with a versioned deterministic calculator.
6. Insert conversion with tenant-safe keys and unique provider event identity. A same-event duplicate returns the existing outcome; a conflicting digest/attribution is quarantined.
7. Insert commission ledger row with immutable formula evidence.
8. Append conversion/commission audit events.
9. Mark inbox processed, clear lease and set processed_at.
10. Commit once. Any failure rolls back conversion, commission, audit and inbox finalization together.

No external HTTP calls inside the transaction. No payout or money movement in this processor.

## Release gates

- Complete tenant migration for click, conversion, program/offer and commission ownership.
- Explicit ownership mapping for legacy rows and restricted handling of unowned data.
- Select one actual affiliate provider and implement its official signature adapter with captured non-sensitive staging fixtures.
- Terms approval workflow and overlap exclusion validated.
- Two-session PostgreSQL concurrency test: two workers finalize the same event simultaneously; exactly one conversion and one commission exist.
- Retry/replay test after process crash and after transaction rollback.
- Cross-workspace FK/RLS tests for every financial read and write.
- Isolated Supabase staging deployment and rollback rehearsal.
- Production requires separate explicit approval.

## Non-goals
No production migration, no live event ingestion, no payout execution, no payment provider, no paid service, no secrets or deployment.

# Rewardful ledger integrity guards — design and test scope — 2026-12-09

Status: review-only SQL draft plus PostgreSQL 17 contract. No migration applied.

## Added integrity controls

File: `docs/sql/REWARDFUL-LEDGER-INTEGRITY-GUARDS-DRAFT.sql`

1. Referral attribution trigger derives the referenced click's workspace and direction and rejects copied lineage values that differ.
2. Sale trigger independently verifies click lineage. If a referral mapping is supplied, it must be verified, match the sale's workspace/direction, and point to the same click.
3. Sale adjustments have their own append-only ledger. This is deliberately separate from commission adjustments because a provider sale refund amount and a commission reversal amount are different financial quantities.
4. Each sale adjustment locks the parent sale row before summing previous adjustments. This serializes concurrent refund writes for one sale and prevents cumulative refund/reversal values exceeding the original sale amount.
5. After each accepted sale adjustment, the sale's refund snapshot is refreshed from the immutable adjustment ledger.
6. Commission adjustments lock the parent commission row and enforce cumulative adjustments not exceeding the original commission amount.
7. Both adjustment ledgers reject UPDATE and DELETE.

## Why separate sale and commission adjustments

A sale refund is denominated in sale currency and bounded by sale amount. A commission reversal is denominated in commission currency and bounded by the commission amount. Treating them as one ledger would mix different economic bases and could create false limits when commission rate or currency differs.

## Contract coverage

The disposable PostgreSQL test now applies both schema and integrity-guard drafts and checks:
- verified referral/click mapping;
- click-to-workspace/direction mismatch rejection;
- two distinct commissions for one sale;
- exact cents arithmetic;
- sale refund snapshot update;
- multiple partial refunds accumulating exactly to original sale amount;
- next-unit overflow rejected;
- append-only adjustment enforcement;
- commission adjustment cumulative bound;
- event and referral uniqueness;
- RLS and FORCE RLS flags.

The test is transactional and ends with ROLLBACK. CI is the execution environment. It does not test real simultaneous sessions for the new refund triggers yet; the row-lock design is reasoned from PostgreSQL transaction semantics, and a dedicated two-session race test remains required before release.

## Known remaining gaps

- The trigger checks lineage against current click rows, but there is not yet a canonical composite FK tying all copied lineage columns to a stable unique key. That requires the reviewed workspace-aware affiliate click schema.
- Sale adjustment and commission adjustment rows are immutable, but event receipt linkage currently uses provider event ID text rather than a composite FK; atomic RPC must guarantee receipt-first processing.
- Provider refund event semantics need actual Rewardful sample fixtures to determine whether one event contains cumulative refund totals or individual refund objects. Do not ingest the same cumulative snapshot repeatedly as a new adjustment.
- Correction semantics, chargebacks, post-payout recovery balances, payout ledger and FX handling are not implemented.
- The atomic RPC and Deno handler are not implemented.
- This draft must not be applied to Production or a live Supabase branch.


## Independent-session concurrency result

The GitHub Actions PostgreSQL 17 job now runs a second disposable database and three independent-session races:
- Sale refund cap: with 6,000/10,000 already refunded, two concurrent 3,000 refunds produce exactly one commit and one cap rejection; the derived snapshot is 9,000.
- Duplicate provider adjustment identity: two concurrent deliveries with the same provider adjustment ID produce one row and one unique-key rejection.
- Commission adjustment cap: with 600/1,000 already adjusted, two concurrent 300 adjustments produce exactly one commit and one cap rejection.

Verified run: GitHub Actions run `48214910940`, job `postgres-contract`, all steps successful. Log marker:
`PASS: three independent-session Rewardful adjustment races (sale cap, duplicate provider ID, commission cap)`.

## Additional financial-basis hardening

The guard draft now prevents rewriting the original provider sale/commission identity, amount, currency, or minor-unit scale. The sale refund snapshot must always equal the append-only sale adjustment ledger total; direct edits to the snapshot are rejected. Contract assertions cover these cases.

These controls are still draft SQL. The concurrent tests prove the behavior in a disposable PostgreSQL 17 database only; no live database was modified.

# G7 — atomic conversion finalization

**Review-only. No migration, conversion write, commission write, payout, or deployment.**

This stage defines the deterministic financial contract needed after G5 inbox and G6 worker leases.

## Deliverables
- `docs/WORKSPACE-AFFILIATE-COMMISSION-TERMS-G7.md`: tenant-safe versioned terms, formulas, immutable financial evidence and release gates.
- `docs/sql/AFFILIATE-COMMISSION-TERMS-G7-DRAFT.sql`: schema sketch only.
- `tests/affiliate-commission-calculation-g7-contract.sql`: disposable arithmetic contract.
- Atomic finalizer is intentionally not enabled until tenant keys and approved terms exist in staging.

## Financial rules
- Provider callback amounts are evidence, not payable commission.
- Commission formula is selected by an approved effective-dated terms version.
- Currency must exactly match; no implicit FX.
- Percentage basis must exist and satisfy minimum.
- Fixed qualified-event commissions may have no sale basis.
- Round half-up to explicit currency precision; enforce approved cap.
- Store formula version and normalized evidence for deterministic reconciliation.
- Reversals are compensating entries, not destructive edits.

## Why no finalizer SQL yet
Current live conversions and commissions are not workspace-owned, inbox is not deployed, and program/offer commission fields are mutable. Writing a finalizer now would either guess ownership or bypass the approved terms contract. That is a hard stop, not a missing convenience.

## Required next work
1. Complete workspace ownership for affiliate program, offer, click, conversion, commission and payout relationships.
2. Create explicit legacy ownership mapping.
3. Validate approved terms overlap and approval permissions.
4. Add finalizer RPC with transaction-level lease check and one atomic transaction.
5. Add two-session concurrency and crash/rollback tests.
6. Stage in isolated Supabase only after explicit approval; Production later requires a separate approval.

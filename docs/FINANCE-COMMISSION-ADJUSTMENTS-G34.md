# G34 — commission impact from immutable terms and adjustment snapshots

**Status: deterministic calculation + append-only review ledger contract. No commission update, partner clawback, payout netting or Production write.**

## Why this stage is separate

G33 records gross conversion refunds/chargebacks. Those gross amounts are not the commission amount. G30 pins the original approved commission terms version; G34 uses the actual commission calculation snapshot attached to the conversion. It never recalculates history from mutable current program/offer settings.

## Explicit adjustment policy

No universal refund policy is assumed. The conversion must carry an immutable, reviewed policy snapshot:
- `pro_rata`: target recovery = original commission × net approved gross adjustment / original gross sale, rounded using original precision.
- `full_on_any_adjustment`: full original commission recovery once net gross adjustment is positive.
- `full_on_full_reversal`: full recovery only when net gross adjustment reaches the original sale amount.
- `manual_review`: no automatic amount; reviewer must determine a separate documented adjustment.

Policy is snapshotted with original commission, gross sale, currency, precision and G30 terms-version ID. If missing or unsupported, calculation is quarantined/manual review. Fixed commission does not imply pro-rata; the explicit policy controls.

## Append-only delta ledger

For each approved gross-adjustment change, compute a target cumulative recovery. Compare it with already posted net recovery:
- positive delta => recovery entry;
- negative delta => recovery reversal/credit entry;
- zero => no ledger entry.

This prevents repeated partial-refund calculations from double-counting. Cumulative net recovery is bounded between zero and original commission. Each posting has an idempotency key, reviewer, reason and timestamp; entries cannot be updated/deleted. The ledger represents a commission entitlement adjustment/receivable, not cash movement.

## Important exclusions

- No automatic deduction from future partner payouts.
- No collection/clawback of commissions already paid.
- No payout, bank, wallet or payment-provider API.
- No fees, FX or tax calculation.
- No inference of refund policy from fixed/percentage terms.
- No changing the original conversion, G30 terms version or commission snapshot.

## Release blockers

Link actual conversion to immutable G30 terms version and original commission calculation snapshot; obtain contract-approved policy per program/offer; define manual-review authority, dispute handling and accounting treatment for already-paid commissions; stage RLS/FORCE RLS, trusted RPC grants, dual-control and concurrency tests. Production changes need separate approval.

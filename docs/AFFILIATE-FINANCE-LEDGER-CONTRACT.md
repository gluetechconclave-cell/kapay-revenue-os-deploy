# Affiliate finance ledger — calculation contract

## Purpose
Provide an auditable, currency-safe management view for affiliate commissions and campaign expenses. This is an analytics contract, not accounting, tax advice, payment execution, or a bank reconciliation.

## Source events
- `affiliate_commissions`: commission liability/earning lifecycle.
- `affiliate_expenses`: campaign operating cost lifecycle.
- `affiliate_payouts`: settlement events; keep separate from commission totals until the relationship and business semantics are explicitly confirmed.

## Status semantics
| Source | Status | Treatment |
|---|---|---|
| Commission | pending | Pending, not recognized as confirmed income |
| Commission | approved | Confirmed commission, not necessarily cash received |
| Commission | paid | Cash received from the partner, subject to provider evidence |
| Commission | rejected | Excluded from recognized and cash totals |
| Commission | reversed | Excluded from recognized and cash totals; shown separately |
| Expense | planned | Forecast only |
| Expense | incurred | Actual cost |
| Expense | refunded | Reversal of previously incurred cost; separately disclosed |

## Derived metrics, per currency only
- Confirmed commissions = approved + paid.
- Pending commissions = pending.
- Net incurred expenses = incurred - refunded.
- Cash result = paid commissions - net incurred expenses.
- Planned expenses remain a forecast and are not subtracted from actual cash result.

Do not combine currencies. No exchange-rate source, valuation timestamp, FX gain/loss treatment, or base reporting currency is currently configured.

## Double-counting controls
- Do not add `affiliate_payouts.amount` to `affiliate_commissions.amount` by default. A payout row may settle commissions already marked paid.
- Do not infer payment from `approved`.
- Do not use conversion gross amount as affiliate income; conversion amount and commission amount are different measures.
- Refund/reversal events remain separately visible; do not silently overwrite historical source rows.

## Data integrity and security requirements before enabling
1. All source tables must carry `workspace_id`, RLS, and same-workspace composite foreign keys.
2. Query keys must include authenticated user, workspace and direction.
3. Reads must fail closed when workspace context is missing.
4. Personal payment instruments, tax profile and tax scenarios remain user-scoped.
5. Workspace payout routing stores only provider/network, masked label, currency, status and confirmation metadata. Never copy bank/card/account credentials into workspace tables.
6. Any payout action is manual-confirmation only. This phase does not create payment-provider integrations or transfer money.
7. Use source evidence and external references for settlement confirmation; status labels alone are not proof of funds received.

## Current implementation boundary
The pure calculation utility and tests can be enabled independently of schema rollout. Live finance reads must remain disabled in workspace mode until the corresponding migration and RLS contracts pass. Production migration and live writes are out of scope for this PR stage.

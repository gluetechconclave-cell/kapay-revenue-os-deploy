# Affiliate payout reconciliation contract

## Verified database relationship
The current live schema contains nullable `affiliate_commissions.payout_id` and `affiliate_payouts.id`. The finance UI must use this explicit relationship only; it must not infer links from equal amounts, timestamps, networks, or text references.

## Reconciliation
For each payout:
1. Select commissions whose `payout_id` equals the payout ID.
2. If none exist, mark `unlinked`; do not assume the payout is extra income or an error.
3. If linked commissions use more than one currency, or their currency differs from the payout currency, mark `currency_mismatch`.
4. If currencies match, compare payout amount with the sum of linked commission amounts. Differences greater than 0.01 currency units are `amount_mismatch`; otherwise `matched`.
5. Show the linked commission count and difference for audit.

## Important boundaries
- Reconciliation is an operational check, not bank/provider confirmation.
- A payout status of `paid` is a recorded status, not independent proof that funds arrived.
- Do not add payout amount to commission income; it settles linked commissions.
- Do not assign a payout to a commission without an explicit `payout_id`.
- Do not infer FX conversion, payment fees, withholding, tax or net bank receipt.
- No payment execution is implemented.
- Live affiliate tables currently have no `workspace_id`; workspace-mode reads must remain disabled until schema, RLS and composite FK migration passes.

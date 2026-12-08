# Affiliate finance aging and exception monitoring

## Purpose
Expose operational exceptions without changing source finance rows or implying that a partner has paid. The view is an alerting aid, not accounting, payment execution, or an SLA guarantee.

## Rules
- Only commissions with status `pending` are classified by expected payout date.
- A pending commission is overdue when its expected payout date is before the selected UTC calendar date.
- A pending commission is due soon when its expected payout date is from today through the next 7 calendar days.
- A pending commission with no valid expected payout date is unscheduled and requires manual follow-up.
- Approved, paid, rejected and reversed commissions are not included in the pending aging queue.
- Pending/processing payouts use `requested_at`, falling back to `created_at`. At 7 or more calendar days they are flagged for review.
- Failed/cancelled/paid payouts are not treated as pending aging items.
- Dates are compared as UTC calendar dates, not local timestamps; thresholds are operational defaults and can later be made workspace-configurable.

## Safety
- The helper is pure and receives an explicit as-of date; it performs no database writes.
- Alerts do not automatically change commission/payout statuses or initiate payment.
- No inference is made that a status proves bank settlement.
- Workspace filtering and RLS remain separate prerequisites; this view must not be enabled for tenant mode before the matching DB migration and RLS cutover.

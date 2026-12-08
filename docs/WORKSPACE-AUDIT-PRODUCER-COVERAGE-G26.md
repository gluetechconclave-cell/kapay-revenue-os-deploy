# G26 — Finance audit coverage

| Source | Allowed events | Audit payload | Excluded |
|---|---|---|---|
| affiliate_commissions | created, status_changed | entity ID; status transition | amount, currency, payout ID, external ref, notes, dates |
| affiliate_payouts | created, status_changed | entity ID; status transition | amount, currency, payout reference, payment method, notes |
| affiliate_expenses | created, status_changed | entity ID; status transition | amount, currency, description, campaign details |

Personal payout profiles and financial instruments remain user-owned and are never exposed to workspace finance viewers. finance_viewer is read-only. Finance audit visibility is restricted to active owner/admin/finance_viewer membership. Operations roles do not see finance events.

This PostgreSQL 17 contract is a disposable model only. Live financial tables currently lack workspace ownership and tenant-safe composite keys; no production producer can be enabled until those are added and staged under an approved migration path.

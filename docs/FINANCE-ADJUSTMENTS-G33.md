# G33 — append-only refund, chargeback and reversal ledger

**Status: review-only financial design + disposable PostgreSQL contract. No provider integration, customer refund, payout write or Production change.**

## Accounting boundary

G33 records provider-reported gross conversion adjustments (refunds and chargebacks) as immutable events and an append-only decision/ledger trail. It does not silently edit the original conversion or commission, does not execute payouts, and does not automatically claw back money already paid to a partner.

Gross transaction adjustment and commission recovery are distinct amounts. Commission impact must be calculated from the immutable G30 terms version attached to the original conversion and recorded as a separate reviewed ledger entry in a later stage. Provider fees, FX, tax and net settlements are out of scope.

## Data and trust model

- Provider/account/external-conversion reference resolves to exactly one conversion; workspace is derived from that server-side mapping. Callback cannot choose workspace_id or conversion UUID.
- Event identity is unique by provider + provider event ID; same digest is idempotent, changed digest is conflict/quarantine.
- Original conversion amount/currency are immutable reference limits.
- Refund and chargeback amounts are positive gross amounts in the exact conversion currency. No implicit FX.
- Approved gross adjustments cannot exceed original conversion amount after subtracting approved reversals.
- A reversal must reference an earlier approved refund/chargeback in the same conversion and currency; cumulative reversals cannot exceed that original adjustment.
- Receipt, reviewer decision and ledger posting are separate immutable records. Approval requires reviewer, timestamp and reason. Rejected or pending events never enter the adjustment ledger.
- Provider callback receipt never approves its own adjustment. Review/approval is a separate privileged workflow.
- Personal payout profiles/instruments remain outside workspace scope.

## Operational behavior

1. Verify provider signature upstream using provider-specific adapter and G4 canonical envelope.
2. Resolve external conversion reference to workspace + conversion on the server.
3. Persist digest-only event inbox; duplicate same event is acknowledged; changed payload or unknown mapping is quarantined.
4. Reviewer approves or rejects a pending adjustment.
5. Under conversion row lock, check cumulative gross adjustment cap and reversal allowance.
6. Append decision and gross ledger row atomically. Audit failure rolls back both.
7. Commission adjustment is not inferred from gross amount; a later stage must use original G30 terms snapshot and explicit policy for already-paid commissions.

## Release blockers

Select provider and verify refund/chargeback event lifecycle, signature and stable external references; connect to actual tenant-safe conversion ownership and G30 terms-version reference; define human review roles and dual-control policy; stage RLS/grants and fresh-transaction tests; define treatment of paid commissions, disputes, fees, FX and tax. No live refund, clawback or payout execution is authorized by this design.

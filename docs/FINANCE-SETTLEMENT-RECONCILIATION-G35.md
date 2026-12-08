# G35 — three-way payout settlement reconciliation

**Status: provider-neutral reconciliation contract + disposable PostgreSQL test. No bank feed, provider API, payout execution or Production mutation.**

## Reconciliation model

G35 compares three independent records:
1. internal payout record (workspace, provider execution reference, settlement reference, gross amount, currency, terminal state);
2. verified G31 provider callback (provider/account/execution reference, settlement reference, outcome, amount/currency);
3. imported provider settlement statement line (provider/account/line ID, execution reference, settlement reference, amount/currency, digest).

A line is matched only when all three agree exactly on provider/account/execution reference, settlement reference, paid outcome, gross amount and currency. Workspace is derived from the internal payout record, never from statement content.

## Safe behavior

- Statement line identity is unique by provider + account + provider line ID.
- Same identity + same digest is an idempotent duplicate. Changed digest is a conflict and quarantined.
- Unknown payout, missing callback, non-paid payout, amount/currency/reference mismatch all produce explicit discrepancy states.
- No automatic FX, fee deduction, net-to-gross inference, rounding tolerance or statement correction.
- Provider fee lines are not silently merged into payout principal. They remain unmatched until a separately approved fee ledger exists.
- Reconciliation records are append-only. Re-running creates a new run referencing immutable source lines; no original payout/callback/statement record is rewritten.
- A successful match is evidence only. It does not initiate a payout or change payout status.

## Discrepancy taxonomy

`unknown_payout`, `missing_callback`, `payout_not_paid`, `settlement_reference_mismatch`, `amount_mismatch`, `currency_mismatch`, `statement_digest_conflict`.

## Release blockers

Select a provider and obtain official statement schema, line identity and correction/reversal semantics; validate whether statement amount is gross or net and how fees are represented; stage a secure import adapter, RLS and private grants; verify provider account-to-workspace mapping and retention rules. No fee, FX, tax or financial adjustment is auto-booked by G35.

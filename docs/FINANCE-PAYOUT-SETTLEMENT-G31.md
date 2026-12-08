# G31 — signed payout settlement callback and idempotent reconciliation

**Статус: provider-neutral contract design + disposable PostgreSQL test. Не интеграция с реальным провайдером и не перевод денег.**

## Trust boundary
Edge adapter verifies provider signature over exact raw body, timestamp, provider identity and event ID using the G4 canonical HMAC envelope before calling any database RPC. The database RPC accepts only normalized, verified fields and body digest; raw callback body and credentials are never stored. The RPC is private and executable only by the server-side settlement adapter role. No browser or ordinary authenticated user can call it.

## Payout correlation
At transition to processing, a trusted execution adapter stores provider_key, provider_account_key and provider_execution_ref on the payout. The account key is a stable non-secret provider account identifier, not an API credential. The tuple (provider_key, provider_account_key, provider_execution_ref) must be unique. Callback payload never supplies workspace_id or payout UUID.

On receipt, the database resolves that tuple to exactly one payout and derives workspace_id from the stored payout row. Unknown or ambiguous references are quarantined; no mapping is inferred from direction, email, provider payload tenant fields or caller-supplied IDs.

## Inbox and idempotency
- Unique provider_key + provider_event_id.
- Store only body SHA-256 digest, normalized event type, provider execution reference, settlement reference, amount/currency, occurred_at and processing state.
- Same provider/event ID + same digest and same normalized identity is an idempotent duplicate acknowledgement.
- Same provider/event ID with a different digest or changed payout correlation creates a digest-only conflict record and quarantines the inbox event if it has not already been applied.
- A conflicting replay never reverses or rewrites a payout already marked paid/failed.
- Unknown execution references remain quarantined with no workspace assignment.

## Atomic settlement application
1. Lock inbox event and payout row.
2. Verify event is received, signature-verification marker is server-created, and payout is processing.
3. Reconcile provider outcome, settlement reference, currency and gross amount against immutable payout allocations.
4. For paid: amount must equal allocation gross in payout currency; set settlement reference, amount, settled_at and status paid.
5. For failed: require normalized failure code and move payout to failed; no paid settlement amount is written.
6. Append redacted payout audit event and mark inbox processed in the same transaction.
7. Any mismatch or audit failure rolls back payout status and inbox processing together; mismatches are quarantined for manual review.

## Security and non-goals
- No callback-supplied workspace or payout UUID.
- No direct browser writes or public EXECUTE grants.
- No service_role in browser. Server-side adapter uses a narrowly scoped private RPC.
- No payout initiation, payment API call, retries that move money, or changes to payout instruments.
- No automatic FX, fee deduction, tax withholding or net settlement reconciliation. G31 handles gross allocation amount only; provider-specific fees require a separate approved ledger model.

## Contract coverage
tests/finance-payout-settlement-webhook-g31-contract.sql checks provider-scoped event idempotency, digest conflict quarantine, server-derived workspace/payout correlation, unknown reference quarantine, amount/currency mismatch, atomic paid/failed transitions, duplicate settlement reference protection and audit-failure rollback.

## Release blockers
Select a real payout provider and verify its official webhook signature, account identity and event lifecycle; build provider-specific adapter fixtures; stage the G4 signature verifier + G31 RPC with private grants and RLS; test replay/concurrency in two sessions; verify fresh-transaction membership revocation; perform settlement reconciliation and rollback rehearsal. Production needs separate explicit approval.
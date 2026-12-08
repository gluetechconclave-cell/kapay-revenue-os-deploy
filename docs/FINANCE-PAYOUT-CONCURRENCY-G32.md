# G32 — concurrent payout callbacks and settlement finalization

**Status: disposable PostgreSQL 17 two-session contract. No live payout provider, Supabase object, payment API or Production write.**

## Findings from the concurrency review

G31's first draft looked up an event row with `SELECT ... FOR UPDATE` before inserting. Under READ COMMITTED, two concurrent deliveries can both observe no row; the unique constraint prevents duplicate persistence, but one request can receive a raw unique-violation instead of an idempotent duplicate response. The receive path is therefore hardened to insert-first with `INSERT ... ON CONFLICT DO NOTHING RETURNING`, then lock and compare the existing row.

## Concurrency rules

1. **Event identity:** unique `(provider_key, provider_event_id)`. One concurrent caller inserts; the other waits on the unique index, then reads the committed row `FOR UPDATE`. Same digest and same correlation => duplicate. Different digest/correlation => append conflict and quarantine only if not already terminal.
2. **Payout finalization:** lock the payout row before evaluating its state. Only `processing` may transition to `paid` or `failed`. A second event for the same payout waits, observes the terminal state and is quarantined; exactly one settlement audit event is written.
3. **Atomicity:** payout transition, audit append and inbox terminal state must commit or roll back together.
4. **No money movement:** callbacks report an outcome; this path never initiates or retries a transfer.

## Contract

`tests/finance-payout-concurrency-g32.sh` starts independent psql processes against the ephemeral PostgreSQL 17 CI service. It proves:
- simultaneous identical provider event deliveries yield one accepted and one duplicate result, with one inbox row;
- changed digest for the same event is quarantined and conflict is append-only;
- two competing settlement events for one payout cannot both finalize it;
- exactly one audit transition is emitted and the losing event is quarantined;
- an injected audit failure rolls back the payout transition and inbox state.

This proves the tested PostgreSQL locking/idempotency algorithm, not the real Supabase implementation or provider semantics.

## Remaining release gates

Port the insert-first algorithm into the reviewed G31 private RPC; run provider-specific signature/replay fixtures; stage with the actual RLS/grants and two independent authenticated/server sessions; test fresh-transaction membership revocation and crash recovery; reconcile settlement reference, gross amount, fees and currency under an explicitly selected provider contract. Production remains separately gated.

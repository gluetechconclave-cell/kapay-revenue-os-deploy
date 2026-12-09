# Affiliate postback concurrency test plan — 2026-12-09

Status: engineering test plan; no Production changes.

## Scope

The atomic ingestion draft is currently exercised by a single PostgreSQL session inside one transaction. That proves sequential duplicate handling and rollback behavior, but it does not prove concurrent delivery behavior. Do not describe the postback contract as concurrency-tested until the scenarios below run with independent database sessions.

## Concurrency cases

### 1. Same provider event delivered concurrently

Two independent sessions submit the same `(provider_id, provider_event_id)` and identical SHA-256 payload digest at nearly the same time.

Expected:
- exactly one call returns `accepted`;
- the other returns `duplicate` after waiting for the receipt uniqueness conflict to resolve;
- exactly one receipt exists and is `processed`;
- exactly one conversion and at most one commission exist;
- both calls resolve to the same conversion ID.

Repeat with different digests for the same event identity. One transaction may win; the other must return `conflict`. No second conversion or commission may be written.

### 2. Different provider events for the same conversion identity

Two sessions use distinct event IDs but the same `(source, external_conversion_id)`.

The conversion row may not exist when both sessions perform `SELECT ... FOR UPDATE`; row locking cannot lock a missing row. The unique constraint on `(source, external_conversion_id)` is therefore the final duplicate-creation guard.

Expected:
- never more than one conversion for the identity;
- never more than one commission for that conversion;
- a losing insert must roll back its event receipt and all partial writes;
- the losing call may surface a unique-violation/retryable failure. The handler must return a retryable server response, not acknowledge the event as processed; a provider retry must then resolve to a deterministic accepted/duplicate/conflict result.
- The final stored workspace, click, campaign, offer, amount, currency and conversion type must match the winning immutable identity. A conflicting identity must not overwrite it.

### 3. Concurrent status transitions

Submit two different event IDs for one existing conversion with valid transitions racing (for example, pending→approved and pending→rejected).

Expected:
- row locking serializes updates;
- only a legal transition from the committed current status succeeds;
- commission status follows the final accepted conversion status atomically;
- rejected transition receipt is rolled back.

### 4. Commission insertion failure under contention

Race a valid first event with a commission insert that triggers a controlled failure.

Expected:
- no processed receipt or conversion survives the failed transaction;
- the independent successful delivery remains internally consistent;
- retrying the failed event does not create duplicate financial rows.

## Harness requirements

- Use the same ephemeral PostgreSQL major version as the existing contract workflow (PostgreSQL 17).
- Commit fixture setup before starting workers; the current contract SQL wraps setup and assertions in a single `BEGIN ... ROLLBACK`, so it cannot be reused directly by independent sessions.
- Run at least two independent `psql`/driver connections, synchronized with a barrier; avoid relying on arbitrary sleeps as the only race trigger.
- Capture SQLSTATE, function outcome, returned conversion ID and final row counts.
- Apply a bounded statement/lock timeout so a deadlock or stuck lock fails CI rather than hanging.
- Clean up by dropping the ephemeral database/container, not by modifying any shared Supabase project.

## Current code implications

The draft has unique constraints for provider event identity, conversion identity and one commission per conversion. The receipt insert's `ON CONFLICT DO NOTHING` path explicitly resolves same-event duplicates. For two different event IDs racing to create the same not-yet-existing conversion, the conversion identity unique constraint prevents duplicate rows, but the function currently does not catch and translate that unique violation. PostgreSQL will abort the losing transaction, which should roll back its receipt; the HTTP adapter must treat that failure as retryable and must not return a successful acknowledgement.

This behavior is a reason to add the multi-session test and adapter-level retry/acknowledgement tests. It is not evidence that concurrency behavior has already passed.

## Release gate

Do not enable public provider ingress or Production cutover until:
1. all concurrency cases above pass in CI;
2. handler-level tests prove signature verification precedes parsing/DB writes;
3. retryable database failures produce non-2xx responses;
4. the handler calls one atomic RPC with server-derived provider identity;
5. schema/migration provenance is reconciled in an isolated environment;
6. provider signature protocol is verified against authoritative provider documentation.

## Harness implementation — 2026-12-09

Added a disposable PostgreSQL 17 multi-session harness:

- `tests/affiliate-postback-concurrency-setup.sql` creates an ephemeral schema, applies the review-only atomic RPC draft, commits fixtures, and enables only the Rewardful test provider in the disposable database.
- `tests/affiliate-postback-concurrency.py` starts two independent `psql` processes per race. Each worker commits a readiness row, waits at a database-backed barrier for its peer, then calls the RPC on its own connection.
- The harness sets bounded PostgreSQL `statement_timeout=20s` and `lock_timeout=10s`; subprocess and barrier waits are also bounded.
- Existing `Affiliate postback atomic contract` workflow now runs the sequential contract, then installs the committed concurrency fixture and executes the multi-session Python harness against the same disposable PostgreSQL 17 service.
- Scenarios cover same-event/same-digest, same-event/different-digest, distinct events targeting one conversion identity (including retry after a conversion-identity unique violation), two mutually exclusive status transitions against a pre-seeded pending conversion, and commission-insert failure with rollback followed by retry.
- This is test-only. It does not connect to Supabase, Cloudflare, partner endpoints, or Production secrets.

**Validation passed on commit `22030c755c9fd243ad46b78f330f0775a6a1dff1`:** GitHub Actions run `48210059595` completed successfully; job `postgres-contract` (`147983823720`) ran the existing sequential contract, installed the fixture, and executed the independent-session harness. The job log contains `PASS: five independent-session postback concurrency/rollback scenarios`. The database log also shows the expected unique-identity violation, rejected stale status transition, and injected commission failure; the harness verified rollback/retry and final row counts. This is a successful test of the **draft function against the disposable PG17 fixture**, not a live Production schema or provider-handler test. The current PR HEAD later advanced for documentation-only changes; full PR CI on the newer HEAD is being rechecked.

The separate concurrency workflow file was removed; the harness is integrated into the existing workflow so PR validation is driven by a workflow already present on the base branch.

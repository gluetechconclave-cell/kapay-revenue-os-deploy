-- G29 REVIEW-ONLY SQL SKETCH. NOT executable against current Supabase.
-- Depends on G28 workspace-safe payout and allocation tables.
-- A real implementation must use a private schema and narrowly granted RPCs.

-- Suggested payout columns:
-- created_by uuid NOT NULL, approved_by uuid, executed_by uuid,
-- settlement_reference text, settlement_amount numeric(20,4),
-- settled_at timestamptz, failure_code text, cancelled_reason_code text.

-- Transition guard:
-- draft -> approved|cancelled
-- approved -> processing|cancelled
-- processing -> paid|failed
-- paid/failed/cancelled are terminal.
-- Approval actor must differ from creator. Execution actor must differ from both.
-- Paid requires settlement reference, timestamp, settlement gross == sum immutable
-- payout allocations, and same currency. Settlement reference unique per workspace.

-- Every state transition emits a redacted audit event in the same transaction.
-- If audit insert fails, the payout state transition must roll back.
-- Do not expose status mutation directly to authenticated browser roles.
-- Do not grant payout execution to the callback worker.
-- Provider callbacks need signed, replay-safe, provider-scoped idempotency.
-- This is not a payment processor and must not move money.
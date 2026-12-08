-- G31 REVIEW-ONLY SQL SKETCH. Not executable against current Supabase.
-- A server-side adapter verifies G4 HMAC envelope before calling this RPC.

-- Payouts at processing time store provider_key, provider_account_key and
-- provider_execution_ref; unique(provider_key,provider_account_key,provider_execution_ref).
-- provider_account_key is a stable non-secret account identifier.

-- private.payout_settlement_inbox:
-- id, provider_key, provider_event_id, body_sha256, provider_account_key,
-- provider_execution_ref, provider_outcome, settlement_reference, amount, currency,
-- provider_occurred_at, workspace_id nullable until server-side correlation,
-- payout_id nullable, state(received,processing,processed,quarantined), timestamps.
-- UNIQUE(provider_key,provider_event_id); never store raw body or signature secret.

-- private.payout_settlement_conflicts: provider/event key, original/new digest,
-- reason code, created_at. Digest-only; append-only.

-- receive_verified_payout_settlement(...) accepts no workspace_id or payout_id.
-- Resolve provider/account/execution tuple against stored payout; derive workspace.
-- Same event+digest => duplicate. Changed digest => conflict/quarantine.
-- Unknown execution ref => quarantined without workspace assignment.

-- apply_payout_settlement(provider_key,event_id): lock inbox and payout; reconcile
-- exact gross amount + currency against immutable allocations; apply paid/failed
-- transition, audit event and inbox processed atomically. Mismatch => quarantine.
-- RPC in private schema, fixed empty search_path, strict grants to adapter only.
-- No payment initiation or payout retry API.
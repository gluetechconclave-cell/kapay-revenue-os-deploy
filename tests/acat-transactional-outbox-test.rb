# frozen_string_literal: true
require "minitest/autorun"
require_relative "../scripts/acat-transactional-outbox"

class ACATTransactionalOutboxTest < Minitest::Test
  DIGEST = "a" * 64
  def task(overrides = {})
    { "task_id" => "task-1", "idempotency_key" => "idem-1", "correlation_id" => "corr-1", "revision" => 4, "state" => "queued" }.merge(overrides)
  end
  def event(overrides = {})
    { "event_id" => "evt-1", "event_type" => "task.claimed", "correlation_id" => "corr-1", "task_revision" => 5, "payload_digest" => DIGEST }.merge(overrides)
  end
  def transition(t = task, e = event, extra = {})
    ACAT::TransactionalOutbox.transition({ "task" => t, "expected_revision" => 4, "target_state" => "claimed", "event" => e }.merge(extra))
  end
  def adapter(overrides = {})
    { "adapter_id" => "github-events", "contract_version" => "1.0.0", "status" => "tested", "enabled" => true, "capabilities" => ["github.event.publish"], "scopes" => ["events:write"] }.merge(overrides)
  end
  def delivery(e = { "event_id" => "evt-1", "payload_digest" => DIGEST, "state" => "pending" }, a = adapter, extra = {})
    ACAT::TransactionalOutbox.delivery_plan({ "event" => e, "adapter" => a, "capability" => "github.event.publish", "required_scope" => "events:write" }.merge(extra))
  end

  def test_valid_transition_emits_pending_outbox_event
    r = transition
    assert_equal 5, r.dig("compare_and_swap", "next_revision")
    assert_equal "pending", r.dig("outbox_event", "state")
  end
  def test_task_and_outbox_require_same_transaction
    r = transition
    assert r.dig("transaction", "task_and_outbox_atomicity_required")
    refute r.dig("transaction", "database_transaction_executed")
  end
  def test_stale_revision_rejected
    assert_raises(ArgumentError) { transition(task("revision" => 3)) }
  end
  def test_negative_revision_rejected
    assert_raises(ArgumentError) { transition(task("revision" => -1)) }
  end
  def test_invalid_state_transition_rejected
    assert_raises(ArgumentError) { transition(task("state" => "succeeded")) }
  end
  def test_event_correlation_mismatch_rejected
    assert_raises(ArgumentError) { transition(task, event("correlation_id" => "other")) }
  end
  def test_event_revision_must_be_next_revision
    assert_raises(ArgumentError) { transition(task, event("task_revision" => 9)) }
  end
  def test_bad_digest_rejected
    assert_raises(ArgumentError) { transition(task, event("payload_digest" => "bad")) }
  end
  def test_inbox_accepts_new_event
    assert_equal "accept_new", ACAT::TransactionalOutbox.inbox_decision("event_id" => "e", "payload_digest" => DIGEST)["decision"]
  end
  def test_inbox_duplicate_is_noop
    assert_equal "duplicate_noop", ACAT::TransactionalOutbox.inbox_decision("event_id" => "e", "payload_digest" => DIGEST, "prior_payload_digest" => DIGEST)["decision"]
  end
  def test_inbox_payload_conflict_is_quarantined
    assert_equal "quarantine_conflict", ACAT::TransactionalOutbox.inbox_decision("event_id" => "e", "payload_digest" => DIGEST, "prior_payload_digest" => "b" * 64)["decision"]
  end
  def test_delivery_plan_requires_eligible_adapter
    assert_raises(ArgumentError) { delivery({ "event_id" => "evt-1", "payload_digest" => DIGEST, "state" => "pending" }, adapter("status" => "observed")) }
  end
  def test_delivery_plan_requires_scope
    assert_raises(ArgumentError) { delivery({ "event_id" => "evt-1", "payload_digest" => DIGEST, "state" => "pending" }, adapter("scopes" => [])) }
  end
  def test_write_delivery_requires_approval
    assert_raises(ArgumentError) { delivery({ "event_id" => "evt-1", "payload_digest" => DIGEST, "state" => "pending" }, adapter, "operation_class" => "write") }
  end
  def test_write_delivery_with_approval_is_still_only_a_plan
    r = delivery({ "event_id" => "evt-1", "payload_digest" => DIGEST, "state" => "pending" }, adapter, "operation_class" => "write", "approval_granted" => true)
    refute r.dig("execution", "provider_invoked")
    refute r.dig("execution", "external_write")
  end
  def test_ambiguous_outcome_requires_reconciliation
    assert_raises(ArgumentError) { delivery({ "event_id" => "evt-1", "payload_digest" => DIGEST, "state" => "pending" }, adapter, "prior_delivery_outcome" => "ambiguous") }
  end
  def test_confirmed_delivery_marks_acknowledgement_plan
    r = delivery({ "event_id" => "evt-1", "payload_digest" => DIGEST, "state" => "pending" }, adapter, "prior_delivery_outcome" => "delivered")
    assert_equal "mark_acknowledged_after_evidence", r["action"]
  end
  def test_no_execution_side_effects
    r = transition
    assert_equal({ "provider_invoked" => false, "network_access" => false, "credential_access" => false, "external_write" => false, "production_mutation" => false }, r["safety"])
  end
end

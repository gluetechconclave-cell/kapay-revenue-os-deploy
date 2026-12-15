# frozen_string_literal: true
require "minitest/autorun"
require_relative "../scripts/acat-task-ledger"

class ACATTaskLedgerTest < Minitest::Test
  NOW = "2026-12-14T12:00:00Z"
  def task(overrides = {})
    { "task_id" => "t-1", "idempotency_key" => "i-1", "correlation_id" => "c-1",
      "adapter_id" => "github-read", "contract_version" => "1.0.0",
      "capability" => "github.workflow.read", "required_scopes" => ["workflow:read"],
      "state" => "queued", "attempt" => 1, "max_attempts" => 3 }.merge(overrides)
  end
  def adapter(overrides = {})
    { "adapter_id" => "github-read", "contract_version" => "1.0.0",
      "status" => "tested", "enabled" => true,
      "capabilities" => ["github.workflow.read"], "scopes" => ["workflow:read"] }.merge(overrides)
  end
  def plan(t = task, a = adapter, target = "claimed", extra = {})
    ACAT::TaskLedger.plan({ "task" => t, "adapter" => a, "target_state" => target, "now" => NOW }.merge(extra))
  end

  def test_queued_to_claimed_requires_lease
    r = plan(task, adapter, "claimed", "lease" => { "task_id" => "t-1", "owner" => "runner-a", "expires_at" => "2026-12-14T12:05:00Z" })
    assert_equal "claimed", r.dig("transition", "to")
    assert_equal false, r.dig("execution", "adapter_invoked")
  end
  def test_queued_to_cancelled
    assert_equal "cancelled", plan(task, adapter, "cancelled").dig("transition", "to")
  end
  def test_invalid_transition_rejected
    assert_raises(ArgumentError) { plan(task, adapter, "succeeded") }
  end
  def test_claimed_requires_unexpired_lease_for_completion
    t = task("state" => "claimed")
    assert_raises(ArgumentError) { plan(t, adapter, "succeeded") }
  end
  def test_claimed_valid_lease_allows_completion_plan
    t = task("state" => "claimed")
    lease = { "task_id" => "t-1", "owner" => "runner-a", "expires_at" => "2026-12-14T12:05:00Z" }
    assert_equal "succeeded", plan(t, adapter, "succeeded", "lease" => lease).dig("transition", "to")
  end
  def test_expired_lease_rejected
    t = task("state" => "claimed")
    lease = { "task_id" => "t-1", "owner" => "runner-a", "expires_at" => "2026-12-14T11:59:00Z" }
    assert_raises(ArgumentError) { plan(t, adapter, "succeeded", "lease" => lease) }
  end
  def test_adapter_version_mismatch_rejected
    assert_raises(ArgumentError) { plan(task, adapter("contract_version" => "2.0.0")) }
  end
  def test_missing_scope_rejected
    assert_raises(ArgumentError) { plan(task, adapter("scopes" => [])) }
  end
  def test_unenabled_adapter_rejected
    assert_raises(ArgumentError) { plan(task, adapter("enabled" => false)) }
  end
  def test_observed_adapter_rejected
    assert_raises(ArgumentError) { plan(task, adapter("status" => "observed")) }
  end
  def test_retry_budget_must_remain
    t = task("state" => "claimed", "attempt" => 3)
    lease = { "task_id" => "t-1", "owner" => "runner-a", "expires_at" => "2026-12-14T12:05:00Z" }
    assert_raises(ArgumentError) { plan(t, adapter, "retry_wait", "lease" => lease) }
  end
  def test_dead_letter_requires_reason
    t = task("state" => "claimed")
    lease = { "task_id" => "t-1", "owner" => "runner-a", "expires_at" => "2026-12-14T12:05:00Z" }
    assert_raises(ArgumentError) { plan(t, adapter, "dead_letter", "lease" => lease) }
  end
  def test_dead_letter_marks_manual_replay
    t = task("state" => "claimed")
    lease = { "task_id" => "t-1", "owner" => "runner-a", "expires_at" => "2026-12-14T12:05:00Z" }
    r = plan(t, adapter, "dead_letter", "lease" => lease, "dead_letter_reason" => "permanent_failure")
    assert r.dig("dead_letter", "replay_requires_approval")
  end
  def test_terminal_state_cannot_transition
    t = task("state" => "succeeded")
    assert_raises(ArgumentError) { plan(t, adapter, "queued") }
  end
  def test_execution_never_runs
    r = plan
    assert_equal({ "adapter_invoked" => false, "network_access" => false,
      "credential_access" => false, "external_write" => false,
      "production_mutation" => false }, r["execution"])
  end
  def test_deterministic_digest
    assert_equal plan["digest"], plan["digest"]
  end
end

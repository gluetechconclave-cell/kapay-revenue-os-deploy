# frozen_string_literal: true
require "minitest/autorun"
require "time"
require_relative "../scripts/acat-resilient-event-planner"

class ACATResilientEventPlannerTest < Minitest::Test
  def event
    {
      "schema_version" => "1.0", "event_id" => "event-0001", "task_id" => "task-0001",
      "correlation_id" => "corr-0001", "partition_key" => "tenant-1:github",
      "sequence" => 1, "event_type" => "workflow.completed",
      "occurred_at" => "2026-12-15T00:00:00Z", "expires_at" => "2026-12-16T00:00:00Z",
      "idempotency_key" => "idem-0000001", "payload_digest" => "a" * 64,
      "operation" => "read", "idempotency" => "provider_supported",
      "delivery" => {"semantics" => "at_least_once", "max_attempts" => 4,
                     "base_delay_ms" => 1000, "max_delay_ms" => 8000, "jitter_percent" => 20},
      "attempts" => []
    }
  end

  def test_first_delivery_is_candidate_only
    result = ACAT::ResilientEventPlanner.plan(event, now: Time.iso8601("2026-12-15T01:00:00Z"))
    assert result["valid"]
    assert_equal "dispatch_candidate", result.dig("plan", "decision")
    assert_equal false, result.dig("plan", "automatic_replay")
    assert_equal false, result["provider_mutations"]
  end

  def test_transient_failure_uses_bounded_backoff
    e = event
    e["attempts"] = [{"attempt" => 1, "outcome" => "transient_failure", "occurred_at" => "2026-12-15T00:01:00Z"}]
    result = ACAT::ResilientEventPlanner.plan(e, now: Time.iso8601("2026-12-15T01:00:00Z"))
    assert_equal "retry_candidate", result.dig("plan", "decision")
    assert_equal 1000, result.dig("plan", "delay_ceiling_ms")
  end

  def test_backoff_caps_at_maximum
    assert_equal 8000, ACAT::ResilientEventPlanner.retry_delay(1000, 8000, 5)
  end

  def test_non_idempotent_timeout_requires_reconciliation
    e = event
    e["idempotency"] = "not_supported"
    e["operation"] = "message"
    e["attempts"] = [{"attempt" => 1, "outcome" => "timeout", "occurred_at" => "2026-12-15T00:01:00Z"}]
    result = ACAT::ResilientEventPlanner.plan(e, now: Time.iso8601("2026-12-15T01:00:00Z"))
    assert_equal "reconcile", result.dig("plan", "decision")
  end

  def test_permanent_failure_is_quarantined
    e = event
    e["attempts"] = [{"attempt" => 1, "outcome" => "permanent_failure", "occurred_at" => "2026-12-15T00:01:00Z"}]
    result = ACAT::ResilientEventPlanner.plan(e, now: Time.iso8601("2026-12-15T01:00:00Z"))
    assert_equal "quarantine", result.dig("plan", "decision")
  end

  def test_expired_event_is_quarantined
    result = ACAT::ResilientEventPlanner.plan(event, now: Time.iso8601("2026-12-17T00:00:00Z"))
    assert_equal "quarantine", result.dig("plan", "decision")
    assert_equal "event_expired", result.dig("plan", "reason")
  end

  def test_exhausted_retry_budget_is_quarantined
    e = event
    e["attempts"] = (1..4).map { |n| {"attempt" => n, "outcome" => "transient_failure", "occurred_at" => "2026-12-15T00:0#{n}:00Z"} }
    result = ACAT::ResilientEventPlanner.plan(e, now: Time.iso8601("2026-12-15T01:00:00Z"))
    assert_equal "quarantine", result.dig("plan", "decision")
    assert_equal "retry_budget_exhausted", result.dig("plan", "reason")
  end

  def test_exactly_once_is_rejected
    e = event
    e["delivery"]["semantics"] = "exactly_once"
    result = ACAT::ResilientEventPlanner.plan(e)
    refute result["valid"]
  end

  def test_partition_order_must_increase
    result = ACAT::ResilientEventPlanner.plan(event, previous_sequences: {"tenant-1:github" => 1})
    refute result["valid"]
    assert_includes result["errors"].join(" "), "partition sequence"
  end

  def test_attempt_sequence_must_be_contiguous
    e = event
    e["attempts"] = [{"attempt" => 2, "outcome" => "timeout", "occurred_at" => "2026-12-15T00:01:00Z"}]
    refute ACAT::ResilientEventPlanner.plan(e)["valid"]
  end

  def test_replay_requires_explicit_review
    e = event
    e["attempts"] = [{"attempt" => 1, "outcome" => "permanent_failure", "occurred_at" => "2026-12-15T00:01:00Z"}]
    e["replay_approval_ref"] = "approval-123456"
    result = ACAT::ResilientEventPlanner.plan(e, now: Time.iso8601("2026-12-15T01:00:00Z"))
    assert_equal "replay_review_required", result.dig("plan", "decision")
    assert_equal false, result.dig("plan", "automatic_replay")
  end

  def test_invalid_payload_digest_is_rejected
    e = event
    e["payload_digest"] = "not-a-digest"
    refute ACAT::ResilientEventPlanner.plan(e)["valid"]
  end

  def test_attempt_outside_event_lifetime_is_rejected
    e = event
    e["attempts"] = [{"attempt" => 1, "outcome" => "timeout", "occurred_at" => "2026-12-17T00:00:00Z"}]
    refute ACAT::ResilientEventPlanner.plan(e)["valid"]
  end
end

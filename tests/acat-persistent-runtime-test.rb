# frozen_string_literal: true
require "minitest/autorun"
require_relative "../scripts/acat-persistent-runtime"

class ACATPersistentRuntimeTest < Minitest::Test
  NOW = "2026-12-14T12:00:00Z"
  def claim(extra = {})
    ACAT::PersistentRuntime.claim({
      "task" => { "task_id" => "task-1", "correlation_id" => "corr-1" },
      "worker_id" => "worker-a", "now" => NOW, "lease_ttl_seconds" => 60
    }.merge(extra))
  end
  def completion(extra = {})
    ACAT::PersistentRuntime.authorize_completion({
      "task_id" => "task-1", "worker_id" => "worker-a", "fencing_token" => 4,
      "now" => NOW, "current_lease" => {
        "owner" => "worker-a", "generation" => 4, "expires_at" => "2026-12-14T12:01:00Z"
      }
    }.merge(extra))
  end
  def recovery(outcome, extra = {})
    ACAT::PersistentRuntime.recover({
      "task_id" => "task-1", "outcome" => outcome,
      "attempt" => 1, "max_attempts" => 3, "retry_delay_seconds" => 30
    }.merge(extra))
  end

  def test_first_claim_issues_generation_one
    r = claim
    assert_equal "claim", r["decision"]
    assert_equal 1, r.dig("evidence", "fencing_token")
  end
  def test_expired_lease_is_reclaimed_with_monotonic_generation
    r = claim("lease" => { "generation" => 7, "expires_at" => "2026-12-14T11:59:00Z" })
    assert_equal "reclaim", r["decision"]
    assert_equal 8, r.dig("evidence", "fencing_token")
  end
  def test_active_lease_cannot_be_stolen
    assert_raises(ArgumentError) do
      claim("lease" => { "generation" => 2, "expires_at" => "2026-12-14T12:01:00Z" })
    end
  end
  def test_lease_ttl_is_bounded
    assert_raises(ArgumentError) { claim("lease_ttl_seconds" => 901) }
  end
  def test_negative_generation_rejected
    assert_raises(ArgumentError) { claim("lease" => { "generation" => -1 }) }
  end
  def test_claim_digest_is_deterministic
    assert_equal claim["digest"], claim["digest"]
  end
  def test_current_fencing_token_authorizes_commit_check
    assert_equal "authorized_for_commit_check", completion["decision"]
  end
  def test_stale_worker_token_rejected
    assert_raises(ArgumentError) { completion("fencing_token" => 3) }
  end
  def test_worker_identity_must_match
    assert_raises(ArgumentError) { completion("worker_id" => "worker-b") }
  end
  def test_expired_lease_cannot_complete
    assert_raises(ArgumentError) do
      completion("current_lease" => { "owner" => "worker-a", "generation" => 4, "expires_at" => "2026-12-14T11:59:00Z" })
    end
  end
  def test_definite_failure_schedules_bounded_retry
    r = recovery("definite_failure")
    assert_equal "schedule_bounded_retry", r["decision"]
    assert_equal 30, r.dig("evidence", "retry_delay_seconds")
  end
  def test_exhausted_retry_budget_dead_letters
    assert_equal "dead_letter", recovery("definite_failure", "attempt" => 3)["decision"]
  end
  def test_ambiguous_outcome_requires_reconciliation
    r = recovery("ambiguous")
    assert_equal "reconcile_before_retry", r["decision"]
    refute r.dig("evidence", "automatic_retry")
  end
  def test_permanent_failure_dead_letters
    assert_equal "dead_letter", recovery("permanent_failure")["decision"]
  end
  def test_expired_lease_requires_reclaim
    assert_equal "reclaim_with_new_fencing_token", recovery("lease_expired")["decision"]
  end
  def test_contract_drift_quarantines
    assert_equal "quarantine_and_review", recovery("contract_drift")["decision"]
  end
  def test_unauthorized_state_halts
    assert_equal "halt_and_review_permissions", recovery("unauthorized")["decision"]
  end
  def test_unknown_outcome_is_held
    assert_equal "hold_and_collect_evidence", recovery("mystery")["decision"]
  end
  def test_invalid_retry_delay_rejected
    assert_raises(ArgumentError) { recovery("definite_failure", "retry_delay_seconds" => 3601) }
  end
  def test_no_operation_has_side_effects
    [claim, completion, recovery("ambiguous")].each do |r|
      assert_equal({
        "database_write_executed" => false, "queue_write_executed" => false,
        "provider_invoked" => false, "network_access" => false,
        "credential_access" => false, "production_mutation" => false
      }, r["safety"])
    end
  end
end

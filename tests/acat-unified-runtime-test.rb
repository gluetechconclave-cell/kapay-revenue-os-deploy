# frozen_string_literal: true
require "minitest/autorun"
require_relative "../scripts/acat-unified-runtime"

class ACATUnifiedRuntimeTest < Minitest::Test
  def event(overrides = {})
    { "event_id" => "evt-001", "correlation_id" => "corr-001",
      "idempotency_key" => "idem-001", "source" => "github",
      "event_type" => "workflow.completed", "contract_version" => "1.2.0",
      "occurred_at" => "2026-12-14T10:00:00Z",
      "payload" => { "workflow" => "ci", "result" => "success" } }.merge(overrides)
  end

  def plan(e = event, overrides = {})
    ACAT::UnifiedRuntime.plan({ "event" => e, "supported_versions" => ["1.0.0", "1.2.0", "1.3.0"] }.merge(overrides))
  end

  def test_accepts_compatible_event_for_handoff
    r = plan
    assert_equal "accepted_for_handoff", r.dig("handoff", "status")
    assert_equal "1.2.0", r.dig("contract_negotiation", "selected")
    refute r.dig("execution", "external_write")
  end

  def test_selects_highest_compatible_version_not_newer_than_request
    r = plan(event("contract_version" => "1.4.0"))
    assert_equal "1.3.0", r.dig("contract_negotiation", "selected")
  end

  def test_rejects_incompatible_major
    r = plan(event("contract_version" => "2.0.0"))
    assert_equal "quarantined", r.dig("handoff", "status")
    assert_equal "no_compatible_contract_version", r.dig("handoff", "reason")
  end

  def test_duplicate_is_noop
    payload_digest = ACAT::UnifiedRuntime.digest(event["payload"])
    r = plan(event, "prior_idempotency" => { "payload_digest" => payload_digest })
    assert_equal "duplicate", r["idempotency"]
    assert_equal "duplicate_noop", r.dig("handoff", "status")
  end

  def test_same_key_different_payload_is_quarantined
    r = plan(event, "prior_idempotency" => { "payload_digest" => "different" })
    assert_equal "conflict", r["idempotency"]
    assert_equal "quarantined", r.dig("handoff", "status")
  end

  def test_transient_failure_stays_retry_candidate_within_budget
    r = plan(event, "delivery" => { "outcome" => "transient_failure", "attempt" => 2, "max_attempts" => 3 })
    assert_equal "retry_candidate", r.dig("handoff", "status")
  end

  def test_retry_budget_exhaustion_goes_to_dead_letter
    r = plan(event, "delivery" => { "outcome" => "transient_failure", "attempt" => 3, "max_attempts" => 3 })
    assert_equal "dead_letter", r.dig("handoff", "status")
    assert r.dig("dead_letter", "replay_requires_approval")
  end

  def test_permanent_failure_goes_to_dead_letter
    r = plan(event, "delivery" => { "outcome" => "permanent_failure" })
    assert_equal "dead_letter", r.dig("handoff", "status")
  end

  def test_secret_values_never_enter_audit
    r = plan(event("payload" => { "result" => "ok", "api_key" => "synthetic-secret" }))
    refute_includes r.dig("audit").to_json, "synthetic-secret"
    assert r.dig("audit", "secret_fields_excluded")
  end

  def test_rejects_missing_correlation_id
    assert_raises(ArgumentError) { plan(event("correlation_id" => "")) }
  end

  def test_rejects_bad_timestamp
    assert_raises(ArgumentError) { plan(event("occurred_at" => "yesterday")) }
  end

  def test_rejects_bad_version
    assert_raises(ArgumentError) { plan(event("contract_version" => "v1")) }
  end

  def test_deterministic_digest
    assert_equal plan["digest"], plan["digest"]
  end

  def test_execution_is_always_non_mutating
    r = plan
    assert_equal({ "provider_invoked" => false, "network_access" => false,
      "credential_access" => false, "external_write" => false,
      "production_mutation" => false, "automatic_replay" => false }, r["execution"])
  end
end

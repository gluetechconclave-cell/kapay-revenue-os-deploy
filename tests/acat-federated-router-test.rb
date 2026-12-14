# frozen_string_literal: true
require "minitest/autorun"
require_relative "../scripts/acat-federated-router"

class ACATFederatedRouterTest < Minitest::Test
  def provider(id, overrides = {})
    { "id" => id, "status" => "tested", "capabilities" => ["evidence.read"],
      "scopes" => ["repo:read"], "read_only" => true, "cost_class" => "free",
      "evidence_at" => "2026-12-14T10:00:00Z", "latency_ms" => 100 }.merge(overrides)
  end

  def input(providers, overrides = {})
    { "evaluated_at" => "2026-12-14T10:01:00Z",
      "request" => { "capability" => "evidence.read", "scope" => "repo:read",
        "environment" => "preview", "max_evidence_age_seconds" => 1800 },
      "providers" => providers, "event_state" => "healthy" }.merge(overrides)
  end

  def test_selects_eligible_readonly_candidate
    r = ACAT::FederatedRouter.plan(input([provider("gh")]))
    assert_equal "candidate_selected", r.dig("selection", "status")
    assert_equal "gh", r.dig("selection", "provider_id")
    refute r.dig("execution", "provider_invoked")
  end

  def test_free_precedes_existing_quota
    r = ACAT::FederatedRouter.plan(input([provider("quota", "cost_class" => "existing_quota"), provider("free")]))
    assert_equal "free", r.dig("selection", "provider_id")
  end

  def test_fresher_evidence_precedes_latency
    r = ACAT::FederatedRouter.plan(input([
      provider("old", "evidence_at" => "2026-12-14T09:50:00Z", "latency_ms" => 20),
      provider("fresh", "latency_ms" => 300)
    ]))
    assert_equal "fresh", r.dig("selection", "provider_id")
  end

  def test_missing_scope_rejected
    r = ACAT::FederatedRouter.plan(input([provider("bad", "scopes" => [])]))
    assert_includes r.dig("rejected_candidates", 0, "reasons"), "scope_missing"
    assert_equal "no_eligible_provider", r.dig("selection", "status")
  end

  def test_unverified_provider_rejected
    r = ACAT::FederatedRouter.plan(input([provider("unknown", "status" => "observed")]))
    assert_includes r.dig("rejected_candidates", 0, "reasons"), "status_not_verified"
  end

  def test_write_capability_rejected
    r = ACAT::FederatedRouter.plan(input([provider("writer", "read_only" => false)]))
    assert_includes r.dig("rejected_candidates", 0, "reasons"), "not_read_only"
  end

  def test_stale_evidence_rejected
    r = ACAT::FederatedRouter.plan(input([provider("stale", "evidence_at" => "2026-12-14T09:00:00Z")]))
    assert_includes r.dig("rejected_candidates", 0, "reasons"), "stale_evidence"
  end

  def test_duplicate_provider_ids_rejected
    assert_raises(ArgumentError) { ACAT::FederatedRouter.plan(input([provider("same"), provider("same")])) }
  end

  def test_production_routing_rejected
    data = input([provider("gh")])
    data["request"]["environment"] = "production"
    assert_raises(ArgumentError) { ACAT::FederatedRouter.plan(data) }
  end

  def test_unauthorized_event_halts_for_review
    r = ACAT::FederatedRouter.plan(input([provider("gh")], "event_state" => "unauthorized"))
    assert_equal "halt_and_review_permissions", r.dig("recovery", "action")
    assert r.dig("recovery", "approval_required")
  end

  def test_contract_drift_quarantines_candidate
    r = ACAT::FederatedRouter.plan(input([provider("gh")], "event_state" => "contract_drift"))
    assert_equal "quarantine_candidate_and_review_contract", r.dig("recovery", "action")
  end

  def test_transient_failure_is_only_a_candidate
    r = ACAT::FederatedRouter.plan(input([provider("gh")], "event_state" => "transient_failure"))
    assert_equal "bounded_retry_candidate", r.dig("recovery", "action")
    refute r.dig("execution", "provider_invoked")
  end

  def test_unknown_state_holds
    r = ACAT::FederatedRouter.plan(input([provider("gh")], "event_state" => "unknown"))
    assert_equal "hold_and_collect_evidence", r.dig("recovery", "action")
  end

  def test_unknown_environment_rejected
    data = input([provider("gh")])
    data["request"]["environment"] = "staging"
    assert_raises(ArgumentError) { ACAT::FederatedRouter.plan(data) }
  end

  def test_future_evidence_rejected
    r = ACAT::FederatedRouter.plan(input([provider("future", "evidence_at" => "2026-12-14T10:02:00Z")]))
    assert_includes r.dig("rejected_candidates", 0, "reasons"), "future_evidence"
  end

  def test_deterministic_digest
    a = ACAT::FederatedRouter.plan(input([provider("gh")]))
    b = ACAT::FederatedRouter.plan(input([provider("gh")]))
    assert_equal a["digest"], b["digest"]
  end
end

# frozen_string_literal: true
require "minitest/autorun"
require_relative "../scripts/acat-capability-gateway"

class ACATCapabilityGatewayTest < Minitest::Test
  NOW = "2026-12-14T12:00:00Z"
  def provider(id, overrides = {})
    { "provider_id" => id, "status" => "tested", "read_only" => true,
      "cost_class" => "free", "capabilities" => ["github.workflow.read"],
      "scopes" => ["workflow:read"], "evidence_at" => "2026-12-14T11:00:00Z",
      "latency_ms" => 100 }.merge(overrides)
  end
  def task(overrides = {})
    { "task_id" => "task-1", "capability" => "github.workflow.read",
      "required_scopes" => ["workflow:read"], "write" => false }.merge(overrides)
  end
  def build(providers = [provider("gh")], tasks = [task], overrides = {})
    ACAT::CapabilityGateway.build({ "environment" => "preview", "now" => NOW,
      "providers" => providers, "tasks" => tasks }.merge(overrides))
  end

  def test_proposes_best_read_only_candidate
    r = build
    assert_equal "proposed", r.dig("routes", 0, "decision")
    assert_equal "gh", r.dig("routes", 0, "selected_provider")
    assert_equal "not_executed", r.dig("routes", 0, "execution_status")
  end
  def test_free_precedes_existing_quota
    r = build([provider("quota", "cost_class" => "existing_quota"), provider("free")])
    assert_equal "free", r.dig("routes", 0, "selected_provider")
  end
  def test_fresher_evidence_precedes_older
    r = build([provider("old", "evidence_at" => "2026-12-14T09:00:00Z"), provider("fresh")])
    assert_equal "fresh", r.dig("routes", 0, "selected_provider")
  end
  def test_latency_breaks_remaining_tie
    r = build([provider("slow", "latency_ms" => 900), provider("fast", "latency_ms" => 50)])
    assert_equal "fast", r.dig("routes", 0, "selected_provider")
  end
  def test_missing_scope_excludes_provider
    r = build([provider("no-scope", "scopes" => [])])
    assert_equal "unavailable", r.dig("routes", 0, "decision")
  end
  def test_missing_capability_excludes_provider
    r = build([provider("wrong", "capabilities" => ["other"])])
    assert_equal "unavailable", r.dig("routes", 0, "decision")
  end
  def test_stale_evidence_excludes_provider
    r = build([provider("stale", "evidence_at" => "2026-12-10T00:00:00Z")])
    assert_equal "unavailable", r.dig("routes", 0, "decision")
  end
  def test_future_evidence_excludes_provider
    r = build([provider("future", "evidence_at" => "2026-12-15T00:00:00Z")])
    assert_equal "unavailable", r.dig("routes", 0, "decision")
  end
  def test_unconnected_provider_excluded
    r = build([provider("unknown", "status" => "observed")])
    assert_equal "unavailable", r.dig("routes", 0, "decision")
  end
  def test_non_read_only_provider_excluded
    r = build([provider("write-capable", "read_only" => false)])
    assert_equal "unavailable", r.dig("routes", 0, "decision")
  end
  def test_write_task_never_auto_routes
    r = build([provider("gh")], [task("write" => true)])
    assert_equal "approval_required", r.dig("routes", 0, "decision")
    assert_nil r.dig("routes", 0, "selected_provider")
  end
  def test_explicit_approval_keeps_task_unexecuted
    r = build([provider("gh")], [task("approval" => true)])
    assert_equal "approval_required", r.dig("routes", 0, "decision")
  end
  def test_production_environment_rejected
    assert_raises(ArgumentError) { build([], [], "environment" => "production") }
  end
  def test_duplicate_provider_ids_rejected
    assert_raises(ArgumentError) { build([provider("same"), provider("same")]) }
  end
  def test_duplicate_task_ids_rejected
    assert_raises(ArgumentError) { build([provider("gh")], [task, task]) }
  end
  def test_execution_is_always_disabled
    r = build
    assert_equal({ "provider_invoked" => false, "network_access" => false,
      "credential_access" => false, "external_write" => false,
      "production_mutation" => false, "paid_fallback" => false }, r["execution"])
  end
  def test_deterministic_digest
    assert_equal build["digest"], build["digest"]
  end
end

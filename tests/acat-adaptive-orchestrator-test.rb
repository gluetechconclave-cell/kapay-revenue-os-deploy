# frozen_string_literal: true

require "minitest/autorun"
require "json"
require_relative "../scripts/acat-adaptive-orchestrator"

class ACATAdaptiveOrchestratorTest < Minitest::Test
  def input
    {
      "request_id" => "req_demo_001",
      "environment" => "preview",
      "planning_at" => "2026-12-14T06:45:00Z",
      "nodes" => [
        {"id" => "repo", "capability" => "source_control", "depends_on" => []},
        {"id" => "checks", "capability" => "workflow_evidence", "depends_on" => ["repo"]}
      ],
      "providers" => [
        {"id" => "github-main", "provider" => "github", "capabilities" => ["source_control", "workflow_evidence"],
         "status" => "connected", "scopes" => ["source_control", "workflow_evidence"],
         "cost_class" => "free", "read_only" => true, "contract_version" => "1",
         "evidence_observed_at" => "2026-12-14T06:00:00Z"}
      ]
    }
  end

  def test_builds_deterministic_dependency_order_and_provider_route
    first = ACAT::AdaptiveOrchestrator.plan(input)
    second = ACAT::AdaptiveOrchestrator.plan(input)
    assert_equal %w[repo checks], first.fetch("steps").map { |step| step.fetch("node_id") }
    assert_equal "github-main", first.dig("steps", 0, "provider_id")
    assert_equal first, second
    assert_equal "preview_simulation", first.fetch("execution_mode")
  end

  def test_rejects_production_environment
    assert_raises(ACAT::AdaptiveOrchestrator::ContractError) do
      ACAT::AdaptiveOrchestrator.plan(input.merge("environment" => "production"))
    end
  end

  def test_rejects_missing_provider_scope
    data = input
    data["providers"][0]["scopes"] = ["source_control"]
    assert_raises(ACAT::AdaptiveOrchestrator::ContractError) { ACAT::AdaptiveOrchestrator.plan(data) }
  end

  def test_rejects_stale_evidence
    data = input
    data["providers"][0]["evidence_observed_at"] = "2020-01-01T00:00:00Z"
    assert_raises(ACAT::AdaptiveOrchestrator::ContractError) do
      ACAT::AdaptiveOrchestrator.plan(data, now: Time.iso8601("2026-12-14T07:00:00Z"), max_evidence_age_seconds: 3600)
    end
  end

  def test_rejects_dependency_cycle
    data = input
    data["nodes"][0]["depends_on"] = ["checks"]
    assert_raises(ACAT::AdaptiveOrchestrator::ContractError) { ACAT::AdaptiveOrchestrator.plan(data) }
  end

  def test_rejects_unknown_dependency
    data = input
    data["nodes"][1]["depends_on"] = ["missing"]
    assert_raises(ACAT::AdaptiveOrchestrator::ContractError) { ACAT::AdaptiveOrchestrator.plan(data) }
  end

  def test_prefers_connected_free_provider_with_fresh_evidence
    data = input
    data["providers"] << {
      "id" => "github-expensive", "provider" => "github", "capabilities" => ["source_control", "workflow_evidence"],
      "status" => "connected", "scopes" => ["source_control", "workflow_evidence"],
      "cost_class" => "paid", "read_only" => true, "contract_version" => "1",
      "evidence_observed_at" => "2026-12-14T06:30:00Z"
    }
    plan = ACAT::AdaptiveOrchestrator.plan(data, now: Time.iso8601("2026-12-14T06:40:00Z"))
    assert_equal "github-main", plan.dig("steps", 0, "provider_id")
  end

  def test_never_routes_write_capability_in_offline_preview
    data = input
    data["nodes"][0]["capability"] = "publish_message"
    data["providers"][0]["capabilities"] << "publish_message"
    data["providers"][0]["scopes"] << "publish_message"
    assert_raises(ACAT::AdaptiveOrchestrator::ContractError) { ACAT::AdaptiveOrchestrator.plan(data) }
  end

  def test_rejects_duplicate_node_ids
    data = input
    data["nodes"][1]["id"] = "repo"
    assert_raises(ACAT::AdaptiveOrchestrator::ContractError) { ACAT::AdaptiveOrchestrator.plan(data) }
  end

  def test_event_simulator_accepts_replay_and_rejects_payload_conflict
    ledger = ACAT::AdaptiveOrchestrator::EventLedger.new
    event = {"source" => "synthetic", "idempotency_key" => "evt-1", "payload" => {"value" => 1}}
    assert_equal :accepted, ledger.accept!(event)
    assert_equal :duplicate, ledger.accept!(event)
    conflict = event.merge("payload" => {"value" => 2})
    assert_raises(ACAT::AdaptiveOrchestrator::ContractError) { ledger.accept!(conflict) }
  end

  def test_redacts_provider_secrets_from_diagnostic
    output = ACAT::AdaptiveOrchestrator.redact("Authorization: Bearer abc api_key=xyz")
    refute_includes output, "abc"
    refute_includes output, "xyz"
    assert_includes output, "[REDACTED]"
  end
end

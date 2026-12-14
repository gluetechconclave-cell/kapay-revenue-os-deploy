# frozen_string_literal: true

require "minitest/autorun"
require_relative "../scripts/acat-evidence-decision"

class ACATEvidenceDecisionTest < Minitest::Test
  TIME = "2026-12-14T08:00:00Z"
  PROVIDER_RESOURCES = ACAT::EvidenceDecision::EXPECTED_RESOURCES
  SNAPSHOT_ID = "sha256:" + ("a" * 64)

  def snapshot
    evidence = PROVIDER_RESOURCES.flat_map do |provider, resources|
      resources.map do |resource|
        {
          "provider" => provider, "resource" => resource,
          "observed_at" => "2026-12-14T07:00:00Z", "status" => "observed",
          "facts" => {}
        }
      end
    end
    {
      "schema" => "acat.evidence_federation_snapshot", "version" => 1,
      "generated_at" => "2026-12-14T07:00:00Z",
      "snapshot_id" => SNAPSHOT_ID, "evidence" => evidence
    }
  end

  def event(state: "success", id: "b")
    {
      "schema" => "acat.event_observation", "version" => 1,
      "event_name" => "workflow_run", "repository" => "owner/repo",
      "kind" => "workflow_run", "source_id" => "123", "state" => state,
      "facts" => { "source_timestamp" => "2026-12-14T07:59:00Z" },
      "observed_at" => "2026-12-14T08:00:00Z",
      "event_id" => "sha256:" + (id * 64)[0, 64]
    }
  end

  def input
    { "evaluated_at" => TIME, "snapshot" => snapshot, "events" => [] }
  end

  def test_complete_fresh_evidence_is_monitor_only
    report = ACAT::EvidenceDecision.evaluate(input)
    assert_equal "monitor", report["decision_status"]
    assert_equal "fresh", report["evidence_status"]
    assert_equal 0, report["recommendations"].length
    assert_equal false, report.dig("execution", "provider_actions")
  end

  def test_missing_provider_resources_are_unknown_not_healthy
    data = input
    data["snapshot"]["evidence"].reject! { |item| item["provider"] == "supabase" }
    report = ACAT::EvidenceDecision.evaluate(data)
    assert_equal "unknown", report["decision_status"]
    assert_equal "partial", report["evidence_status"]
    assert_equal %w[edge_functions migrations project schema], report.dig("coverage", "supabase", "missing_resources").sort
  end

  def test_stale_evidence_requires_refresh_recommendation
    data = input
    data["snapshot"]["evidence"][0]["observed_at"] = "2026-12-10T00:00:00Z"
    report = ACAT::EvidenceDecision.evaluate(data)
    assert_equal "action_required", report["decision_status"]
    assert_equal "stale", report["evidence_status"]
    assert_includes report["recommendations"].map { |item| item["code"] }, "refresh_stale_evidence"
  end

  def test_failure_event_creates_review_signal_not_action
    data = input
    data["events"] = [event(state: "failure")]
    report = ACAT::EvidenceDecision.evaluate(data)
    assert_equal "action_required", report["decision_status"]
    assert_equal 1, report.dig("event_summary", "failure_signal_count")
    assert_equal false, report.dig("event_summary", "signals", 0, "automatic_action")
  end

  def test_success_event_does_not_create_failure_signal
    data = input
    data["events"] = [event]
    report = ACAT::EvidenceDecision.evaluate(data)
    assert_equal "monitor", report["decision_status"]
    assert_equal 0, report.dig("event_summary", "failure_signal_count")
    assert_equal [60], report.dig("freshness", "delivery_lag_seconds")
  end

  def test_duplicate_event_ids_are_rejected
    data = input
    data["events"] = [event, event]
    assert_raises(ACAT::EvidenceDecision::ContractError) { ACAT::EvidenceDecision.evaluate(data) }
  end

  def test_future_event_timestamp_is_rejected
    data = input
    e = event
    e["observed_at"] = "2026-12-14T08:00:01Z"
    data["events"] = [e]
    assert_raises(ACAT::EvidenceDecision::ContractError) { ACAT::EvidenceDecision.evaluate(data) }
  end

  def test_future_source_timestamp_is_rejected
    data = input
    e = event
    e["facts"]["source_timestamp"] = "2026-12-14T08:00:01Z"
    data["events"] = [e]
    assert_raises(ACAT::EvidenceDecision::ContractError) { ACAT::EvidenceDecision.evaluate(data) }
  end

  def test_unsupported_provider_resource_is_rejected
    data = input
    data["snapshot"]["evidence"][0]["provider"] = "unknown"
    assert_raises(ACAT::EvidenceDecision::ContractError) { ACAT::EvidenceDecision.evaluate(data) }
  end

  def test_report_identity_is_deterministic
    a = ACAT::EvidenceDecision.evaluate(input)
    b = ACAT::EvidenceDecision.evaluate(input)
    assert_equal a["report_id"], b["report_id"]
  end
end

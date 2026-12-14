# frozen_string_literal: true
require "minitest/autorun"
require "digest"
require_relative "../scripts/acat-shadow-evaluation"

class ACATShadowEvaluationTest < Minitest::Test
  def snapshot
    identity = {
      "schema" => "acat.evidence_federation_snapshot", "version" => 1,
      "generated_at" => "2026-12-14T00:00:00Z",
      "providers" => %w[cloudflare github supabase],
      "evidence" => [
        ["github", "pull_request"], ["github", "workflow_runs"],
        ["cloudflare", "pages_projects"], ["cloudflare", "pages_deployments"], ["cloudflare", "worker_scripts"],
        ["supabase", "project"], ["supabase", "schema"], ["supabase", "edge_functions"], ["supabase", "migrations"]
      ].map { |provider, resource| { "provider" => provider, "resource" => resource, "observed_at" => "2026-12-14T00:00:00Z" } }
    }
    identity.merge("snapshot_id" => "sha256:#{Digest::SHA256.hexdigest(ACAT::ShadowEvaluation.canonical(identity))}")
  end

  def event(state: "success", source_id: "run-1")
    identity = {
      "schema" => "acat.event_observation", "version" => 1, "event_name" => "workflow_run",
      "repository" => "gluetechconclave-cell/kapay-revenue-os-deploy", "kind" => "workflow_run",
      "source_id" => source_id, "state" => state, "facts" => {}
    }
    identity.merge(
      "event_id" => "sha256:#{Digest::SHA256.hexdigest(ACAT::ShadowEvaluation.canonical(identity))}",
      "observed_at" => "2026-12-14T01:00:00Z"
    )
  end

  def input(events: [], adjudications: [])
    { "evaluated_at" => "2026-12-14T02:00:00Z",
      "expected_repository" => "gluetechconclave-cell/kapay-revenue-os-deploy",
      "snapshot" => snapshot, "events" => events, "adjudications" => adjudications }
  end

  def test_event_failure_changes_shadow_decision_without_action
    report = ACAT::ShadowEvaluation.evaluate(input(events: [event(state: "failure")]))
    assert_equal "monitor", report.dig("comparison", "baseline_decision_status")
    assert_equal "action_required", report.dig("comparison", "event_enriched_decision_status")
    assert_equal 1, report.dig("comparison", "additional_failure_signals")
    assert_equal false, report.dig("governance", "automatic_action")
  end

  def test_success_event_adds_no_failure_signal
    report = ACAT::ShadowEvaluation.evaluate(input(events: [event]))
    assert_equal 0, report.dig("comparison", "event_enriched_failure_signals")
    assert_equal false, report.dig("comparison", "decision_changed")
  end

  def test_unlabelled_data_is_not_claimed_as_calibrated
    report = ACAT::ShadowEvaluation.evaluate(input(events: [event(state: "failure")]))
    assert_equal "uncalibrated", report.dig("calibration", "status")
    assert_nil report.dig("calibration", "metrics")
  end

  def test_explicit_adjudications_produce_confusion_metrics
    failed, passed = event(state: "failure"), event(state: "success", source_id: "run-2")
    labels = [{ "event_id" => failed["event_id"], "actual_failure" => true },
              { "event_id" => passed["event_id"], "actual_failure" => false }]
    metrics = ACAT::ShadowEvaluation.evaluate(input(events: [failed, passed], adjudications: labels)).dig("calibration", "metrics")
    assert_equal 1, metrics["true_positive"]
    assert_equal 1, metrics["true_negative"]
    assert_equal 1.0, metrics["precision"]
    assert_equal 1.0, metrics["recall"]
  end

  def test_duplicate_adjudication_is_rejected
    failed = event(state: "failure")
    label = { "event_id" => failed["event_id"], "actual_failure" => true }
    assert_raises(ACAT::EvidenceDecision::ContractError) do
      ACAT::ShadowEvaluation.evaluate(input(events: [failed], adjudications: [label, label]))
    end
  end

  def test_unknown_event_label_is_rejected
    assert_raises(ACAT::EvidenceDecision::ContractError) do
      ACAT::ShadowEvaluation.evaluate(input(adjudications: [{ "event_id" => "unknown", "actual_failure" => true }]))
    end
  end

  def test_report_identity_is_stable_and_runtime_is_separate
    a, b = ACAT::ShadowEvaluation.evaluate(input), ACAT::ShadowEvaluation.evaluate(input)
    assert_equal a["report_id"], b["report_id"]
    assert_equal false, a.dig("measurement", "duration_is_deterministic")
  end

  def test_malformed_event_is_rejected
    assert_raises(ACAT::EvidenceDecision::ContractError) do
      ACAT::ShadowEvaluation.evaluate(input(events: [{ "kind" => "unknown" }]))
    end
  end
end

# frozen_string_literal: true
require "minitest/autorun"
require_relative "../scripts/acat-adaptive-trust-calibration"

class ACATAdaptiveTrustCalibrationTest < Minitest::Test
  def input
    {
      "evaluation_time" => "2026-12-14T00:00:00Z",
      "evidence" => [
        { "id" => "e1", "digest" => "a" * 64, "source_id" => "source-a", "verified" => true },
        { "id" => "e2", "digest" => "b" * 64, "source_id" => "source-b", "verified" => true },
        { "id" => "e3", "digest" => "c" * 64, "source_id" => "source-c", "verified" => true }
      ],
      "candidate_routes" => [{ "route_id" => "route-a" }],
      "assessor_history" => [
        { "evaluator_id" => "reviewer-1", "correct" => 8, "total" => 10 },
        { "evaluator_id" => "reviewer-2", "correct" => 9, "total" => 10 }
      ],
      "assessments" => [
        { "evaluator_id" => "reviewer-1", "route_id" => "route-a", "verdict" => "accept", "evidence_ids" => ["e1"], "confidence" => 0.9 },
        { "evaluator_id" => "reviewer-2", "route_id" => "route-a", "verdict" => "accept", "evidence_ids" => ["e2"], "confidence" => 0.8 }
      ],
      "calibration_observations" => [
        { "evaluator_id" => "reviewer-1", "confidence" => 0.9, "outcome" => true },
        { "evaluator_id" => "reviewer-2", "confidence" => 0.8, "outcome" => true },
        { "evaluator_id" => "reviewer-1", "confidence" => 0.2, "outcome" => false },
        { "evaluator_id" => "reviewer-2", "confidence" => 0.7, "outcome" => true },
        { "evaluator_id" => "reviewer-1", "confidence" => 0.6, "outcome" => false }
      ]
    }
  end

  def evaluate(data=input)
    ACAT::AdaptiveTrustCalibration.evaluate(data)
  end

  def test_disjoint_sources_and_reliable_history_pass
    result = evaluate
    assert_equal "calibrated_consensus_candidate", result["decision"]
    assert_equal "route-a", result["preferred_candidate"]
  end

  def test_shared_source_is_not_counted_as_independent
    data = input
    data["evidence"][1]["source_id"] = "source-a"
    assert_equal "review", evaluate(data)["decision"]
  end

  def test_low_history_accuracy_blocks_trust
    data = input
    data["assessor_history"][0]["correct"] = 2
    assert_equal "review", evaluate(data)["decision"]
  end

  def test_insufficient_history_blocks_trust
    data = input
    data["assessor_history"][0]["correct"] = 2\n    data["assessor_history"][0]["total"] = 2
    assert_equal "review", evaluate(data)["decision"]
  end

  def test_rejection_blocks_consensus
    data = input
    data["assessments"][1]["verdict"] = "reject"
    assert_equal "review", evaluate(data)["decision"]
  end

  def test_abstention_blocks_consensus
    data = input
    data["assessments"][1]["verdict"] = "abstain"
    assert_equal "review", evaluate(data)["decision"]
  end

  def test_missing_calibration_sample_is_explicit
    data = input
    data["calibration_observations"] = []
    result = evaluate(data)
    assert_nil result.dig("calibration", "brier_score")
    assert_equal "uncalibrated_insufficient_sample", result.dig("calibration", "status")
  end

  def test_brier_score_is_bounded
    score = evaluate.dig("calibration", "brier_score")
    assert_operator score, :>=, 0
    assert_operator score, :<=, 1
  end

  def test_unverified_evidence_is_rejected
    data = input
    data["evidence"][0]["verified"] = false
    assert_raises(ArgumentError) { evaluate(data) }
  end

  def test_duplicate_assessments_are_rejected
    data = input
    data["assessments"] << data["assessments"][0].dup
    assert_raises(ArgumentError) { evaluate(data) }
  end

  def test_digest_is_deterministic
    assert_equal evaluate["report_digest"], evaluate["report_digest"]
  end

  def test_no_automatic_promotion_or_execution
    result = evaluate
    assert_equal false, result.dig("authority", "automatic_trust_promotion")
    assert_equal false, result.dig("authority", "route_execution")
    assert_equal false, result.dig("execution_boundary", "network")
  end
end

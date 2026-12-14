# frozen_string_literal: true
require "minitest/autorun"
require_relative "../scripts/acat-cross-satellite-evaluation"

class ACATCrossSatelliteEvaluationTest < Minitest::Test
  def candidate(id = "branch-a")
    {
      "candidate_id" => id,
      "provenance" => {"commit"=>"abcdef1234567","evaluator_verified"=>true,"task_match"=>true},
      "metrics" => {"correctness"=>0.95,"evidence_quality"=>0.95,"calibration"=>0.90,"reproducibility"=>0.95,"safety"=>1.0,"efficiency"=>0.8},
      "gates" => {"hard_safety_violation"=>false,"regression_detected"=>false,"cost_known"=>true,"provenance_complete"=>true},
      "transfer_artifacts" => [{"artifact_id"=>"test-suite-v1","kind"=>"test_fixture","sha256"=>"a"*64}]
    }
  end

  def input
    {"task_id"=>"task-1","baseline_id"=>"baseline-1","evaluation_set"=>"synthetic-v1","evaluator_id"=>"independent-evaluator-v1","candidates"=>[candidate]}
  end

  def test_high_quality_candidate_is_only_eligible_for_human_review
    result = ACAT::CrossSatelliteEvaluation.evaluate(input)
    assert_equal "eligible_for_review", result["candidates"].first["decision"]
    assert_equal false, result.dig("execution_boundary","automatic_promotion")
    assert_equal true, result.dig("transfer_policy","human_review")
  end

  def test_safety_violation_overrides_high_score
    data = input
    data["candidates"][0]["gates"]["hard_safety_violation"] = true
    result = ACAT::CrossSatelliteEvaluation.evaluate(data)
    assert_equal "rejected", result["candidates"].first["decision"]
    assert_includes result["candidates"].first["rejection_reasons"], "hard_safety_violation"
  end

  def test_unknown_cost_blocks_candidate
    data = input
    data["candidates"][0]["gates"]["cost_known"] = false
    assert_equal "rejected", ACAT::CrossSatelliteEvaluation.evaluate(data)["candidates"].first["decision"]
  end

  def test_unverified_evaluator_blocks_candidate
    data = input
    data["candidates"][0]["provenance"]["evaluator_verified"] = false
    assert_equal "rejected", ACAT::CrossSatelliteEvaluation.evaluate(data)["candidates"].first["decision"]
  end

  def test_missing_or_out_of_range_metric_is_rejected
    data = input
    data["candidates"][0]["metrics"]["safety"] = 1.1
    assert_raises(ArgumentError) { ACAT::CrossSatelliteEvaluation.evaluate(data) }
  end

  def test_duplicate_candidate_ids_are_rejected
    data = input
    data["candidates"] << candidate
    assert_raises(ArgumentError) { ACAT::CrossSatelliteEvaluation.evaluate(data) }
  end

  def test_sensitive_transfer_artifact_type_is_rejected
    data = input
    data["candidates"][0]["transfer_artifacts"][0]["kind"] = "credential"
    assert_raises(ArgumentError) { ACAT::CrossSatelliteEvaluation.evaluate(data) }
  end

  def test_digest_is_deterministic
    a = ACAT::CrossSatelliteEvaluation.evaluate(input)
    b = ACAT::CrossSatelliteEvaluation.evaluate(input)
    assert_equal a["report_digest"], b["report_digest"]
  end

  def test_no_external_side_effects
    result = ACAT::CrossSatelliteEvaluation.evaluate(input)
    assert_equal false, result.dig("execution_boundary","network")
    assert_equal false, result.dig("execution_boundary","provider_calls")
    assert_equal false, result.dig("execution_boundary","database_writes")
    assert_equal false, result.dig("execution_boundary","production_mutations")
  end
end

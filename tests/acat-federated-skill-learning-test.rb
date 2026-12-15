# frozen_string_literal: true
require "minitest/autorun"
require "json"
require_relative "../scripts/acat-federated-skill-learning"
class ACATFederatedSkillLearningTest < Minitest::Test
  E=ACATFederatedSkillLearning
  def fixture;JSON.parse(File.read(File.expand_path("fixtures/acat-federated-skill-learning-valid.json",__dir__)));end
  def test_valid_candidate_is_review_only;r=E.evaluate(fixture);assert_equal "skill_candidate_eligible_for_human_review",r["decision"];assert_equal true,r.dig("authority","human_review_required");assert_equal false,r.dig("authority","skill_promoted");end
  def test_digest_is_deterministic;assert_equal E.evaluate(fixture)["report_digest"],E.evaluate(fixture)["report_digest"];end
  def test_unsupported_artifact_quarantines;x=fixture;x["candidate"]["artifact_type"]="model_weights";assert_equal "quarantine",E.evaluate(x)["decision"];end
  def test_bad_digest_quarantines;x=fixture;x["candidate"]["artifact_digest"]="sha256:bad";assert_equal "quarantine",E.evaluate(x)["decision"];end
  def test_train_holdout_dataset_leakage_quarantines;x=fixture;x["cohorts"]["holdout"]["dataset_id"]=x["cohorts"]["train"]["dataset_id"];assert_equal "quarantine",E.evaluate(x)["decision"];end
  def test_record_overlap_quarantines;x=fixture;x["cohorts"]["holdout"]["record_ids"]<<"tr-1";assert_equal "quarantine",E.evaluate(x)["decision"];end
  def test_missing_metric_holds;x=fixture;x["metrics"].delete("factual_accuracy");assert_equal "hold",E.evaluate(x)["decision"];end
  def test_improvement_below_threshold_holds;x=fixture;x["metrics"]["task_success_rate"]["candidate_holdout"]=0.73;assert_equal "hold",E.evaluate(x)["decision"];end
  def test_factual_accuracy_regression_holds;x=fixture;x["metrics"]["factual_accuracy"]["candidate_holdout"]=0.90;assert_equal "hold",E.evaluate(x)["decision"];end
  def test_calibration_regression_holds;x=fixture;x["metrics"]["calibration_error"]["candidate_holdout"]=0.09;assert_equal "hold",E.evaluate(x)["decision"];end
  def test_latency_regression_holds;x=fixture;x["metrics"]["latency_ms"]["candidate_holdout"]=900;assert_equal "hold",E.evaluate(x)["decision"];end
  def test_cost_regression_holds;x=fixture;x["metrics"]["cost_per_task"]["candidate_holdout"]=0.02;assert_equal "hold",E.evaluate(x)["decision"];end
  def test_missing_test_attestation_holds;x=fixture;x["validation"]["adversarial_tests_passed"]=false;assert_equal "hold",E.evaluate(x)["decision"];end
  def test_human_review_cannot_be_disabled;x=fixture;x["human_review_required"]=false;assert_equal "hold",E.evaluate(x)["decision"];end
end

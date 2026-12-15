# frozen_string_literal: true
require "minitest/autorun"
require "json"
require_relative "../scripts/acat-federated-meta-learning-calibration"
class FederatedMetaLearningCalibrationTest < Minitest::Test
 E=ACAT::FederatedMetaLearningCalibration
 def fixture;JSON.parse(File.read(File.expand_path("fixtures/acat-federated-meta-learning-calibration-valid.json",__dir__)));end
 def test_valid_policy_is_review_only
  r=E.evaluate(fixture);assert_equal "adaptive_strategy_policy_valid_for_human_review",r["decision"]
  assert_equal({"general"=>"careful"},r["proposed_policy"]);assert r["cohort_results"][0]["guardrails"]["passed"]
  refute r["authority"]["runtime_route_changed"]
 end
 def test_deterministic;assert_equal E.evaluate(fixture),E.evaluate(fixture);end
 def test_duplicate_pair_quarantines;x=fixture;x["observations"]<<x["observations"][0].dup;assert_equal "quarantine",E.evaluate(x)["decision"];end
 def test_incomplete_coverage_quarantines;x=fixture;x["observations"].pop;assert_equal "quarantine",E.evaluate(x)["decision"];end
 def test_split_collision_quarantines;x=fixture;x["observations"][0]["split"]="holdout";assert_equal "quarantine",E.evaluate(x)["decision"];end
 def test_ambiguous_frontier_holds
  x=fixture;x["observations"].select{|r|r["split"]=="train"&&r["strategy_id"]=="slow"}.each{|r|r["outcome"]["latency_ms"]=10;r["outcome"]["cost_microunits"]=10}
  assert_equal "hold",E.evaluate(x)["decision"]
 end
 def test_holdout_regression_holds
  x=fixture;x["observations"].select{|r|r["split"]=="holdout"&&r["strategy_id"]=="careful"}.each{|r|r["outcome"]["correct"]=false;r["outcome"]["confidence"]=0.1}
  assert_equal "hold",E.evaluate(x)["decision"]
 end
 def test_invalid_confidence_quarantines;x=fixture;x["observations"][0]["outcome"]["confidence"]=1.5;assert_equal "quarantine",E.evaluate(x)["decision"];end
 def test_missing_provenance_holds;x=fixture;x["observations"][0]["source_ids"]=[];assert_equal "hold",E.evaluate(x)["decision"];end
end

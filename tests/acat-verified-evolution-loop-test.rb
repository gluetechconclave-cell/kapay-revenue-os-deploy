# frozen_string_literal: true
require "minitest/autorun"
require "json"
require_relative "../scripts/acat-verified-evolution-loop"
class VerifiedEvolutionLoopTest < Minitest::Test
 E=ACAT::VerifiedEvolutionLoop
 def fixture;JSON.parse(File.read(File.expand_path("fixtures/acat-verified-evolution-loop-valid.json",__dir__)));end
 def test_valid_candidate_is_review_only
  r=E.evaluate(fixture);assert_equal "evolution_candidate_valid_for_human_review",r["decision"]
  assert_equal({"general"=>"careful"},r["proposed_strategy_policy"])
  assert r["cohort_results"][0]["guardrail_deltas"]["passed"]
  refute r["authority"]["model_updated"]
 end
 def test_deterministic_report;assert_equal E.evaluate(fixture),E.evaluate(fixture);end
 def test_duplicate_pair_quarantines
  x=fixture;x["observations"]<<x["observations"][0].dup;assert_equal "quarantine",E.evaluate(x)["decision"]
 end
 def test_split_collision_quarantines
  x=fixture;x["observations"][0]["split"]="holdout";assert_equal "quarantine",E.evaluate(x)["decision"]
 end
 def test_incomplete_strategy_coverage_quarantines
  x=fixture;x["observations"].pop;assert_equal "quarantine",E.evaluate(x)["decision"]
 end
 def test_ambiguous_pareto_frontier_holds
  x=fixture
  x["observations"].select{|r|r["split"]=="train"&&r["strategy_id"]=="slow"}.each{|r|r["outcome"]["latency_ms"]=80;r["outcome"]["cost_microunits"]=80}
  assert_equal "hold",E.evaluate(x)["decision"]
 end
 def test_holdout_regression_holds
  x=fixture
  x["observations"].select{|r|r["split"]=="holdout"&&r["strategy_id"]=="careful"}.each{|r|r["outcome"]["correct"]=false;r["outcome"]["confidence"]=0.1}
  assert_equal "hold",E.evaluate(x)["decision"]
 end
 def test_invalid_confidence_quarantines
  x=fixture;x["observations"][0]["outcome"]["confidence"]=1.5;assert_equal "quarantine",E.evaluate(x)["decision"]
 end
 def test_missing_provenance_holds
  x=fixture;x["observations"][0]["source_ids"]=[];assert_equal "hold",E.evaluate(x)["decision"]
 end
 def test_minimum_sample_floor_holds
  x=fixture;x["manifest"]["minimum_holdout_cases_per_cohort"]=10;assert_equal "hold",E.evaluate(x)["decision"]
 end
 def test_baseline_strategy_must_be_registered
  x=fixture;x["baseline_policy"]["general"]="unregistered";assert_equal "quarantine",E.evaluate(x)["decision"]
 end
 def test_authority_flags_never_enable
  a=E.evaluate(fixture)["authority"]
  %w[model_updated prompt_changed policy_changed runtime_route_changed provider_invoked task_dispatched memory_written database_written trust_changed permissions_changed budget_changed production_mutation merge_authorized deployment_authorized].each{|k|refute a[k]}
  assert_equal true,a["human_review_required"]
 end
 def test_schema_authority_contract_matches_report
  schema=JSON.parse(File.read(File.expand_path("../docs/schemas/acat-verified-evolution-loop-report.schema.json",__dir__)))
  authority=schema.dig("properties","authority")
  assert_equal false,authority.dig("properties","model_updated","const")
  assert_equal true,authority.dig("properties","human_review_required","const")
  assert_equal false,authority.dig("additionalProperties")
 end
end

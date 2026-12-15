# frozen_string_literal: true
require "minitest/autorun"
require_relative "../scripts/acat-adaptive-cognitive-orchestration"
class AdaptiveCognitiveOrchestrationTest < Minitest::Test
 E=ACAT::AdaptiveCognitiveOrchestration
 def fixture
  d="sha256:#{'a'*64}"
  {"manifest"=>{"orchestration_id"=>"orch-63","policy_digest"=>d,"idempotency_key"=>"orch:63:abc","budget_ceiling"=>20,"latency_ceiling_ms"=>4000},
   "tasks"=>[{"task_id"=>"research","required_capabilities"=>["research"],"data_classification"=>"internal","dependencies"=>[],"deadline_ms"=>2000},
    {"task_id"=>"verify","required_capabilities"=>["verification"],"data_classification"=>"internal","dependencies"=>["research"],"deadline_ms"=>2000}],
   "satellites"=>[
    {"satellite_id"=>"research-a","status"=>"active","capabilities"=>["research"],"max_classification"=>"confidential","trust_attestation_digest"=>d,"health_evidence_digest"=>d,"benchmark_digest"=>d,"quality_score"=>0.95,"latency_ms"=>800,"cost_units"=>5},
    {"satellite_id"=>"verify-a","status"=>"active","capabilities"=>["verification"],"max_classification"=>"confidential","trust_attestation_digest"=>d,"health_evidence_digest"=>d,"benchmark_digest"=>d,"quality_score"=>0.94,"latency_ms"=>700,"cost_units"=>4}]}
 end
 def test_valid_plan_is_proposal_only
  r=E.evaluate(fixture);assert_equal "route_proposal_ready_for_human_review",r["decision"];assert_equal %w[research verify],r["dependency_order"]
  assert_equal 2,r["route_proposals"].length;assert_equal "proposal_only_not_dispatched",r["route_proposals"][0]["status"]
 end
 def test_report_is_deterministic;assert_equal E.evaluate(fixture)["report_digest"],E.evaluate(fixture)["report_digest"];end
 def test_missing_capability_holds
  x=fixture;x["satellites"].reject!{|s|s["satellite_id"]=="verify-a"};assert_equal "hold",E.evaluate(x)["decision"]
 end
 def test_classification_ceiling_holds
  x=fixture;x["tasks"][0]["data_classification"]="restricted";assert_equal "hold",E.evaluate(x)["decision"]
 end
 def test_equal_pareto_frontier_holds
  x=fixture;x["satellites"]<<x["satellites"][0].merge("satellite_id"=>"research-b");assert_equal "hold",E.evaluate(x)["decision"]
 end
 def test_dominated_candidate_is_excluded
  x=fixture;x["satellites"]<<x["satellites"][0].merge("satellite_id"=>"research-weak","quality_score"=>0.7,"latency_ms"=>1200,"cost_units"=>8)
  r=E.evaluate(x);assert_equal "research-a",r["route_proposals"].find{|p|p["task_id"]=="research"}["satellite_id"]
 end
 def test_dependency_cycle_quarantines
  x=fixture;x["tasks"][0]["dependencies"]=["verify"];assert_equal "quarantine",E.evaluate(x)["decision"]
 end
 def test_unknown_dependency_quarantines
  x=fixture;x["tasks"][0]["dependencies"]=["missing"];assert_equal "quarantine",E.evaluate(x)["decision"]
 end
 def test_duplicate_task_id_quarantines
  x=fixture;x["tasks"]<<x["tasks"][0].dup;assert_equal "quarantine",E.evaluate(x)["decision"]
 end
 def test_duplicate_satellite_id_quarantines
  x=fixture;x["satellites"]<<x["satellites"][0].dup;assert_equal "quarantine",E.evaluate(x)["decision"]
 end
 def test_budget_ceiling_holds
  x=fixture;x["manifest"]["budget_ceiling"]=2;assert_equal "hold",E.evaluate(x)["decision"]
 end
 def test_latency_ceiling_holds
  x=fixture;x["manifest"]["latency_ceiling_ms"]=100;assert_equal "hold",E.evaluate(x)["decision"]
 end
 def test_expired_or_inactive_satellite_not_selected
  x=fixture;x["satellites"][0]["status"]="disabled";assert_equal "hold",E.evaluate(x)["decision"]
 end
 def test_invalid_attestation_digest_quarantines
  x=fixture;x["satellites"][0]["trust_attestation_digest"]="unsigned";assert_equal "quarantine",E.evaluate(x)["decision"]
 end
 def test_invalid_input_quarantines
  assert_equal "quarantine",E.evaluate(nil)["decision"]
 end
 def test_authority_flags_always_false
  a=E.evaluate(fixture)["authority"];%w[route_changed provider_invoked task_dispatched event_dispatched memory_written database_written credentials_accessed trust_changed permissions_changed budget_changed production_mutation execution_authorized].each{|k|refute a[k]}
 end
end

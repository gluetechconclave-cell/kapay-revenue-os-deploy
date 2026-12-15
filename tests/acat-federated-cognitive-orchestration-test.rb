# frozen_string_literal: true
require "minitest/autorun"
require_relative "../scripts/acat-federated-cognitive-orchestration"
class FederatedCognitiveOrchestrationTest < Minitest::Test
 E=ACAT::FederatedCognitiveOrchestration
 def fixture
  d="sha256:#{'a'*64}"
  {"manifest"=>{"orchestration_id"=>"orch-001","policy_digest"=>d,"idempotency_key"=>"orch:001",
    "budget_ceiling"=>20,"max_latency_ms"=>5000},
   "tasks"=>[{"task_id"=>"research","required_capabilities"=>["research"],"data_classification"=>"internal","dependencies"=>[],"deadline_ms"=>3000},
    {"task_id"=>"verify","required_capabilities"=>["verification"],"data_classification"=>"internal","dependencies"=>["research"],"deadline_ms"=>3000}],
   "satellites"=>[
    {"satellite_id"=>"research-1","status"=>"active","capabilities"=>["research"],"max_classification"=>"confidential",
     "trust_attestation_digest"=>d,"health_evidence_digest"=>d,"benchmark_report_digest"=>d,"quality_score"=>0.95,"latency_ms"=>900,"cost_units"=>5},
    {"satellite_id"=>"verify-1","status"=>"active","capabilities"=>["verification"],"max_classification"=>"confidential",
     "trust_attestation_digest"=>d,"health_evidence_digest"=>d,"benchmark_report_digest"=>d,"quality_score"=>0.94,"latency_ms"=>700,"cost_units"=>4}
   ]}
 end
 def test_valid_graph_produces_proposal_only
  r=E.evaluate(fixture);assert_equal "route_proposal_ready_for_human_review",r["decision"]
  assert_equal 2,r["route_proposals"].length
  assert_equal ["research","verify"],r["execution_order"]
  assert_equal "proposal_only_not_dispatched",r["route_proposals"][0]["status"]
  refute r["authority"]["task_dispatched"]
 end
 def test_deterministic;assert_equal E.evaluate(fixture)["report_digest"],E.evaluate(fixture)["report_digest"];end
 def test_missing_capability_holds
  x=fixture;x["satellites"].reject!{|s|s["satellite_id"]=="verify-1"}
  assert_equal "hold",E.evaluate(x)["decision"]
 end
 def test_classification_leakage_is_not_routed
  x=fixture;x["tasks"][0]["data_classification"]="restricted"
  assert_equal "hold",E.evaluate(x)["decision"]
 end
 def test_pareto_tie_holds
  x=fixture;x["satellites"]<<x["satellites"][0].merge("satellite_id"=>"research-2")
  assert_equal "hold",E.evaluate(x)["decision"]
 end
 def test_dominated_candidate_is_excluded
  x=fixture;x["satellites"]<<x["satellites"][0].merge("satellite_id"=>"research-weak","quality_score"=>0.8,"latency_ms"=>1200,"cost_units"=>8)
  r=E.evaluate(x);assert_equal "route_proposal_ready_for_human_review",r["decision"]
  assert_equal ["research-1"],r["route_proposals"].find{|p|p["task_id"]=="research"}["satellite_id"].then{|v|[v]}
 end
 def test_dependency_cycle_quarantines
  x=fixture;x["tasks"][0]["dependencies"]=["verify"]
  assert_equal "quarantine",E.evaluate(x)["decision"]
 end
 def test_unknown_dependency_quarantines
  x=fixture;x["tasks"][0]["dependencies"]=["missing"]
  assert_equal "quarantine",E.evaluate(x)["decision"]
 end
 def test_budget_exceeded_holds
  x=fixture;x["manifest"]["budget_ceiling"]=2
  assert_equal "hold",E.evaluate(x)["decision"]
 end
 def test_duplicate_satellite_identity_quarantines
  x=fixture;x["satellites"]<<x["satellites"][0].dup
  assert_equal "quarantine",E.evaluate(x)["decision"]
 end
 def test_authority_never_enabled
  a=E.evaluate(fixture)["authority"]
  %w[task_dispatched provider_invoked event_dispatched memory_written database_written runtime_route_changed trust_changed permissions_changed budget_changed production_mutation execution_authorized].each{|k|refute a[k]}
 end
end

# frozen_string_literal: true
require "minitest/autorun"
require_relative "../scripts/acat-cognitive-capability-graph"
class ACATCognitiveCapabilityGraphTest < Minitest::Test
  def ev(id="e1", overrides={})
    {"id"=>id,"source"=>"github","digest"=>"b"*64,"verified"=>true}.merge(overrides)
  end
  def cap(id="research", overrides={})
    {"id"=>id,"status"=>"verified","evidence_ids"=>["e1"]}.merge(overrides)
  end
  def data
    {"evaluation_time"=>"2026-12-14T00:00:00Z","capabilities"=>[cap],"evidence"=>[ev],"dependencies"=>[]}
  end
  def run_graph(d=data)
    ACAT::CognitiveCapabilityGraph.evaluate(d)
  end
  def test_verified_provenance_is_eligible
    r=run_graph
    assert_equal true,r["capabilities"][0]["eligible"]
    assert_equal 1,r.dig("summary","eligible")
  end
  def test_candidate_is_not_eligible
    d={"evaluation_time"=>"2026-12-14T00:00:00Z","capabilities"=>[cap("x",{"status"=>"candidate"})],"evidence"=>[ev],"dependencies"=>[]}
    assert_equal false,run_graph(d)["capabilities"][0]["eligible"]
  end
  def test_unverified_evidence_is_not_eligible
    d={"evaluation_time"=>"2026-12-14T00:00:00Z","capabilities"=>[cap],"evidence"=>[ev("e1",{"verified"=>false})],"dependencies"=>[]}
    assert_equal false,run_graph(d)["capabilities"][0]["eligible"]
  end
  def test_missing_provenance_is_not_eligible
    d={"evaluation_time"=>"2026-12-14T00:00:00Z","capabilities"=>[cap("x",{"evidence_ids"=>[]})],"evidence"=>[],"dependencies"=>[]}
    assert_equal false,run_graph(d)["capabilities"][0]["eligible"]
  end
  def test_duplicate_capability_rejected
    d=data; d["capabilities"] << cap
    assert_raises(ArgumentError){run_graph(d)}
  end
  def test_dangling_dependency_rejected
    d=data; d["dependencies"]=[{"capability_id"=>"research","requires"=>"missing"}]
    assert_raises(ArgumentError){run_graph(d)}
  end
  def test_cycle_rejected
    d={"evaluation_time"=>"2026-12-14T00:00:00Z","capabilities"=>[cap("a"),cap("b")],"evidence"=>[ev],"dependencies"=>[{"capability_id"=>"a","requires"=>"b"},{"capability_id"=>"b","requires"=>"a"}]}
    assert_raises(ArgumentError){run_graph(d)}
  end
  def test_blocked_prerequisite_blocks_dependent
    d={"evaluation_time"=>"2026-12-14T00:00:00Z","capabilities"=>[cap("a",{"status"=>"blocked"}),cap("b")],"evidence"=>[ev],"dependencies"=>[{"capability_id"=>"b","requires"=>"a"}]}
    assert_equal false,run_graph(d)["capabilities"].find{|x|x["capability_id"]=="b"}["eligible"]
  end
  def test_expired_evidence_is_not_eligible
    d={"evaluation_time"=>"2026-12-14T00:00:00Z","capabilities"=>[cap],"evidence"=>[ev("e1",{"expires_at"=>"2026-12-13T00:00:00Z"})],"dependencies"=>[]}
    assert_equal false,run_graph(d)["capabilities"][0]["eligible"]
  end
  def test_deterministic_report_digest
    assert_equal run_graph["report_digest"],run_graph["report_digest"]
  end
  def test_no_authority_or_side_effects
    r=run_graph
    assert_equal false,r.dig("authority","automatic_promotion")
    assert_equal false,r.dig("authority","route_execution")
    assert_equal false,r.dig("execution_boundary","network")
    assert_equal false,r.dig("execution_boundary","database_writes")
  end
end

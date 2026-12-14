# frozen_string_literal: true
require "minitest/autorun"
require_relative "../scripts/acat-federated-agi-runtime"
class ACATFederatedAGIRuntimeTest < Minitest::Test
  NOW="2026-12-14T12:00:00Z"; DIGEST="sha256:"+("a"*64)
  def candidate(provider="github",overrides={})
    {"provider"=>provider,"capabilities"=>["repository.read"],"scopes"=>["repo:read"],"read_only"=>true,
     "cost_class"=>"free","observed_at"=>"2026-12-14T11:55:00Z","evidence_status"=>"observed",
     "evidence_digest"=>DIGEST,"latency_ms"=>20}.merge(overrides)
  end
  def task(overrides={})
    {"task_id"=>"task-1","capability"=>"repository.read","required_scopes"=>["repo:read"],"max_evidence_age_seconds"=>3600}.merge(overrides)
  end
  def votes(provider="github",digest=DIGEST,verdict="approve")
    [{"evaluator_id"=>"evaluator-a","candidate_provider"=>provider,"evidence_digest"=>digest,"verdict"=>verdict},
     {"evaluator_id"=>"evaluator-b","candidate_provider"=>provider,"evidence_digest"=>digest,"verdict"=>verdict}]
  end
  def test_quorum_only_requests_approval
    r=ACAT::FederatedAGIRuntime.plan(task:task,candidates:[candidate],evaluations:votes,now:NOW)
    assert_equal "approval_required",r["decision"]; assert_equal "not_executed",r["execution"]
  end
  def test_single_evaluator_is_insufficient
    r=ACAT::FederatedAGIRuntime.plan(task:task,candidates:[candidate],evaluations:votes.first(1),now:NOW)
    assert_equal "hold",r["decision"]
  end
  def test_dissent_fails_closed
    v=votes; v[1]=v[1].merge("verdict"=>"reject")
    r=ACAT::FederatedAGIRuntime.plan(task:task,candidates:[candidate],evaluations:v,now:NOW)
    assert_equal "evaluator_dissent",r["reason"]
  end
  def test_duplicate_evaluator_is_not_quorum
    v=[votes.first,votes.first]
    r=ACAT::FederatedAGIRuntime.plan(task:task,candidates:[candidate],evaluations:v,now:NOW)
    assert_equal "hold",r["decision"]
  end
  def test_only_deterministic_winner_can_be_approved
    r=ACAT::FederatedAGIRuntime.plan(task:task,candidates:[candidate,candidate("cloudflare",{"cost_class"=>"existing_quota"})],evaluations:votes("cloudflare"),now:NOW)
    assert_equal "github",r["selected_provider"]; assert_equal "hold",r["decision"]
  end
  def test_stale_evidence_is_excluded
    r=ACAT::FederatedAGIRuntime.plan(task:task,candidates:[candidate("github",{"observed_at"=>"2026-12-14T09:00:00Z"})],evaluations:[],now:NOW)
    assert_nil r["selected_provider"]
  end
  def test_write_candidate_rejected
    assert_raises(ACAT::FederatedAGIRuntime::ContractError){ACAT::FederatedAGIRuntime.plan(task:task,candidates:[candidate("github",{"read_only"=>false})],evaluations:[],now:NOW)}
  end
  def test_paid_candidate_rejected
    assert_raises(ACAT::FederatedAGIRuntime::ContractError){ACAT::FederatedAGIRuntime.plan(task:task,candidates:[candidate("github",{"cost_class"=>"paid"})],evaluations:[],now:NOW)}
  end
  def test_unknown_provider_rejected
    assert_raises(ACAT::FederatedAGIRuntime::ContractError){ACAT::FederatedAGIRuntime.plan(task:task,candidates:[candidate("unknown")],evaluations:[],now:NOW)}
  end
  def test_scope_mismatch_excludes_candidate
    r=ACAT::FederatedAGIRuntime.plan(task:task,candidates:[candidate("github",{"scopes"=>[]})],evaluations:votes,now:NOW)
    assert_nil r["selected_provider"]
  end
  def test_abstention_does_not_approve
    r=ACAT::FederatedAGIRuntime.plan(task:task,candidates:[candidate],evaluations:votes("github",DIGEST,"abstain"),now:NOW)
    assert_equal "hold",r["decision"]
  end
  def test_disagreement_does_not_approve
    v=votes; v[1]=v[1].merge("verdict"=>"abstain")
    r=ACAT::FederatedAGIRuntime.plan(task:task,candidates:[candidate],evaluations:v,now:NOW)
    assert_equal "evaluator_disagreement",r["reason"]
  end
end

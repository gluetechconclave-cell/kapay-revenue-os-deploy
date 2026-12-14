# frozen_string_literal: true
require "minitest/autorun"
require_relative "../scripts/acat-verified-execution-gateway"

class ACATVerifiedExecutionGatewayTest < Minitest::Test
  def input
    {
      "request_id" => "synthetic-001",
      "request" => {"capability"=>"repository.read","scope"=>"repo:metadata:read","environment"=>"preview","access_mode"=>"read"},
      "now" => "2026-12-14T10:00:00Z",
      "providers" => [
        {"provider_id"=>"provider-a","status"=>"connected","read_only"=>true,"cost_class"=>"free","capabilities"=>["repository.read"],"scopes"=>["repo:metadata:read"],"contract_version"=>"1.0.0","evidence_at"=>"2026-12-14T09:45:00Z","latency_ms"=>80},
        {"provider_id"=>"provider-b","status"=>"tested","read_only"=>true,"cost_class"=>"existing_quota","capabilities"=>["repository.read"],"scopes"=>["repo:metadata:read"],"contract_version"=>"1.0.0","evidence_at"=>"2026-12-14T09:40:00Z","latency_ms"=>90}
      ],
      "capability_graph" => {"capabilities"=>[{"capability_id"=>"repository.read","eligible"=>true}]},
      "evidence" => [{"id"=>"e1","digest"=>"a"*64,"verified"=>true}],
      "route_evidence_ids" => ["e1"],
      "assessments" => [
        {"evaluator_id"=>"reviewer-1","route_id"=>"provider-a","verdict"=>"accept","evidence_ids"=>["e1"]},
        {"evaluator_id"=>"reviewer-2","route_id"=>"provider-a","verdict"=>"accept","evidence_ids"=>["e1"]}
      ]
    }
  end

  def evaluate(data=input)
    ACAT::VerifiedExecutionGateway.evaluate(data)
  end

  def test_matching_ranked_route_and_consensus_only_produces_approval_request
    result=evaluate
    assert_equal "approval_required",result["decision"]
    assert_equal "provider-a",result["candidate_provider"]
    assert ACAT::VerifiedExecutionGateway.validate(result)
  end

  def test_disagreement_holds
    data=input
    data["assessments"][1]["verdict"]="reject"
    result=evaluate(data)
    assert_equal "hold",result["decision"]
    assert_nil result["candidate_provider"]
  end

  def test_consensus_on_non_ranked_provider_holds
    data=input
    data["assessments"].each{|a|a["route_id"]="provider-b"}
    result=evaluate(data)
    assert_equal "hold",result["decision"]
    assert_equal "consensus_conflicts_with_deterministic_provider_ranking",result["reason"]
  end

  def test_multiple_consensus_routes_hold_as_ambiguous
    data=input
    data["assessments"] += [
      {"evaluator_id"=>"reviewer-1","route_id"=>"provider-b","verdict"=>"accept","evidence_ids"=>["e1"]},
      {"evaluator_id"=>"reviewer-2","route_id"=>"provider-b","verdict"=>"accept","evidence_ids"=>["e1"]}
    ]
    assert_equal "hold",evaluate(data)["decision"]
  end

  def test_no_eligible_provider_holds
    data=input
    data["providers"].each{|p|p["status"]="disconnected"}
    result=evaluate(data)
    assert_equal "hold",result["decision"]
    assert_equal "no_eligible_provider",result["reason"]
  end

  def test_production_is_rejected_by_control_plane
    data=input
    data["request"]["environment"]="production"
    assert_raises(ArgumentError){evaluate(data)}
  end

  def test_write_task_is_rejected_by_control_plane
    data=input
    data["request"]["access_mode"]="write"
    assert_raises(ArgumentError){evaluate(data)}
  end

  def test_result_never_grants_execution_or_paid_fallback
    result=evaluate
    assert_equal "not_executed",result.dig("execution","status")
    %w[provider_invocation network credential_access external_write database_write production_mutation paid_fallback].each do |key|
      assert_equal false,result.dig("execution",key)
    end
    assert_equal false,result.dig("approval","production_authorized")
  end

  def test_deterministic_digest
    assert_equal evaluate["decision_digest"],evaluate["decision_digest"]
  end

  def test_tampered_result_rejected
    result=evaluate
    result["candidate_provider"]="attacker"
    assert_raises(ArgumentError){ACAT::VerifiedExecutionGateway.validate(result)}
  end

  def test_missing_assessors_holds
    data=input
    data["assessments"].clear
    assert_equal "hold",evaluate(data)["decision"]
  end
end

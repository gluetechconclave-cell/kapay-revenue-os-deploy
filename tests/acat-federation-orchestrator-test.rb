# frozen_string_literal: true
require "minitest/autorun"
require_relative "../scripts/acat-federation-orchestrator"
class ACATFederationOrchestratorTest < Minitest::Test
  def catalog
    {"satellites"=>[
      {"id"=>"github.evidence","capability_id"=>"github.evidence.read","status"=>"observed_read_only","execution"=>"read_only","credential_transfer"=>false,"authority_transfer"=>false,"provider_mutations"=>false,"production_mutations"=>false},
      {"id"=>"exa.research","capability_id"=>"exa.research.read","status"=>"candidate_unverified_in_runtime","execution"=>"read_only","credential_transfer"=>false,"authority_transfer"=>false,"provider_mutations"=>false,"production_mutations"=>false}
    ]}
  end
  def task
    {"goal"=>"Collect repository evidence","actions"=>[
      {"id"=>"a1","capability"=>"github.evidence.read","operation"=>"read","risk"=>"low","cost_class"=>"free","input_fields"=>["repo"],"output_fields"=>["sha"]},
      {"id"=>"a2","capability"=>"exa.research.read","operation"=>"read","risk"=>"medium","cost_class"=>"unknown"}
    ]}
  end
  def build(t=task,c=catalog)
    ACAT::FederationOrchestrator.build(task:t,catalog:c,plan_id:"plan-test")
  end
  def test_contract_routing_and_safety
    r=build
    assert_equal "eligible_for_separate_authorization",r.dig("steps",0,"contract_status")
    assert_equal "candidate_unverified",r.dig("steps",1,"contract_status")
    assert_equal false,r.dig("execution_boundary","provider_calls")
    assert_equal true,r.dig("approval_gates",0,"required")
    assert_equal false,r.dig("steps",0,"data_boundary","secrets")
    assert_equal "not_executed",r.dig("steps",0,"execution")
    assert_match(/\Asha256:[0-9a-f]{64}\z/,r["plan_digest"])
  end
  def test_deterministic
    assert_equal build,build
  end
  def test_unknown_capability_blocked
    t=task;t["actions"][0]["capability"]="unknown"
    assert_equal "blocked_no_matching_contract",build(t).dig("steps",0,"contract_status")
  end
  def test_rejects_privileged_actions
    %w[write deploy publish trade wallet_mutation].each do |op|
      t=task;t["actions"][0]["operation"]=op
      assert_raises(ACAT::FederationOrchestrator::ContractError){build(t)}
    end
  end
  def test_rejects_duplicate_ids
    t=task;t["actions"][1]["id"]="a1"
    assert_raises(ACAT::FederationOrchestrator::ContractError){build(t)}
  end
  def test_rejects_mutable_contract
    c=catalog;c["satellites"][0]["provider_mutations"]=true
    assert_equal "blocked_no_matching_contract",build(task,c).dig("steps",0,"contract_status")
  end
end

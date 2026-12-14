# frozen_string_literal: true
require "minitest/autorun"
require_relative "../scripts/acat-cognitive-routing-consensus"

class ACATCognitiveRoutingConsensusTest < Minitest::Test
  def evidence
    [{ "id" => "e1", "digest" => "a" * 64, "verified" => true }]
  end

  def graph(eligible=true)
    { "capabilities" => [{ "capability_id" => "research", "eligible" => eligible }] }
  end

  def input
    {
      "evaluation_time" => "2026-12-14T00:00:00Z",
      "capability_graph" => graph,
      "evidence" => evidence,
      "candidates" => [{ "route_id" => "route-a", "capability_ids" => ["research"], "evidence_ids" => ["e1"] }],
      "assessments" => [
        { "evaluator_id" => "reviewer-1", "route_id" => "route-a", "verdict" => "accept", "evidence_ids" => ["e1"] },
        { "evaluator_id" => "reviewer-2", "route_id" => "route-a", "verdict" => "accept", "evidence_ids" => ["e1"] }
      ]
    }
  end

  def evaluate(data=input)
    ACAT::CognitiveRoutingConsensus.evaluate(data)
  end

  def test_independent_accepts_create_consensus_candidate
    result = evaluate
    assert_equal "consensus_candidate", result["decision"]
    assert_equal "route-a", result["preferred_candidate"]
  end

  def test_one_assessor_is_insufficient
    data = input
    data["assessments"].pop
    result = evaluate(data)
    assert_equal "verify", result["decision"]
    assert_includes result["routes"][0]["reasons"], "insufficient_independent_assessors"
  end

  def test_dissent_requires_independent_verification
    data = input
    data["assessments"][1]["verdict"] = "reject"
    assert_equal "verify", evaluate(data)["decision"]
  end

  def test_abstention_requires_independent_verification
    data = input
    data["assessments"][1]["verdict"] = "abstain"
    assert_equal "verify", evaluate(data)["decision"]
  end

  def test_ineligible_capability_blocks_route_consensus
    data = input
    data["capability_graph"] = graph(false)
    assert_equal false, evaluate(data)["routes"][0]["eligible"]
  end

  def test_unverified_route_evidence_blocks_route
    data = input
    data["evidence"][0]["verified"] = false
    data["assessments"].each { |assessment| assessment["evidence_ids"] = [] }
    assert_equal false, evaluate(data)["routes"][0]["eligible"]
  end

  def test_duplicate_evaluator_route_pair_rejected
    data = input
    data["assessments"] << data["assessments"][0].dup
    assert_raises(ArgumentError) { evaluate(data) }
  end

  def test_assessment_requires_nonempty_evidence
    data = input
    data["assessments"][0]["evidence_ids"] = []
    assert_raises(ArgumentError) { evaluate(data) }
  end

  def test_assessment_evidence_must_be_bound_to_candidate
    data = input
    data["evidence"] << { "id" => "e2", "digest" => "b" * 64, "verified" => true }
    data["assessments"][0]["evidence_ids"] = ["e2"]
    assert_raises(ArgumentError) { evaluate(data) }
  end

  def test_unknown_capability_rejected
    data = input
    data["candidates"][0]["capability_ids"] = ["missing"]
    assert_raises(ArgumentError) { evaluate(data) }
  end

  def test_multiple_consensus_routes_are_ambiguous
    data = input
    data["candidates"] << { "route_id" => "route-b", "capability_ids" => ["research"], "evidence_ids" => ["e1"] }
    data["assessments"] += [
      { "evaluator_id" => "reviewer-1", "route_id" => "route-b", "verdict" => "accept", "evidence_ids" => ["e1"] },
      { "evaluator_id" => "reviewer-2", "route_id" => "route-b", "verdict" => "accept", "evidence_ids" => ["e1"] }
    ]
    result = evaluate(data)
    assert_equal "ambiguous", result["decision"]
    assert_nil result["preferred_candidate"]
  end

  def test_digest_is_deterministic
    assert_equal evaluate["report_digest"], evaluate["report_digest"]
  end

  def test_no_execution_or_authority_transfer
    result = evaluate
    assert_equal false, result.dig("authority", "route_execution")
    assert_equal false, result.dig("authority", "authority_transfer")
    assert_equal false, result.dig("execution_boundary", "network")
    assert_equal false, result.dig("execution_boundary", "database_writes")
  end
end

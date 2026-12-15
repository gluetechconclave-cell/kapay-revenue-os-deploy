# frozen_string_literal: true
require "minitest/autorun"
require "time"
require_relative "../scripts/acat-adaptive-satellite-drift"

class ACATCrossSatelliteCorrelationTest < Minitest::Test
  NOW = Time.iso8601("2026-12-15T04:48:31.291Z")

  def node(id, provider: "github", type: "generic", status: "observed", facts: {})
    {"id"=>id,"provider"=>provider,"resource_type"=>type,"resource_id"=>id,"observed_at"=>NOW.iso8601,"status"=>status,"facts"=>facts}
  end

  def graph
    pr=node("pr",type:"pull_request",facts:{"head_sha"=>"abc"})
    commit=node("commit",type:"commit",facts:{"sha"=>"abc"})
    checks=node("checks",type:"workflow_run_group",status:"success",facts:{"commit_sha"=>"abc","failed"=>0})
    deploy=node("deploy",provider:"cloudflare",type:"pages_deployment",status:"success",facts:{"commit_sha"=>"abc","environment"=>"preview","stage"=>"deploy"})
    {"schema_version"=>"1.0","graph_id"=>"test","observed_at"=>NOW.iso8601,
     "correlation_policy"=>{"freshness_window_seconds"=>86400,"future_clock_skew_seconds"=>60},
     "nodes"=>[pr,commit,checks,deploy],
     "edges"=>[
       {"id"=>"pr-head","from"=>"pr","to"=>"commit","relation"=>"head_matches_commit","status"=>"verified","evidence"=>["pr","commit"]},
       {"id"=>"checks","from"=>"commit","to"=>"checks","relation"=>"validated_by_exact_commit","status"=>"verified","evidence"=>["commit","checks"]},
       {"id"=>"deploy","from"=>"commit","to"=>"deploy","relation"=>"deployed_as_preview","status"=>"verified","evidence"=>["commit","deploy"]}
     ]}
  end

  def evaluate(input=graph)
    ACAT::CrossSatelliteCorrelation.evaluate(input,now:NOW)
  end

  def test_exact_commit_chain_correlates
    result=evaluate
    assert result["valid"],result["errors"].inspect
    assert_equal "correlation_candidate_for_human_review",result["decision"]
    assert_equal 3,result["edge_results"].length
  end

  def test_pr_head_sha_mismatch_is_rejected
    input=graph; input["nodes"][1]["facts"]["sha"]="different"
    assert_includes evaluate(input)["errors"],"edges[0]_head_commit_mismatch"
  end

  def test_workflow_must_bind_same_commit
    input=graph; input["nodes"][2]["facts"]["commit_sha"]="other"
    assert_includes evaluate(input)["errors"],"edges[1]_workflow_commit_mismatch"
  end

  def test_failed_workflow_group_is_rejected
    input=graph; input["nodes"][2]["facts"]["failed"]=1
    assert_includes evaluate(input)["errors"],"edges[1]_workflow_checks_not_successful"
  end

  def test_deployment_must_bind_exact_commit
    input=graph; input["nodes"][3]["facts"]["commit_sha"]="other"
    assert_includes evaluate(input)["errors"],"edges[2]_deployment_commit_mismatch"
  end

  def test_deployment_must_be_successful
    input=graph; input["nodes"][3]["status"]="failed"
    assert_includes evaluate(input)["errors"],"edges[2]_deployment_not_successful"
  end

  def test_deployment_must_be_preview_for_preview_relation
    input=graph; input["nodes"][3]["facts"]["environment"]="production"
    assert_includes evaluate(input)["errors"],"edges[2]_deployment_not_preview"
  end

  def test_rejects_duplicate_node_ids
    input=graph; input["nodes"] << input["nodes"][0].dup
    assert_includes evaluate(input)["errors"],"nodes[4]_duplicate_id"
  end

  def test_rejects_missing_edge_endpoint
    input=graph; input["edges"][0]["to"]="missing"
    assert_includes evaluate(input)["errors"],"edges[0]_target_missing"
  end

  def test_rejects_stale_evidence
    input=graph; input["nodes"][0]["observed_at"]=(NOW-86_401).iso8601
    assert_includes evaluate(input)["errors"],"nodes[0]_evidence_stale"
  end

  def test_rejects_future_evidence
    input=graph; input["nodes"][0]["observed_at"]=(NOW+120).iso8601
    assert_includes evaluate(input)["errors"],"nodes[0]_evidence_from_future"
  end

  def test_rejects_secret_like_fields
    input=graph; input["nodes"][0]["facts"]["api_key"]="nope"
    assert_includes evaluate(input)["errors"],"nodes[0]_sensitive_key_detected"
  end

  def test_unproven_lineage_becomes_warning
    input=graph
    input["edges"] << {"id"=>"db-lineage","from"=>"commit","to"=>"deploy","relation"=>"release_lineage","status"=>"unproven","evidence"=>["commit","deploy"],"reason"=>"No immutable deployment manifest."}
    result=evaluate(input)
    assert result["valid"],result["errors"].inspect
    assert_equal "warning",result["findings"].find{|f|f["code"]=="lineage_gap"}["severity"]
  end

  def test_branch_policy_skip_becomes_preview_gap
    input=graph
    input["nodes"] << node("react-skip",provider:"cloudflare",type:"pages_deployment",status:"skipped",facts:{"commit_sha"=>"abc","skip_reason"=>"branch_config"})
    input["edges"] << {"id"=>"skip","from"=>"commit","to"=>"react-skip","relation"=>"skipped_by_branch_policy","status"=>"verified","evidence"=>["commit","react-skip"]}
    result=evaluate(input)
    assert result["valid"],result["errors"].inspect
    assert_equal 1,result["findings"].count{|f|f["code"]=="preview_surface_gap"}
  end

  def test_schema_risk_flag_is_surfaced
    input=graph
    input["nodes"] << node("accounts",provider:"supabase",type:"table_schema",facts:{"risk_flags"=>["workspace_and_direction_columns_absent"]})
    result=evaluate(input)
    assert result["valid"],result["errors"].inspect
    assert result["findings"].any?{|f|f["code"]=="workspace_and_direction_columns_absent"}
  end

  def test_edge_function_jwt_configuration_is_flagged_for_review
    input=graph
    input["nodes"] << node("fn",provider:"supabase",type:"edge_function",facts:{"verify_jwt"=>false})
    assert evaluate(input)["findings"].any?{|f|f["code"]=="edge_function_auth_posture_review"}
  end

  def test_never_grants_authority_or_production_approval
    result=evaluate
    assert_equal false,result["authority_granted"]
    assert_equal "not_executed",result["execution"]
    assert_equal false,result["provider_mutations"]
    assert_equal false,result["production_approved"]
  end

  def test_correlation_digest_is_deterministic
    assert_equal evaluate["correlation_digest"],evaluate["correlation_digest"]
  end
  def test_verified_release_lineage_is_rejected_even_with_reason
    input=graph
    input["edges"] << {"id"=>"fake-release","from"=>"commit","to"=>"deploy","relation"=>"release_lineage","status"=>"verified","evidence"=>["commit","deploy"],"reason"=>"Claimed verified without manifest."}
    assert_includes evaluate(input)["errors"],"edges[3]_lineage_requires_immutable_manifest"
  end

  def test_rejects_duplicate_edge_ids
    input=graph
    input["edges"] << input["edges"][0].dup
    assert_includes evaluate(input)["errors"],"edges[3]_duplicate_id"
  end

  def test_rejects_incomplete_evidence_references
    input=graph
    input["edges"][0]["evidence"]=["pr"]
    assert_includes evaluate(input)["errors"],"edges[0]_evidence_refs_invalid"
  end

  def test_rejects_stale_graph_timestamp
    input=graph
    input["observed_at"]=(NOW-86_401).iso8601
    assert_includes evaluate(input)["errors"],"graph_observed_at_stale"
  end

end

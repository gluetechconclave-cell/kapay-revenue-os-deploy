# frozen_string_literal: true
require "minitest/autorun"
require "json"
require_relative "../scripts/acat-adaptive-capability-planner"

class AcatAdaptiveCapabilityPlannerTest < Minitest::Test
  P = ACAT::AdaptiveCapabilityPlanner

  def request
    {"schema"=>"acat.adaptive_capability_request","version"=>1,"request_id"=>"req-1","capability"=>"research.search","required_scopes"=>["search:read"],"allowed_data_classes"=>["public"],"read_only"=>true,"now"=>"2026-12-15T03:00:00Z"}
  end

  def candidate(id="exa-search", priority=70, latency=120)
    {"schema"=>"acat.adaptive_capability_candidate","version"=>1,"adapter_id"=>id,"provider"=>"exa","capability"=>"research.search","contract_version"=>"1.0","status"=>"observed","observed_at"=>"2026-12-15T02:50:00Z","expires_at"=>"2026-12-15T03:10:00Z","scopes"=>["search:read"],"data_classes"=>["public"],"read_only"=>true,"side_effects"=>[],"priority"=>priority,"provenance_ref"=>"evidence:exa:1","health"=>{"availability"=>0.99,"p95_latency_ms"=>latency,"error_rate"=>0.01,"quota_headroom"=>0.8}}
  end

  def test_eligible_candidate_is_only_for_human_review
    result=P.audit(request,[candidate])
    assert_equal "eligible_for_human_review",result["decision"]
    assert_equal "not_executed",result["execution"]
    assert_equal false,result["provider_mutations"]
  end

  def test_stale_candidate_is_held
    c=candidate
    c["expires_at"]="2026-12-15T02:59:59Z"
    assert_equal "hold",P.audit(request,[c])["decision"]
  end

  def test_future_evidence_is_rejected
    c=candidate
    c["observed_at"]="2026-12-15T03:01:00Z"
    assert_equal "candidate_future_dated",P.audit(request,[c])["rejected_candidates"][0]["reason"]
  end

  def test_insufficient_scope_is_rejected
    c=candidate
    c["scopes"]=[]
    assert_equal "candidate_scopes_invalid",P.audit(request,[c])["rejected_candidates"][0]["reason"]
  end

  def test_disallowed_data_class_is_rejected
    c=candidate
    c["data_classes"]=["personal"]
    assert_equal "candidate_data_class_invalid",P.audit(request,[c])["rejected_candidates"][0]["reason"]
  end

  def test_write_capable_candidate_is_rejected
    c=candidate
    c["read_only"]=false
    assert_equal "candidate_not_read_only",P.audit(request,[c])["rejected_candidates"][0]["reason"]
  end

  def test_unknown_status_is_rejected
    c=candidate
    c["status"]="connected"
    assert_equal "candidate_status_not_observed",P.audit(request,[c])["rejected_candidates"][0]["reason"]
  end

  def test_ranking_is_deterministic_and_priority_first
    a=candidate("slow",90,300)
    b=candidate("fast",70,40)
    result=P.audit(request,[b,a])
    assert_equal ["slow","fast"],result["ranked_candidates"].map{|x|x["adapter_id"]}
  end

  def test_duplicate_adapter_identity_quarantines
    assert_equal "quarantine",P.audit(request,[candidate,candidate])["decision"]
  end

  def test_invalid_health_is_rejected
    c=candidate
    c["health"]["availability"]=1.2
    assert_equal "candidate_health_invalid",P.audit(request,[c])["rejected_candidates"][0]["reason"]
  end

  def test_plan_digest_is_deterministic
    assert_equal P.audit(request,[candidate])["plan_digest"],P.audit(request,[candidate])["plan_digest"]
  end

  def test_non_read_only_request_is_quarantined
    r=request
    r["read_only"]=false
    assert_equal "quarantine",P.audit(r,[candidate])["decision"]
  end
end

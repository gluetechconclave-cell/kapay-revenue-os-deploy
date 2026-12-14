# frozen_string_literal: true
require "minitest/autorun"
require_relative "../scripts/acat-federated-control-plane"

class ACATFederatedControlPlaneTest < Minitest::Test
  NOW = "2026-12-14T10:00:00Z"
  def request
    {"capability"=>"repository.read","scope"=>"repo:metadata:read","environment"=>"preview","access_mode"=>"read"}
  end
  def providers
    [
      {"provider_id"=>"github-main","status"=>"connected","read_only"=>true,"cost_class"=>"existing_quota","capabilities"=>["repository.read"],"scopes"=>["repo:metadata:read"],"contract_version"=>"1.2.0","evidence_at"=>"2026-12-14T09:00:00Z","latency_ms"=>100},
      {"provider_id"=>"github-free","status"=>"tested","read_only"=>true,"cost_class"=>"free","capabilities"=>["repository.read"],"scopes"=>["repo:metadata:read"],"contract_version"=>"1.1.0","evidence_at"=>"2026-12-14T09:30:00Z","latency_ms"=>180},
      {"provider_id"=>"stale","status"=>"connected","read_only"=>true,"cost_class"=>"free","capabilities"=>["repository.read"],"scopes"=>["repo:metadata:read"],"contract_version"=>"1.0.0","evidence_at"=>"2026-12-12T00:00:00Z","latency_ms"=>1},
      {"provider_id"=>"writer","status"=>"connected","read_only"=>false,"cost_class"=>"free","capabilities"=>["repository.read"],"scopes"=>["repo:metadata:read"],"contract_version"=>"1.0.0","evidence_at"=>"2026-12-14T09:50:00Z","latency_ms"=>1}
    ]
  end
  def test_deterministic_and_valid_plan
    a=ACAT::ControlPlane.plan(request:request,providers:providers,now:NOW)
    b=ACAT::ControlPlane.plan(request:request,providers:providers,now:NOW)
    assert_equal a,b
    assert ACAT::ControlPlane.validate(a)
  end
  def test_prefers_free_fresh_provider
    p=ACAT::ControlPlane.plan(request:request,providers:providers,now:NOW)
    assert_equal "github-free",p["selected_provider"]
  end
  def test_stale_and_write_providers_excluded
    p=ACAT::ControlPlane.plan(request:request,providers:providers,now:NOW)
    ids=p["candidates"].map{|x|x["provider_id"]}
    refute_includes ids,"stale"
    refute_includes ids,"writer"
  end
  def test_exact_scope_required
    p=providers
    p.each{|x|x["scopes"]=["repo:contents:write"]}
    result=ACAT::ControlPlane.plan(request:request,providers:p,now:NOW)
    assert_empty result["candidates"]
  end
  def test_unauthorized_provider_excluded
    p=providers
    p.each{|x|x["status"]="disconnected"}
    assert_empty ACAT::ControlPlane.plan(request:request,providers:p,now:NOW)["candidates"]
  end
  def test_future_evidence_excluded
    p=providers
    p.each{|x|x["evidence_at"]="2026-12-15T00:00:00Z"}
    assert_empty ACAT::ControlPlane.plan(request:request,providers:p,now:NOW)["candidates"]
  end
  def test_production_environment_rejected
    r=request.merge("environment"=>"production")
    assert_raises(ArgumentError){ACAT::ControlPlane.plan(request:r,providers:providers,now:NOW)}
  end
  def test_write_task_requires_separate_approval_workflow
    r=request.merge("access_mode"=>"write")
    assert_raises(ArgumentError){ACAT::ControlPlane.plan(request:r,providers:providers,now:NOW)}
  end
  def test_tampered_plan_rejected
    p=ACAT::ControlPlane.plan(request:request,providers:providers,now:NOW)
    p["selected_provider"]="evil"
    assert_raises(ArgumentError){ACAT::ControlPlane.validate(p)}
  end

  def test_duplicate_provider_ids_rejected_during_validation
    p=ACAT::ControlPlane.plan(request:request,providers:providers,now:NOW)
    p["candidates"] << p["candidates"].first.dup
    p["plan_sha256"]=Digest::SHA256.hexdigest(ACAT::ControlPlane.canonical(p.reject{|k,_|k=="plan_sha256"}))
    assert_raises(ArgumentError){ACAT::ControlPlane.validate(p)}
  end
  def test_non_ranked_selection_rejected_even_with_recomputed_digest
    p=ACAT::ControlPlane.plan(request:request,providers:providers,now:NOW)
    p["selected_provider"]="github-main"
    p["plan_sha256"]=Digest::SHA256.hexdigest(ACAT::ControlPlane.canonical(p.reject{|k,_|k=="plan_sha256"}))
    assert_raises(ArgumentError){ACAT::ControlPlane.validate(p)}
  end

  def test_no_execution_or_production_authority
    p=ACAT::ControlPlane.plan(request:request,providers:providers,now:NOW)
    assert_equal "not_executed",p["execution_status"]
    refute p["production_authorized"]
    refute p["safety"]["provider_called"]
    refute p["safety"]["external_write"]
  end
end

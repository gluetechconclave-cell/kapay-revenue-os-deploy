# frozen_string_literal: true

require "minitest/autorun"
require_relative "../scripts/acat-cross-satellite-correlation"

class AcatCrossSatelliteCorrelationTest < Minitest::Test
  NOW = Time.utc(2026,12,15,4,0,0)
  def evidence(provider:,type:,id:,facts:,status:"observed",request:"request-123")
    e={"schema_version"=>"1.0","provider"=>provider,"resource_type"=>type,"resource_id"=>id,
       "request_id"=>request,"observed_at"=>"2026-12-15T03:00:00Z","expires_at"=>"2026-12-15T05:00:00Z",
       "status"=>status,"facts"=>status=="observed" ? facts : {}}
    e["evidence_digest"]=Acat::CrossSatelliteCorrelation.canonical_digest(e)
    e
  end

  def test_links_only_explicit_shared_commit_sha
    a=evidence(provider:"github",type:"workflow_run",id:"run-1",facts:{"commit_sha"=>"abc123","conclusion"=>"success"})
    b=evidence(provider:"cloudflare",type:"pages_deployment",id:"deploy-1",facts:{"commit_sha"=>"abc123","deployment_id"=>"dep-1"})
    report=Acat::CrossSatelliteCorrelation.correlate([a,b],now:NOW)
    assert_equal "correlated",report["status"]
    assert_equal 1,report["edges"].length
    assert_equal "commit_sha",report["edges"][0]["key"]
  end

  def test_does_not_infer_link_from_similar_names
    a=evidence(provider:"github",type:"repository",id:"same",facts:{"name"=>"app"})
    b=evidence(provider:"cloudflare",type:"pages_project",id:"same",facts:{"name"=>"app"})
    assert_equal "isolated",Acat::CrossSatelliteCorrelation.correlate([a,b],now:NOW)["status"]
  end

  def test_reports_semantic_conflict_without_winner
    a=evidence(provider:"github",type:"workflow_run",id:"run-1",facts:{"conclusion"=>"success"})
    b=evidence(provider:"cloudflare",type:"pages_deployment",id:"dep-1",facts:{"conclusion"=>"failure"})
    r=Acat::CrossSatelliteCorrelation.correlate([a,b],now:NOW)
    assert_equal "conflict",r["status"]
    assert_equal %w[failure success],r["conflicts"][0]["values"]
  end

  def test_unavailable_evidence_produces_unknown
    a=evidence(provider:"supabase",type:"project",id:"project-1",facts:{},status:"unavailable")
    assert_equal "unknown",Acat::CrossSatelliteCorrelation.correlate([a],now:NOW)["status"]
  end

  def test_rejects_tampered_digest
    a=evidence(provider:"github",type:"repository",id:"repo",facts:{"default_branch"=>"main"})
    a["facts"]["default_branch"]="other"
    assert_raises(ArgumentError){Acat::CrossSatelliteCorrelation.correlate([a],now:NOW)}
  end

  def test_rejects_duplicate_identity
    a=evidence(provider:"github",type:"repository",id:"repo",facts:{})
    assert_raises(ArgumentError){Acat::CrossSatelliteCorrelation.correlate([a,a],now:NOW)}
  end

  def test_rejects_future_observation
    a=evidence(provider:"github",type:"repository",id:"repo",facts:{})
    a["observed_at"]="2026-12-15T04:01:00Z"
    a["evidence_digest"]=Acat::CrossSatelliteCorrelation.canonical_digest(a.reject{|k,_|k=="evidence_digest"})
    assert_raises(ArgumentError){Acat::CrossSatelliteCorrelation.correlate([a],now:NOW)}
  end

  def test_redacts_sensitive_keys_before_digest_validation
    a=evidence(provider:"github",type:"repository",id:"repo",facts:{"default_branch"=>"main"})
    a["facts"]["api_token"]="not-included"
    r=Acat::CrossSatelliteCorrelation.correlate([a],now:NOW)
    assert_equal({"default_branch"=>"main"},r["nodes"][0].slice("default_branch"))
    refute_includes JSON.generate(r),"not-included"
  end

  def test_digest_is_deterministic
    a=evidence(provider:"github",type:"repository",id:"repo",facts:{"default_branch"=>"main"})
    r1=Acat::CrossSatelliteCorrelation.correlate([a],now:NOW)
    r2=Acat::CrossSatelliteCorrelation.correlate([a],now:NOW)
    assert_equal r1["report_digest"],r2["report_digest"]
  end

  def test_report_has_no_execution_authority
    a=evidence(provider:"github",type:"repository",id:"repo",facts:{})
    r=Acat::CrossSatelliteCorrelation.correlate([a],now:NOW)
    assert_equal "not_executed",r["execution"]
    assert_equal false,r["provider_mutations"]
  end
end

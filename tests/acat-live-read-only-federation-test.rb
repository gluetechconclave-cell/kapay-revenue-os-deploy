# frozen_string_literal: true
require "minitest/autorun"
require_relative "../scripts/acat-live-read-only-federation"
class ACATLiveReadOnlyFederationTest < Minitest::Test
  NOW="2026-12-14T12:00:00Z"
  def observation(provider="github",overrides={})
    {"provider"=>provider,"resource"=>"repository","source_request_id"=>"req-1",
     "observed_at"=>"2026-12-14T11:55:00Z","status"=>"observed",
     "facts"=>{"state"=>"available"}}.merge(overrides)
  end
  def snapshot(items=[observation,observation("cloudflare",{"resource"=>"worker"}) ,observation("supabase",{"resource"=>"project"})])
    {"observations"=>items}
  end
  def run_mesh(s=snapshot,age=3600)
    ACAT::LiveReadOnlyFederation.normalize(snapshot:s,now:NOW,max_age_seconds:age)
  end
  def test_complete_fresh_mesh_is_observed
    r=run_mesh
    assert_equal "observed",r["overall_state"]
    assert_equal 3,r["fresh_observation_count"]
    assert_equal false,r["mutations"]
  end
  def test_missing_provider_marks_degraded
    r=run_mesh(snapshot([observation]))
    assert_equal "degraded",r["overall_state"]
    assert_equal false,r["provider_coverage"]["supabase"]
  end
  def test_stale_observation_marks_degraded
    r=run_mesh(snapshot([observation("github",{"observed_at"=>"2026-12-14T10:00:00Z"})]))
    assert_equal 1,r["stale_observation_count"]
    assert_equal "degraded",r["overall_state"]
  end
  def test_non_observed_status_marks_degraded
    r=run_mesh(snapshot([observation("github",{"status"=>"unavailable"})]))
    assert_equal 1,r["non_observed_count"]
  end
  def test_future_evidence_rejected
    assert_raises(ACAT::LiveReadOnlyFederation::ContractError){run_mesh(snapshot([observation("github",{"observed_at"=>"2026-12-14T13:00:00Z"})]))}
  end
  def test_unknown_provider_rejected
    assert_raises(ACAT::LiveReadOnlyFederation::ContractError){run_mesh(snapshot([observation("unknown")]))}
  end
  def test_secret_named_fact_rejected
    bad=observation("github",{"facts"=>{"api_key"=>"do-not-include"}})
    assert_raises(ACAT::LiveReadOnlyFederation::ContractError){run_mesh(snapshot([bad]))}
  end
  def test_nested_unlisted_fact_is_rejected\n    bad=observation("github",{"facts"=>{"metadata"=>{"token"=>"secret"}}})\n    assert_raises(ACAT::LiveReadOnlyFederation::ContractError){run_mesh(snapshot([bad]))}\n  end\n  def test_duplicate_provider_is_allowed_for_distinct_resources
    r=run_mesh(snapshot([observation("github"),observation("github",{"resource"=>"workflow"})]))
    assert_equal 2,r["observation_count"]
    assert_equal ["github"],r["providers_observed"]
  end
  def test_evidence_digest_is_stable
    a=run_mesh(snapshot([observation]))
    b=run_mesh(snapshot([observation]))
    assert_equal a["observations"][0]["evidence_digest"],b["observations"][0]["evidence_digest"]
  end
  def test_changed_fact_changes_digest
    a=run_mesh(snapshot([observation]))
    b=run_mesh(snapshot([observation("github",{"facts"=>{"state"=>"changed"}})]))
    refute_equal a["observations"][0]["evidence_digest"],b["observations"][0]["evidence_digest"]
  end
  def test_invalid_age_limit_rejected
    assert_raises(ACAT::LiveReadOnlyFederation::ContractError){run_mesh(snapshot,0)}
  end
  def test_execution_is_never_started
    r=run_mesh
    assert_equal "not_executed",r["execution"]
  end
end

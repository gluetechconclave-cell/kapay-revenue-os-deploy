# frozen_string_literal: true

require "minitest/autorun"
require_relative "../scripts/acat-adaptive-collaboration-planner"

class AcatAdaptiveCollaborationPlannerTest < Minitest::Test
  NOW = Time.utc(2026,12,15,5,0,0)
  def task(overrides={})
    {"task_id"=>"task-12345678","task_type"=>"read_metrics","required_scopes"=>["metrics:read"],
     "data_class"=>"internal","environment"=>"development","allow_paid"=>false}.merge(overrides)
  end
  def capability(overrides={})
    {"provider"=>"posthog","capability_id"=>"metrics-reader","task_types"=>["read_metrics"],
     "scopes"=>["metrics:read"],"read_only"=>true,"data_classes"=>["internal","personal"],
     "health"=>"healthy","observed_at"=>"2026-12-15T04:00:00Z","expires_at"=>"2026-12-15T06:00:00Z",
     "cost_class"=>"free","idempotent"=>true,"reliability_score"=>0.95}.merge(overrides)
  end

  def test_selects_read_only_candidate_without_execution
    r=Acat::AdaptiveCollaborationPlanner.plan(task,[capability],now:NOW)
    assert_equal "plan_available",r["decision"]
    assert_equal "automatic_read_only_candidate",r["candidates"][0]["tier"]
    assert_equal "not_executed",r["execution"]
    assert_equal false,r["provider_mutations"]
  end

  def test_sensitive_data_requires_approval
    r=Acat::AdaptiveCollaborationPlanner.plan(task("data_class"=>"personal"),[capability],now:NOW)
    assert_equal "approval_required",r["candidates"][0]["tier"]
  end

  def test_write_capability_requires_approval
    r=Acat::AdaptiveCollaborationPlanner.plan(task,[capability("read_only"=>false)],now:NOW)
    assert_equal "approval_required",r["candidates"][0]["tier"]
  end

  def test_production_requires_approval
    r=Acat::AdaptiveCollaborationPlanner.plan(task("environment"=>"production"),[capability],now:NOW)
    assert_equal "approval_required",r["candidates"][0]["tier"]
  end

  def test_missing_scope_blocks_candidate
    r=Acat::AdaptiveCollaborationPlanner.plan(task,[capability("scopes"=>[])],now:NOW)
    assert_equal "blocked",r["candidates"][0]["tier"]
    assert_includes r["candidates"][0]["reason_codes"],"scope_missing"
  end

  def test_paid_capability_blocked_by_default
    r=Acat::AdaptiveCollaborationPlanner.plan(task,[capability("cost_class"=>"paid")],now:NOW)
    assert_equal "blocked",r["candidates"][0]["tier"]
    assert_includes r["candidates"][0]["reason_codes"],"paid_not_permitted"
  end

  def test_unhealthy_or_stale_capability_blocked
    r=Acat::AdaptiveCollaborationPlanner.plan(task,[capability("health"=>"degraded")],now:NOW)
    assert_equal "blocked",r["candidates"][0]["tier"]
  end

  def test_unknown_provider_blocked
    r=Acat::AdaptiveCollaborationPlanner.plan(task,[capability("provider"=>"unknown")],now:NOW)
    assert_equal "blocked",r["candidates"][0]["tier"]
  end

  def test_duplicate_capability_rejected
    assert_raises(ArgumentError){Acat::AdaptiveCollaborationPlanner.plan(task,[capability,capability],now:NOW)}
  end

  def test_deterministic_digest_and_order
    a=capability("provider"=>"github","capability_id"=>"a")
    b=capability("provider"=>"cloudflare","capability_id"=>"b")
    r1=Acat::AdaptiveCollaborationPlanner.plan(task,[a,b],now:NOW)
    r2=Acat::AdaptiveCollaborationPlanner.plan(task,[b,a],now:NOW)
    assert_equal r1["plan_digest"],r2["plan_digest"]
  end

  def test_sensitive_secret_data_is_not_eligible_by_default
    r=Acat::AdaptiveCollaborationPlanner.plan(task("data_class"=>"secret"),[capability("data_classes"=>["secret"])],now:NOW)
    assert_equal "approval_required",r["candidates"][0]["tier"]
  end

  def test_unknown_cost_is_blocked
    r=Acat::AdaptiveCollaborationPlanner.plan(task,[capability("cost_class"=>"unknown")],now:NOW)
    assert_equal "blocked",r["candidates"][0]["tier"]
  end
end

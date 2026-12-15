# frozen_string_literal: true
require "minitest/autorun"
require "time"
require_relative "../scripts/acat-policy-gateway"

class ACATPolicyGatewayTest < Minitest::Test
  NOW = Time.utc(2026,12,15,4)
  def request(overrides = {})
    {"task_id"=>"task-00001","task_digest"=>"a"*64,"provider"=>"github","capability"=>"github.repo.read",
     "operation"=>"read","target_resource"=>"repo/main","environment"=>"preview","data_classification"=>"internal",
     "requested_scopes"=>["contents:read"],"cost_tier"=>"free","side_effects"=>["none"],
     "evidence"=>{"status"=>"tested","observed_at"=>"2026-12-15T03:30:00Z","digest"=>"b"*64}}.merge(overrides)
  end
  def approval(r, overrides = {})
    {"task_digest"=>r["task_digest"],"operation"=>r["operation"],"target_resource"=>r["target_resource"],
     "environment"=>r["environment"],"requested_scopes"=>r["requested_scopes"],"actor_ref"=>"actor://reviewer/1",
     "issued_at"=>"2026-12-15T03:45:00Z","expires_at"=>"2026-12-15T05:00:00Z","nonce"=>"n"*24}.merge(overrides)
  end
  def evaluate(r); ACAT::PolicyGateway.evaluate(r, now: NOW); end

  def test_safe_read_candidate
    assert_equal "allow_read_only_candidate", evaluate(request)["status"]
  end
  def test_production_requires_approval
    r=request("environment"=>"production")
    assert_equal "approval_required", evaluate(r)["status"]
    assert_equal false, evaluate(r)["authority_granted"]
  end
  def test_write_requires_approval
    r=request("operation"=>"write")
    assert_equal "approval_required", evaluate(r)["status"]
  end
  def test_customer_visible_requires_approval
    r=request("side_effects"=>["customer_visible"])
    assert_equal "approval_required", evaluate(r)["status"]
  end
  def test_paid_is_denied
    assert_equal "deny", evaluate(request("cost_tier"=>"paid"))["status"]
  end
  def test_unknown_evidence_holds
    assert_equal "hold", evaluate(request("evidence"=>{"status"=>"unknown"}))["status"]
  end
  def test_stale_evidence_holds
    e={"status"=>"tested","observed_at"=>"2026-12-10T00:00:00Z","digest"=>"b"*64}
    assert_equal "hold", evaluate(request("evidence"=>e))["status"]
  end
  def test_future_evidence_holds
    e={"status"=>"tested","observed_at"=>"2027-01-01T00:00:00Z","digest"=>"b"*64}
    assert_equal "hold", evaluate(request("evidence"=>e))["status"]
  end
  def test_approval_binding_matches_but_never_grants_authority
    r=request("operation"=>"write")
    result=evaluate(r.merge("approval"=>approval(r)))
    assert_equal "approval_required", result["status"]
    assert result["approval_binding_valid"]
    refute result["identity_authenticated"]
    refute result["signature_verified"]
    refute result["authority_granted"]
  end
  def test_task_digest_mismatch_invalidates_approval
    r=request("operation"=>"write")
    a=approval(r,"task_digest"=>"c"*64)
    refute evaluate(r.merge("approval"=>a))["approval_binding_valid"]
  end
  def test_scope_mutation_invalidates_approval
    r=request("operation"=>"write")
    a=approval(r)
    refute evaluate(r.merge("requested_scopes"=>["contents:write"],"approval"=>a))["approval_binding_valid"]
  end
  def test_expired_approval_invalid
    r=request("operation"=>"write")
    a=approval(r,"expires_at"=>"2026-12-15T03:59:00Z")
    refute evaluate(r.merge("approval"=>a))["approval_binding_valid"]
  end
  def test_restricted_data_write_denied
    assert_equal "deny", evaluate(request("operation"=>"write","data_classification"=>"restricted"))["status"]
  end
  def test_provider_allowlist
    assert_equal "hold", evaluate(request("provider"=>"unknown-provider"))["status"]
  end
  def test_report_never_executes
    result=evaluate(request)
    assert_equal "not_executed", result["execution"]
    refute result["provider_mutations"]
  end
end

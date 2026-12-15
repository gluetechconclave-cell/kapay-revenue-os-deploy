# frozen_string_literal: true
require "minitest/autorun"
require_relative "../scripts/acat-federated-adapter-conformance"
class FederatedAdapterConformanceTest < Minitest::Test
  E=ACAT::FederatedAdapterConformance
  def fixture
    d="sha256:#{'a'*64}"
    a={"adapter_id"=>"github-read","provider"=>"GitHub","contract_version"=>"1.0","runtime_plane"=>"assistant_control_plane",
      "observed_runtime_plane"=>"assistant_control_plane","declared_scopes"=>["contents:read","pull_requests:read"],
      "observed_scopes"=>["contents:read"],"declared_capabilities"=>["repository.read","workflow.read"],
      "observed_capabilities"=>["repository.read"],"data_classification"=>"internal","max_classification"=>"confidential",
      "environment"=>"preview","status"=>"active","cost_class"=>"free","operation_classes"=>["read"],
      "evidence_digest"=>d,"evidence_age_seconds"=>60,"idempotency_supported"=>true,"audit_supported"=>true,
      "human_approval_required"=>true,"timeout_ms"=>5000}
    {"manifest"=>{"inventory_id"=>"inv-064","policy_digest"=>d,"observed_at"=>1797330000,
      "max_age_seconds"=>3600,"environment"=>"preview","paid_actions_approved"=>false},"adapters"=>[a]}
  end
  def test_valid_contract_is_review_only
    r=E.evaluate(fixture);assert_equal "adapter_conformance_ready_for_human_review",r["decision"]
    refute r["authority"]["provider_invoked"]
  end
  def test_deterministic_digest
    assert_equal E.evaluate(fixture)["report_digest"],E.evaluate(fixture)["report_digest"]
  end
  def test_wildcard_scope_quarantines
    x=fixture;x["adapters"][0]["declared_scopes"]=["*"];assert_equal "quarantine",E.evaluate(x)["decision"]
  end
  def test_undeclared_scope_quarantines
    x=fixture;x["adapters"][0]["observed_scopes"]=["admin:write"];assert_equal "quarantine",E.evaluate(x)["decision"]
  end
  def test_undeclared_capability_quarantines
    x=fixture;x["adapters"][0]["observed_capabilities"]=["secret.export"];assert_equal "quarantine",E.evaluate(x)["decision"]
  end
  def test_classification_escalation_quarantines
    x=fixture;x["adapters"][0]["data_classification"]="restricted";x["adapters"][0]["max_classification"]="internal"
    assert_equal "quarantine",E.evaluate(x)["decision"]
  end
  def test_secret_key_quarantines
    x=fixture;x["adapters"][0]["api_key"]="do-not-store";assert_equal "quarantine",E.evaluate(x)["decision"]
  end
  def test_stale_evidence_holds
    x=fixture;x["adapters"][0]["evidence_age_seconds"]=3601;assert_equal "hold",E.evaluate(x)["decision"]
  end
  def test_inactive_provider_holds
    x=fixture;x["adapters"][0]["status"]="degraded";assert_equal "hold",E.evaluate(x)["decision"]
  end
  def test_runtime_plane_mismatch_holds
    x=fixture;x["adapters"][0]["observed_runtime_plane"]="project_runtime_plane";assert_equal "hold",E.evaluate(x)["decision"]
  end
  def test_unapproved_paid_capability_holds
    x=fixture;x["adapters"][0]["cost_class"]="paid";assert_equal "hold",E.evaluate(x)["decision"]
  end
  def test_mutating_adapter_requires_approval
    x=fixture;x["adapters"][0]["operation_classes"]=["write"];x["adapters"][0]["human_approval_required"]=false
    assert_equal "hold",E.evaluate(x)["decision"]
  end
  def test_financial_operation_requires_idempotency
    x=fixture;x["adapters"][0]["operation_classes"]=["financial"];x["adapters"][0]["idempotency_supported"]=false
    assert_equal "hold",E.evaluate(x)["decision"]
  end
  def test_duplicate_adapter_identity_quarantines
    x=fixture;x["adapters"]<<x["adapters"][0].dup;assert_equal "quarantine",E.evaluate(x)["decision"]
  end
  def test_authority_never_granted
    a=E.evaluate(fixture)["authority"]
    %w[provider_invoked credentials_accessed token_minted scopes_granted webhook_activated event_dispatched database_written route_changed production_mutation execution_authorized].each{|k|refute a[k]}
  end
end

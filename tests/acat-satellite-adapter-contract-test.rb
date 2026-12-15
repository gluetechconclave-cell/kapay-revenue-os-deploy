# frozen_string_literal: true
require "minitest/autorun"
require_relative "../scripts/acat-satellite-adapter-contract"

class ACSatelliteAdapterContractTest < Minitest::Test
  def manifest(overrides = {})
    {"schema_version"=>"1.0","adapter_id"=>"github-read","contract_version"=>"1.0.0","provider"=>"github",
     "resources"=>["repository"],"capabilities"=>["github.repository.read"],"scopes"=>["contents:read"],
     "read_only"=>true,"side_effects"=>["none"],"data_classification_max"=>"internal","cost_tier"=>"free",
     "timeout_ms"=>10000,"max_retries"=>2,"idempotency"=>"provider_supported",
     "evidence_max_age_seconds"=>3600,"credential_refs"=>["github.readonly"],"environments"=>["development","preview"],
     "enabled"=>false}.merge(overrides)
  end
  def validate(m); ACAT::SatelliteAdapterContract.validate(m); end

  def test_valid_manifest; assert validate(manifest)["valid"]; end
  def test_unknown_provider_rejected; refute validate(manifest("provider"=>"unknown"))["valid"]; end
  def test_wildcard_scope_rejected; refute validate(manifest("scopes"=>["*"]))["valid"]; end
  def test_duplicate_capability_rejected; refute validate(manifest("capabilities"=>["x.read","x.read"]))["valid"]; end
  def test_read_only_side_effect_rejected; refute validate(manifest("side_effects"=>["external"]))["valid"]; end
  def test_paid_tier_rejected; refute validate(manifest("cost_tier"=>"paid"))["valid"]; end
  def test_enabled_by_default_rejected; refute validate(manifest("enabled"=>true))["valid"]; end
  def test_secret_field_rejected; refute validate(manifest.merge("api_token"=>"do-not-store"))["valid"]; end
  def test_credential_reference_name_allowed; assert validate(manifest)["valid"]; end
  def test_timeout_bounds; refute validate(manifest("timeout_ms"=>999999))["valid"]; end
  def test_retry_bounds; refute validate(manifest("max_retries"=>99))["valid"]; end
  def test_unknown_environment_rejected; refute validate(manifest("environments"=>["production-ish"]))["valid"]; end
  def test_deterministic_manifest_digest
    assert_equal validate(manifest)["manifest_digest"], validate(manifest)["manifest_digest"]
  end
  def test_report_is_non_executing
    result=validate(manifest)
    assert_equal "not_executed", result["execution"]
    refute result["provider_mutations"]
  end
end

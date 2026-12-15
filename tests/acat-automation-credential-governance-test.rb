# frozen_string_literal: true
require "minitest/autorun"
require "json"
require_relative "../scripts/acat-automation-credential-governance"

class ACATAutomationCredentialGovernanceTest < Minitest::Test
  E = ACATAutomationCredentialGovernance

  def fixture
    JSON.parse(File.read(File.expand_path("fixtures/acat-automation-credential-governance-valid.json", __dir__)))
  end

  def test_design_only_plan_is_not_misreported_as_connected
    result = E.evaluate(fixture)
    assert_equal "credential_plan_coherent_for_human_review", result["decision"]
    assert_equal 9, result["provider_count"]
    assert_equal 0, result["verified_credential_count"]
    assert_equal 9, result["limitations"].length
  end

  def test_missing_provider_holds
    input = fixture
    input["providers"].pop
    assert_equal "hold", E.evaluate(input)["decision"]
  end

  def test_duplicate_secret_names_quarantine
    input = fixture
    input["providers"][1]["secret_name"] = input["providers"][0]["secret_name"]
    assert_equal "quarantine", E.evaluate(input)["decision"]
  end

  def test_noncanonical_secret_name_quarantines
    input = fixture
    input["providers"][0]["secret_name"] = "API_TOKEN_AUTOMATION"
    assert_equal "quarantine", E.evaluate(input)["decision"]
  end

  def test_global_generic_alias_quarantines
    input = fixture
    input["providers"][0]["global_generic_alias"] = true
    assert_equal "quarantine", E.evaluate(input)["decision"]
  end

  def test_provider_scoped_generic_environment_alias_is_allowed
    input = fixture
    input["providers"][0]["environment_alias"] = "API_TOKEN_AUTOMATION"
    assert_equal "credential_plan_coherent_for_human_review", E.evaluate(input)["decision"]
  end

  def test_wildcard_capability_quarantines
    input = fixture
    input["providers"][0]["capabilities"] = ["repository.*"]
    assert_equal "quarantine", E.evaluate(input)["decision"]
  end

  def test_secret_material_in_fixture_quarantines
    input = fixture
    input["providers"][0]["secret_value_in_fixture"] = true
    assert_equal "quarantine", E.evaluate(input)["decision"]
  end

  def test_missing_rotation_policy_holds
    input = fixture
    input["providers"][0]["rotation_policy_days"] = nil
    assert_equal "hold", E.evaluate(input)["decision"]
  end

  def test_missing_provider_scope_evidence_holds
    input = fixture
    input["mode"] = "live_evidence"
    input["providers"][0]["credential_status"] = "stored"
    input["providers"][0]["evidence_ref"] = "github://secret-metadata-check/abc123"
    input["providers"][0]["provider_scopes_verified"] = false
    assert_equal "hold", E.evaluate(input)["decision"]
  end

  def test_production_approval_without_human_evidence_quarantines
    input = fixture
    input["providers"][0]["credential_status"] = "production_approved"
    input["providers"][0]["human_approval_evidence"] = false
    assert_equal "quarantine", E.evaluate(input)["decision"]
  end

  def test_design_only_cannot_claim_live_credential_state
    input = fixture
    input["providers"][0]["credential_status"] = "authenticated"
    assert_equal "quarantine", E.evaluate(input)["decision"]
  end

  def test_live_evidence_requires_fresh_digest
    input = fixture
    input["mode"] = "live_evidence"
    provider = input["providers"][0]
    provider["credential_status"] = "authenticated"
    provider["evidence_ref"] = "github://secret-metadata-check/abc123"
    provider["evidence_digest"] = "sha256:" + ("a" * 64)
    provider["provider_scopes_verified"] = true
    provider["evidence_age_seconds"] = 4000
    assert_equal "hold", E.evaluate(input)["decision"]
  end

  def test_provider_invocation_is_out_of_scope
    input = fixture
    input["providers"][0]["provider_invoked"] = true
    assert_equal "quarantine", E.evaluate(input)["decision"]
  end

  def test_authority_is_never_granted
    E.evaluate(fixture)["authority"].each do |key, value|
      assert_equal(key == "human_review_required", value)
    end
  end

  def test_report_digest_is_deterministic
    assert_equal E.evaluate(fixture)["report_digest"], E.evaluate(fixture)["report_digest"]
  end
end

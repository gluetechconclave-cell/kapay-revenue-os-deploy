# frozen_string_literal: true
require "minitest/autorun"
require "yaml"
require_relative "../scripts/acat-collaboration-mesh"

class AcatCollaborationMeshTest < Minitest::Test
  def manifest
    YAML.safe_load_file("docs/registry/ACAT-3A43-COLLABORATION-MESH.yaml", permitted_classes: [], aliases: false)
  end

  def test_manifest_is_reviewable_and_write_disabled
    result = ACAT::CollaborationMesh.audit(manifest)
    assert_equal "human_review_required", result["decision"]
    assert_equal 12, result["provider_count"]
    refute result["runtime_actions"]["production_mutations"]
  end

  def test_duplicate_provider_is_rejected
    data = manifest
    data["providers"] << data["providers"].first.dup
    assert_includes ACAT::CollaborationMesh.audit(data)["errors"], "duplicate_provider_ids"
  end

  def test_unknown_provider_state_is_rejected
    data = manifest
    data["providers"][0]["evidence_state"] = "connected"
    assert_includes ACAT::CollaborationMesh.audit(data)["errors"], "provider_evidence_state_invalid"
  end

  def test_write_capability_is_rejected
    data = manifest
    data["providers"][0]["write_enabled"] = true
    assert_includes ACAT::CollaborationMesh.audit(data)["errors"], "provider_write_must_remain_disabled"
  end

  def test_unobserved_provider_cannot_claim_runtime
    data = manifest
    item = data["providers"].find { |p| p["evidence_state"] == "no_connector_tool_observed" }
    item["runtime_integration"] = "verified"
    assert_includes ACAT::CollaborationMesh.audit(data)["errors"], "unobserved_provider_runtime_must_be_unknown"
  end

  def test_missing_provider_list_is_rejected
    data = manifest
    data["providers"] = []
    assert_includes ACAT::CollaborationMesh.audit(data)["errors"], "providers_missing_or_empty"
  end

  def test_invalid_timestamp_is_rejected
    data = manifest
    data["snapshot_at"] = "not-a-date"
    assert_includes ACAT::CollaborationMesh.audit(data)["errors"], "snapshot_at_invalid"
  end

  def test_automatic_deploy_must_remain_false
    data = manifest
    data["promotion_policy"]["automatic_deploy"] = true
    assert_includes ACAT::CollaborationMesh.audit(data)["errors"], "policy_automatic_deploy_must_be_false"
  end

  def test_digest_is_deterministic
    a = ACAT::CollaborationMesh.audit(manifest)
    b = ACAT::CollaborationMesh.audit(manifest)
    assert_equal a["digest"], b["digest"]
  end
end

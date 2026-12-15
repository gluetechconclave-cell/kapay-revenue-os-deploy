# frozen_string_literal: true
require "minitest/autorun"
require "json"
require_relative "../scripts/acat-federated-integration-alignment"

class AcatFederatedIntegrationAlignmentTest < Minitest::Test
  A = ACAT::FederatedIntegrationAlignment

  def manifest
    JSON.parse(File.read("docs/registry/ACAT-3A45-FEDERATED-INTEGRATION-OBSERVABILITY.json"))
  end

  def test_current_snapshot_requires_hold
    assert_equal "hold", A.audit(manifest)["decision"]
  end

  def test_unknown_provider_status_is_quarantined
    data = manifest
    data["providers"][0]["status"] = "connected"
    assert_includes A.audit(data)["errors"], "provider_status_invalid"
    assert_equal "quarantine", A.audit(data)["decision"]
  end

  def test_provider_write_claim_is_rejected
    data = manifest
    data["providers"][0]["mutations"] = true
    assert_includes A.audit(data)["errors"], "provider_mutations_must_be_false"
  end

  def test_automatic_merge_is_rejected
    data = manifest
    data["policy"]["automatic_merge"] = true
    assert_includes A.audit(data)["errors"], "policy_automatic_merge_must_be_false"
  end

  def test_diverged_lineage_requires_hold
    data = manifest
    data["findings"] = []
    assert_equal "hold", A.audit(data)["decision"]
  end

  def test_stale_provider_requires_hold
    data = manifest
    data["candidate_line"]["ahead_by"] = 0
    data["candidate_line"]["behind_by"] = 0
    data["findings"] = []
    assert_equal "hold", A.audit(data)["decision"]
  end

  def test_duplicate_provider_ids_are_rejected
    data = manifest
    data["providers"][1]["id"] = data["providers"][0]["id"]
    assert_includes A.audit(data)["errors"], "duplicate_provider_ids"
  end

  def test_report_digest_is_deterministic
    assert_equal A.audit(manifest)["report_digest"], A.audit(manifest)["report_digest"]
  end
end

# frozen_string_literal: true
require "minitest/autorun"
require "yaml"
require_relative "../scripts/acat-lineage-convergence"

class AcatLineageConvergenceTest < Minitest::Test
  def manifest
    YAML.safe_load_file("docs/registry/ACAT-3A44-LINEAGE-CONVERGENCE.yaml", permitted_classes: [], aliases: false)
  end

  def test_diverged_lines_require_manual_reconciliation
    report = ACAT::LineageConvergence.audit(manifest)
    assert_equal "manual_reconciliation_required", report["decision"]
    assert_equal 2, report["candidate_count"]
    assert_equal 2, report["shared_path_count"]
  end

  def test_automatic_merge_is_rejected
    data = manifest
    data["policy"]["automatic_merge"] = true
    assert_includes ACAT::LineageConvergence.audit(data)["errors"], "policy_automatic_merge_must_be_false"
  end

  def test_invalid_sha_is_rejected
    data = manifest
    data["candidate_lines"][0]["head"] = "not-a-sha"
    assert_includes ACAT::LineageConvergence.audit(data)["errors"], "candidate_head_invalid"
  end

  def test_duplicate_candidate_ids_are_rejected
    data = manifest
    data["candidate_lines"][1]["id"] = data["candidate_lines"][0]["id"]
    assert_includes ACAT::LineageConvergence.audit(data)["errors"], "duplicate_candidate_ids"
  end

  def test_inconsistent_divergence_is_rejected
    data = manifest
    data["divergence"]["federation_vs_knowledge"]["behind_by"] = 0
    assert_includes ACAT::LineageConvergence.audit(data)["errors"], "divergence_claim_inconsistent"
  end

  def test_invalid_timestamp_is_rejected
    data = manifest
    data["snapshot_at"] = "yesterday"
    assert_includes ACAT::LineageConvergence.audit(data)["errors"], "snapshot_at_invalid"
  end

  def test_report_digest_is_deterministic
    a = ACAT::LineageConvergence.audit(manifest)
    b = ACAT::LineageConvergence.audit(manifest)
    assert_equal a["report_digest"], b["report_digest"]
  end
end

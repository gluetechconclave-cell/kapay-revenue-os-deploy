# frozen_string_literal: true
require "minitest/autorun"
require "yaml"
require_relative "../scripts/acat-federation-convergence"

class AcatFederationConvergenceTest < Minitest::Test
  def manifest
    YAML.safe_load_file("docs/registry/ACAT-3A42-FEDERATION-CONVERGENCE.yaml", permitted_classes: [], aliases: false)
  end

  def test_manifest_is_valid_and_requires_human_reconciliation
    report = ACAT::FederationConvergence.audit(manifest)
    assert_equal "human_reconciliation_required", report["decision"]
    assert_equal 6, report["candidate_count"]
    refute report["policy"]["automatic_merge"]
    refute report["policy"]["automatic_deploy"]
  end

  def test_duplicate_pr_is_invalid
    data = manifest
    data["candidates"] << data["candidates"].first.dup
    assert_includes ACAT::FederationConvergence.audit(data)["errors"], "duplicate_pr_ids"
  end

  def test_stage_collisions_are_visible
    report = ACAT::FederationConvergence.audit(manifest)
    assert_equal 2, report["stage_collisions"].length
  end

  def test_empty_candidate_list_is_invalid
    data = manifest
    data["candidates"] = []
    assert_equal "invalid_manifest", ACAT::FederationConvergence.audit(data)["decision"]
  end

  def test_digest_is_deterministic
    a = ACAT::FederationConvergence.audit(manifest)
    b = ACAT::FederationConvergence.audit(manifest)
    assert_equal a["digest"], b["digest"]
  end
end

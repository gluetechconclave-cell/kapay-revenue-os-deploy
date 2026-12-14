# frozen_string_literal: true
require "minitest/autorun"
require_relative "../scripts/acat-worker-provenance-audit"

class ACATWorkerProvenanceAuditTest < Minitest::Test
  def evidence
    {
      "deployed_worker" => {
        "version_number" => 42, "source" => "wrangler",
        "assets" => { "serve_directly" => true, "base_path" => "/" },
        "bindings" => [], "handlers_present" => false
      },
      "repository" => {
        "paths" => ["react-app/package.json", "react-app/src/main.jsx"],
        "pages_root" => "react-app", "source_commit" => nil,
        "asset_manifest_digest_match" => false, "asset_output_path" => nil
      },
      "worker_build" => {
        "root_directory" => "/", "production_deploy_command" => "npx wrangler preview"
      }
    }
  end

  def test_classifies_asset_only_candidate_without_claiming_provenance
    result = ACAT::WorkerProvenanceAudit.audit(evidence)
    assert_equal "static_assets_only_candidate", result["artifact_class"]
    assert_equal "blocked", result["status"]
    assert_equal false, result.dig("provenance", "asset_digest_match_verified")
  end

  def test_unresolved_source_commit_blocks
    result = ACAT::WorkerProvenanceAudit.audit(evidence)
    assert_includes result["findings"].map { |f| f["code"] }, "source_commit_unresolved"
  end

  def test_unresolved_asset_path_blocks
    result = ACAT::WorkerProvenanceAudit.audit(evidence)
    assert_includes result["findings"].map { |f| f["code"] }, "asset_output_path_unresolved"
  end

  def test_digest_match_and_exact_source_make_reviewable_only_with_config
    input = evidence
    input["repository"]["paths"] << "workers/static/wrangler.jsonc"
    input["repository"]["source_commit"] = "0123456789abcdef0123456789abcdef01234567"
    input["repository"]["asset_manifest_digest_match"] = true
    input["repository"]["asset_output_path"] = "workers/static/dist"
    input["worker_build"]["root_directory"] = "workers/static"
    input["worker_build"]["production_deploy_command"] = "npx wrangler deploy"
    result = ACAT::WorkerProvenanceAudit.audit(input)
    assert_equal "reviewable", result["status"]
    assert_empty result["findings"].select { |finding| %w[critical blocker high].include?(finding["severity"]) }
    assert_includes result["findings"].map { |finding| finding["code"] }, "static_assets_artifact_candidate"
  end

  def test_preview_command_is_rejected_for_production
    result = ACAT::WorkerProvenanceAudit.audit(evidence)
    assert_includes result["findings"].map { |f| f["code"] }, "preview_command_in_production"
  end

  def test_pages_worker_root_collision_is_detected
    input = evidence
    input["worker_build"]["root_directory"] = "react-app"
    assert_includes ACAT::WorkerProvenanceAudit.audit(input)["findings"].map { |f| f["code"] }, "worker_pages_root_collision"
  end

  def test_runtime_worker_is_not_misclassified_as_assets_only
    input = evidence
    input["deployed_worker"]["handlers_present"] = true
    assert_equal "worker_runtime_or_mixed", ACAT::WorkerProvenanceAudit.audit(input)["artifact_class"]
  end

  def test_no_side_effects
    safety = ACAT::WorkerProvenanceAudit.audit(evidence)["safety"]
    safety.each_value { |value| assert_equal false, value }
  end

  def test_deterministic_digest
    assert_equal ACAT::WorkerProvenanceAudit.audit(evidence)["digest"],
                 ACAT::WorkerProvenanceAudit.audit(evidence)["digest"]
  end

  def test_invalid_paths_rejected
    input = evidence
    input["repository"]["paths"] = "not-an-array"
    assert_raises(ArgumentError) { ACAT::WorkerProvenanceAudit.audit(input) }
  end
end

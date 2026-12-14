# frozen_string_literal: true
require "minitest/autorun"
require_relative "../scripts/acat-deployment-surface-audit"

class ACATDeploymentSurfaceAuditTest < Minitest::Test
  def evidence
    {
      "repository_paths" => ["react-app/package.json", "index.html", "scripts/audit.rb"],
      "pages" => { "root_directory" => "react-app" },
      "worker_build" => {
        "root_directory" => "/", "auto_build_enabled" => true, "previews_enabled" => false,
        "previews_base_config" => nil,
        "production_settings" => { "deploy_command" => "npx wrangler preview" }
      },
      "deployed_worker" => { "version_preview_enabled" => true }
    }
  end

  def test_current_evidence_is_blocked
    result = ACAT::DeploymentSurfaceAudit.audit(evidence)
    assert_equal "blocked", result["status"]
    codes = result["findings"].map { |f| f["code"] }
    assert_includes codes, "worker_source_config_missing"
    assert_includes codes, "worker_entrypoint_missing"
    assert_includes codes, "worker_build_previews_disabled"
    assert_includes codes, "worker_preview_config_missing"
    assert_includes codes, "preview_command_in_production_settings"
    assert_includes codes, "preview_semantics_mismatch"
  end

  def test_missing_worker_source_keeps_auto_build_as_high_risk
    result = ACAT::DeploymentSurfaceAudit.audit(evidence)
    assert_includes result["findings"].map { |f| f["code"] }, "auto_build_without_worker_source"
  end

  def test_valid_isolated_surfaces_are_reviewable
    input = evidence
    input["repository_paths"] += ["workers/api/wrangler.jsonc", "workers/api/src/index.ts"]
    input["worker_build"]["root_directory"] = "workers/api"
    input["worker_build"]["previews_enabled"] = true
    input["worker_build"]["previews_base_config"] = { "deploy_command" => "npx wrangler preview" }
    input["worker_build"]["production_settings"]["deploy_command"] = "npx wrangler deploy --env production"
    result = ACAT::DeploymentSurfaceAudit.audit(input)
    assert_equal "reviewable", result["status"]
    assert_empty result["findings"]
  end

  def test_same_root_is_flagged
    input = evidence
    input["repository_paths"] += ["workers/api/wrangler.toml", "workers/api/worker.js"]
    input["worker_build"]["root_directory"] = "react-app"
    input["worker_build"]["previews_enabled"] = true
    input["worker_build"]["previews_base_config"] = { "deploy_command" => "npx wrangler preview" }
    input["worker_build"]["production_settings"]["deploy_command"] = "npx wrangler deploy"
    assert_includes ACAT::DeploymentSurfaceAudit.audit(input)["findings"].map { |f| f["code"] }, "shared_build_root"
  end

  def test_preview_command_is_never_accepted_as_production_command
    input = evidence
    input["repository_paths"] += ["workers/api/wrangler.json", "workers/api/src/index.js"]
    input["worker_build"]["previews_enabled"] = true
    input["worker_build"]["previews_base_config"] = { "deploy_command" => "npx wrangler preview" }
    result = ACAT::DeploymentSurfaceAudit.audit(input)
    assert_includes result["findings"].map { |f| f["code"] }, "preview_command_in_production_settings"
  end

  def test_version_preview_and_git_preview_are_distinct
    result = ACAT::DeploymentSurfaceAudit.audit(evidence)
    mismatch = result["findings"].find { |f| f["code"] == "preview_semantics_mismatch" }
    assert_equal "info", mismatch["severity"]
  end

  def test_deterministic_digest
    assert_equal ACAT::DeploymentSurfaceAudit.audit(evidence)["digest"], ACAT::DeploymentSurfaceAudit.audit(evidence)["digest"]
  end

  def test_rejects_invalid_path_payload
    input = evidence
    input["repository_paths"] = "not-an-array"
    assert_raises(ArgumentError) { ACAT::DeploymentSurfaceAudit.audit(input) }
  end

  def test_no_side_effects_are_declared
    safety = ACAT::DeploymentSurfaceAudit.audit(evidence)["safety"]
    assert_equal false, safety["cloudflare_api_called"]
    assert_equal false, safety["configuration_changed"]
    assert_equal false, safety["worker_deployed"]
    assert_equal false, safety["production_mutated"]
    assert_equal false, safety["credentials_read"]
  end


  def test_worker_typescript_entrypoint_is_recognized
    input = evidence
    input["repository_paths"] += ["workers/api/wrangler.jsonc", "workers/api/src/index.ts"]
    input["worker_build"]["root_directory"] = "workers/api"
    input["worker_build"]["previews_enabled"] = true
    input["worker_build"]["previews_base_config"] = { "deploy_command" => "npx wrangler preview" }
    input["worker_build"]["production_settings"]["deploy_command"] = "npx wrangler deploy"
    result = ACAT::DeploymentSurfaceAudit.audit(input)
    refute_includes result["findings"].map { |f| f["code"] }, "worker_entrypoint_missing"
  end

  def test_worker_root_containing_pages_root_is_flagged
    input = evidence
    input["worker_build"]["root_directory"] = "/"
    input["worker_build"]["previews_enabled"] = true
    input["worker_build"]["previews_base_config"] = { "deploy_command" => "npx wrangler preview" }
    input["worker_build"]["production_settings"]["deploy_command"] = "npx wrangler deploy"
    assert_includes ACAT::DeploymentSurfaceAudit.audit(input)["findings"].map { |f| f["code"] }, "shared_build_root"
  end

end

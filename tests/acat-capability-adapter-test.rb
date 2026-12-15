# frozen_string_literal: true

require "minitest/autorun"
require "json"
require_relative "../scripts/acat-capability-adapter"

class ACATCapabilityAdapterTest < Minitest::Test
  def snapshot(provider: "github", resource: "repository", payload: {})
    {
      "provider" => provider,
      "resource" => resource,
      "observed_at" => "2026-12-14T06:00:00Z",
      "payload" => payload
    }
  end

  def test_normalizes_github_repository_to_stable_evidence_envelope
    result = ACAT::CapabilityAdapter.normalize(snapshot(payload: {
      "full_name" => "gluetechconclave-cell/kapay-revenue-os-deploy",
      "default_branch" => "main",
      "commit_sha" => "abc123",
      "files" => [{"path" => "README.md", "sha" => "blob123"}]
    }))
    assert_equal "acat.capability_evidence", result.fetch("schema")
    assert_equal 1, result.fetch("schema_version")
    assert_equal "github", result.fetch("provider")
    assert_equal "repository", result.fetch("resource")
    assert_equal "observed", result.fetch("status")
    assert_equal "main", result.dig("facts", "default_branch")
    assert_equal "abc123", result.dig("facts", "commit_sha")
    assert_match(/\Asha256:[0-9a-f]{64}\z/, result.fetch("evidence_digest"))
  end

  def test_normalizes_cloudflare_worker_without_promoting_deployment_to_approval
    result = ACAT::CapabilityAdapter.normalize(snapshot(provider: "cloudflare", resource: "worker",
      payload: {"name" => "acat-github-observer", "version" => "v1", "logs_enabled" => true,
                "traces_enabled" => true, "workers_dev_enabled" => false}))
    assert_equal "acat-github-observer", result.dig("facts", "name")
    assert_equal false, result.dig("facts", "workers_dev_enabled")
    assert_equal "observed", result.fetch("status")
    refute result.key?("production_approved")
  end

  def test_normalizes_supabase_project_health_without_exposing_connection_details
    result = ACAT::CapabilityAdapter.normalize(snapshot(provider: "supabase", resource: "project",
      payload: {"ref" => "project-ref", "status" => "ACTIVE_HEALTHY", "region" => "ap-southeast-1",
                "database_version" => "17.12"}))
    assert_equal "ACTIVE_HEALTHY", result.dig("facts", "status")
    refute result.to_json.include?("db.")
    refute result.to_json.include?("password")
  end

  def test_rejects_unknown_provider_resource_pair
    assert_raises(ACAT::CapabilityAdapter::ContractError) do
      ACAT::CapabilityAdapter.normalize(snapshot(provider: "unknown", resource: "admin",
        payload: {"token" => "do-not-export"}))
    end
  end

  def test_rejects_invalid_timestamp
    input = snapshot.merge("observed_at" => "yesterday")
    assert_raises(ACAT::CapabilityAdapter::ContractError) { ACAT::CapabilityAdapter.normalize(input) }
  end

  def test_digest_is_stable_and_changes_when_safe_facts_change
    one = snapshot(payload: {"default_branch" => "main"})
    two = snapshot(payload: {"default_branch" => "main"})
    three = snapshot(payload: {"default_branch" => "release"})
    assert_equal ACAT::CapabilityAdapter.normalize(one).fetch("evidence_digest"),
                 ACAT::CapabilityAdapter.normalize(two).fetch("evidence_digest")
    refute_equal ACAT::CapabilityAdapter.normalize(one).fetch("evidence_digest"),
                 ACAT::CapabilityAdapter.normalize(three).fetch("evidence_digest")
  end
end

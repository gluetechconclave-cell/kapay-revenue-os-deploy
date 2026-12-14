# frozen_string_literal: true

require "minitest/autorun"
require "json"
require "digest"
require_relative "../scripts/acat-evidence-federation"

class ACATEvidenceFederationTest < Minitest::Test
  NOW = "2026-12-14T06:30:00Z"

  def observation(provider, resource, payload, at = NOW)
    { "provider" => provider, "resource" => resource, "observed_at" => at, "payload" => payload }
  end

  def build(observations)
    ACATEvidenceFederation.build({ "generated_at" => NOW, "observations" => observations })
  end

  def test_federates_github_cloudflare_and_supabase
    items = [
      observation("github", "pull_request", { "number" => 23, "state" => "open", "draft" => true, "merged" => false, "head_sha" => "abc" }),
      observation("cloudflare", "pages_project", { "name" => "kapay-revenue-os", "production_branch" => "main", "source_repo" => "kapay-revenue-os-deploy" }),
      observation("supabase", "project", { "ref" => "project-ref", "status" => "ACTIVE_HEALTHY", "region" => "ap-southeast-1", "database_version" => "17.12.0.002", "engine" => "17" })
    ]
    result = build(items)
    assert_equal %w[cloudflare github supabase], result["providers"]
    assert_equal 3, result["coverage"]["observation_count"]
    assert_equal false, result["execution"]["network_access"]
  end

  def test_filters_provider_payload_to_allowlisted_fields
    item = observation("cloudflare", "worker_scripts", {
      "scripts" => [{ "id" => "acat-observer", "etag" => "hash", "secret" => "do-not-copy" }]
    })
    facts = build([item])["evidence"].first["facts"]
    refute_includes facts["scripts"].first.keys, "secret"
  end

  def test_rejects_duplicate_provider_resource_pairs
    item = observation("github", "pull_request", { "number" => 23 })
    assert_raises(ArgumentError) { build([item, item]) }
  end

  def test_rejects_stale_observation
    item = observation("github", "pull_request", { "number" => 23 }, "2026-12-10T00:00:00Z")
    assert_raises(ArgumentError) { build([item]) }
  end

  def test_rejects_future_observation
    item = observation("github", "pull_request", { "number" => 23 }, "2026-12-15T00:00:00Z")
    assert_raises(ArgumentError) { build([item]) }
  end

  def test_rejects_unsupported_source
    item = observation("unknown", "anything", {})
    assert_raises(ArgumentError) { build([item]) }
  end

  def test_digest_is_deterministic
    item = observation("github", "pull_request", { "number" => 23, "state" => "open" })
    assert_equal build([item])["snapshot_id"], build([item])["snapshot_id"]
  end

  def test_empty_snapshot_is_valid_but_has_no_provider_coverage
    result = build([])
    assert_equal 0, result["coverage"]["provider_count"]
    assert_equal [], result["providers"]
  end

  def test_committed_snapshot_has_valid_nested_and_outer_digests
    path = File.expand_path("../docs/evidence/ACAT-READONLY-FEDERATION-SNAPSHOT-2026-12-14.json", __dir__)
    snapshot = JSON.parse(File.read(path))
    snapshot.fetch("evidence").each do |entry|
      identity = entry.reject { |key, _| key == "evidence_digest" }
      expected = "sha256:#{Digest::SHA256.hexdigest(ACATEvidenceFederation.canonical(identity))}"
      assert_equal expected, entry["evidence_digest"], "#{entry['provider']}/#{entry['resource']} nested digest"
    end
    identity = snapshot.reject { |key, _| %w[snapshot_id coverage execution].include?(key) }
    expected = "sha256:#{Digest::SHA256.hexdigest(ACATEvidenceFederation.canonical(identity))}"
    assert_equal expected, snapshot["snapshot_id"]
    assert_equal 9, snapshot.dig("coverage", "observation_count")
  end

end

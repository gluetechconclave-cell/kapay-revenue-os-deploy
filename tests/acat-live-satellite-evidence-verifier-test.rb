# frozen_string_literal: true
require "minitest/autorun"
require "time"
require_relative "../scripts/acat-live-satellite-evidence-verifier"

class ACATLiveSatelliteEvidenceVerifierTest < Minitest::Test
  NOW = Time.iso8601("2026-12-15T04:33:07.544Z")

  def observation(provider = "github", id = "evidence-1")
    {
      "evidence_id" => id, "provider" => provider, "resource_type" => "repository",
      "resource_id" => "gluetechconclave-cell/kapay-revenue-os-deploy",
      "observed_at" => NOW.iso8601, "status" => "observed", "access_mode" => "read_only",
      "source_method" => "connected_github_api", "facts" => {"branch" => "main"},
      "limitations" => ["Point-in-time observation"]
    }
  end

  def batch(observations = [observation])
    {"schema_version" => "1.0", "observation_batch_id" => "test-batch",
     "observed_at" => NOW.iso8601, "observations" => observations}
  end

  def validate(input = batch)
    ACAT::LiveSatelliteEvidenceVerifier.validate(input, now: NOW)
  end

  def test_valid_read_only_observation_is_review_candidate_only
    result = validate
    assert result["valid"], result["errors"].inspect
    assert_equal "candidate_for_human_review", result["decision"]
    assert_equal false, result["authority_granted"]
    assert_equal "not_executed", result["execution"]
    assert_equal false, result["production_approved"]
    assert_equal 1, result["evidence_digests"].length
  end

  def test_rejects_unknown_provider
    assert_includes validate(batch([observation("unknown")]))["errors"], "observations[0]_provider_unsupported"
  end

  def test_rejects_write_capable_observation
    item = observation
    item["access_mode"] = "read_write"
    assert_includes validate(batch([item]))["errors"], "observations[0]_access_not_read_only"
  end

  def test_rejects_non_observed_status
    item = observation
    item["status"] = "configured"
    assert_includes validate(batch([item]))["errors"], "observations[0]_status_not_observed"
  end

  def test_rejects_stale_evidence
    item = observation
    item["observed_at"] = (NOW - 86_401).iso8601
    assert_includes validate(batch([item]))["errors"], "observations[0]_evidence_stale"
  end

  def test_rejects_future_evidence
    item = observation
    item["observed_at"] = (NOW + 120).iso8601
    assert_includes validate(batch([item]))["errors"], "observations[0]_evidence_from_future"
  end

  def test_rejects_duplicate_evidence_ids
    assert_includes validate(batch([observation, observation]))["errors"], "observations[1]_duplicate_evidence_id"
  end

  def test_rejects_secret_like_fields
    item = observation
    item["facts"]["access_token"] = "must-not-be-present"
    assert_includes validate(batch([item]))["errors"], "observations[0]_sensitive_key_detected"
  end

  def test_rejects_invalid_timestamp
    item = observation
    item["observed_at"] = "not-a-time"
    assert_includes validate(batch([item]))["errors"], "observations[0]_observed_at_invalid"
  end

  def test_rejects_batch_timestamp_drift
    item = observation
    item["observed_at"] = (NOW - 600).iso8601
    assert_includes validate(batch([item]))["errors"], "observations[0]_batch_time_mismatch"
  end

  def test_digest_is_deterministic_for_hash_key_order
    left = {"a" => 1, "b" => {"x" => 2, "y" => 3}}
    right = {"b" => {"y" => 3, "x" => 2}, "a" => 1}
    assert_equal ACAT::LiveSatelliteEvidenceVerifier.digest(left), ACAT::LiveSatelliteEvidenceVerifier.digest(right)
  end

  def test_rejects_empty_observation_batch
    assert_includes validate(batch([]))["errors"], "observations_must_be_nonempty_array"
  end
end

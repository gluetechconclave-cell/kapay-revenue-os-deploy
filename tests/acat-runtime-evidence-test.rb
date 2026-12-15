# frozen_string_literal: true

require "minitest/autorun"
require_relative "../scripts/acat-runtime-evidence"

class AcatRuntimeEvidenceTest < Minitest::Test
  NOW = Time.utc(2026, 12, 15, 4, 0, 0)
  def evidence(overrides = {})
    {
      "provider" => "github", "resource_type" => "workflow_run",
      "resource_id" => "run-123", "request_id" => "request-123",
      "observed_at" => "2026-12-15T03:00:00Z",
      "expires_at" => "2026-12-15T05:00:00Z",
      "status" => "observed",
      "facts" => {"conclusion" => "success", "attempt" => 2, "api_token" => "never"}
    }.merge(overrides)
  end

  def test_normalizes_and_redacts_sensitive_keys
    result = Acat::RuntimeEvidence.normalize(evidence, now: NOW)
    assert_equal "observed", result["status"]
    assert_equal({"attempt" => 2, "conclusion" => "success"}, result["facts"])
    refute result["facts"].key?("api_token")
    assert_match(/\A[a-f0-9]{64}\z/, result["evidence_digest"])
  end

  def test_digest_is_deterministic
    a = Acat::RuntimeEvidence.normalize(evidence, now: NOW)
    b = Acat::RuntimeEvidence.normalize(evidence, now: NOW)
    assert_equal a["evidence_digest"], b["evidence_digest"]
  end

  def test_rejects_unknown_provider
    assert_raises(ArgumentError) { Acat::RuntimeEvidence.normalize(evidence("provider" => "unknown"), now: NOW) }
  end

  def test_rejects_unapproved_resource
    assert_raises(ArgumentError) { Acat::RuntimeEvidence.normalize(evidence("resource_type" => "secrets"), now: NOW) }
  end

  def test_rejects_future_observation
    assert_raises(ArgumentError) { Acat::RuntimeEvidence.normalize(evidence("observed_at" => "2026-12-15T04:01:00Z"), now: NOW) }
  end

  def test_rejects_expired_evidence
    assert_raises(ArgumentError) { Acat::RuntimeEvidence.normalize(evidence("expires_at" => "2026-12-15T03:59:00Z"), now: NOW) }
  end

  def test_unavailable_cannot_smuggle_facts
    result = Acat::RuntimeEvidence.normalize(evidence("status" => "unavailable"), now: NOW)
    assert_empty result["facts"]
  end

  def test_rejects_duplicate_identity
    assert_raises(ArgumentError) { Acat::RuntimeEvidence.reconcile([evidence, evidence]) }
  end

  def test_reconcile_has_stable_order
    a = evidence("provider" => "supabase", "resource_type" => "project")
    b = evidence
    result = Acat::RuntimeEvidence.reconcile([a, b])
    assert_equal %w[github supabase], result.map { |x| x["provider"] }
  end
end

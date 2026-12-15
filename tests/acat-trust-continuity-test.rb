# frozen_string_literal: true
require "minitest/autorun"
require "base64"
require "openssl"
require_relative "../scripts/acat-trust-continuity"

class AcatTrustContinuityTest < Minitest::Test
  NOW = "2026-12-15T00:00:00Z"

  def setup
    @root = OpenSSL::PKey.generate_key("ED25519")
    @root_id = "root-2026-a"
    @root_entry = {
      "key_id" => @root_id, "algorithm" => "Ed25519", "public_key_pem" => @root.public_to_pem,
      "valid_from" => "2026-01-01T00:00:00Z", "valid_until" => "2027-01-01T00:00:00Z"
    }
    @registry = {
      "schema" => "acat.trust-registry", "version" => 1, "issuer" => "acat-root",
      "epoch" => 4, "issued_at" => "2026-12-14T23:00:00Z", "expires_at" => "2026-12-16T00:00:00Z",
      "keys" => [{ "key_id" => "provider-key-a", "provider" => "github" }]
    }
    @revocations = {
      "schema" => "acat.revocation-snapshot", "version" => 1, "issuer" => "acat-root",
      "epoch" => 9, "issued_at" => "2026-12-14T23:30:00Z", "expires_at" => "2026-12-16T00:00:00Z",
      "revoked_key_ids" => []
    }
  end

  def signed(payload)
    { "payload" => payload, "signature" => {
      "key_id" => @root_id, "algorithm" => "Ed25519",
      "value" => Base64.strict_encode64(@root.sign(nil, ACAT::TrustContinuity.canonical_json(payload)))
    } }
  end

  def input
    { "evaluation_time" => NOW, "trusted_root_keys" => [@root_entry],
      "minimum_epochs" => { "trust_registry" => 4, "revocation_snapshot" => 9 },
      "policy" => { "max_age_seconds" => 86_400 },
      "trust_registry" => signed(@registry), "revocation_snapshot" => signed(@revocations) }
  end

  def test_valid_signed_state_is_shadow_eligible
    report = ACAT::TrustContinuity.evaluate(input)
    assert_equal "eligible_for_trust_state_shadow_review", report["decision"]
    assert report["trust_registry"]["verified"]
    assert report["revocation_snapshot"]["verified"]
    refute report["runtime_actions"]["provider_calls"]
  end

  def test_invalid_signature_is_quarantined
    data = input
    data["revocation_snapshot"]["signature"]["value"] = Base64.strict_encode64("tampered")
    assert_equal "quarantine", ACAT::TrustContinuity.evaluate(data)["decision"]
  end

  def test_payload_tampering_is_quarantined
    data = input
    data["trust_registry"]["payload"]["issuer"] = "attacker"
    assert_equal "quarantine", ACAT::TrustContinuity.evaluate(data)["decision"]
  end

  def test_unknown_root_is_held
    data = input
    data["trust_registry"]["signature"]["key_id"] = "unknown"
    assert_equal "hold", ACAT::TrustContinuity.evaluate(data)["decision"]
  end

  def test_epoch_rollback_is_held
    data = input
    data["minimum_epochs"]["trust_registry"] = 5
    assert_includes ACAT::TrustContinuity.evaluate(data)["reasons"], "trust-registry_epoch_rollback"
  end

  def test_expired_snapshot_is_held
    data = input
    payload = @revocations.merge("expires_at" => "2026-12-14T23:59:00Z")
    data["revocation_snapshot"] = signed(payload)
    assert_equal "hold", ACAT::TrustContinuity.evaluate(data)["decision"]
  end

  def test_future_dated_registry_is_held
    data = input
    data["trust_registry"] = signed(@registry.merge("issued_at" => "2026-12-16T00:00:00Z"))
    assert_equal "hold", ACAT::TrustContinuity.evaluate(data)["decision"]
  end

  def test_duplicate_registry_keys_are_quarantined
    data = input
    keys = @registry["keys"] + [@registry["keys"].first]
    data["trust_registry"] = signed(@registry.merge("keys" => keys))
    assert_equal "quarantine", ACAT::TrustContinuity.evaluate(data)["decision"]
  end

  def test_duplicate_revocations_are_quarantined
    data = input
    data["revocation_snapshot"] = signed(@revocations.merge("revoked_key_ids" => ["provider-key-a", "provider-key-a"]))
    assert_equal "quarantine", ACAT::TrustContinuity.evaluate(data)["decision"]
  end

  def test_unknown_revocation_reference_is_quarantined
    data = input
    data["revocation_snapshot"] = signed(@revocations.merge("revoked_key_ids" => ["missing-key"]))
    assert_equal "quarantine", ACAT::TrustContinuity.evaluate(data)["decision"]
  end

  def test_expired_root_is_held
    data = input
    data["trusted_root_keys"][0]["valid_until"] = "2026-12-14T00:00:00Z"
    assert_equal "hold", ACAT::TrustContinuity.evaluate(data)["decision"]
  end

  def test_report_digest_is_deterministic
    assert_equal ACAT::TrustContinuity.evaluate(input)["report_digest"], ACAT::TrustContinuity.evaluate(input)["report_digest"]
  end

  def test_missing_revocation_snapshot_is_held
    data = input
    data["revocation_snapshot"] = nil
    assert_equal "hold", ACAT::TrustContinuity.evaluate(data)["decision"]
  end
end

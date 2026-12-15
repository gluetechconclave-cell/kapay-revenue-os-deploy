# frozen_string_literal: true
require "json"
require "openssl"
require "base64"
require_relative "../scripts/acat-cryptographic-attestation"
P = ACAT::CryptographicAttestation

def check(name, condition)
  raise "FAIL #{name}" unless condition
  puts "PASS #{name}"
end

def build_fixture
  now = "2026-12-15T01:00:00Z"
  private_keys = {}
  key_entries = %w[github cloudflare].map do |provider|
    key = OpenSSL::PKey.generate_key("ED25519")
    private_keys[provider] = key
    { "key_id" => "key-#{provider}", "provider" => provider, "issuer" => "#{provider}-issuer",
      "algorithm" => "Ed25519", "public_key_pem" => key.public_to_pem,
      "valid_from" => "2026-12-14T00:00:00Z", "valid_until" => "2026-12-16T00:00:00Z" }
  end
  trust = { "issued_at" => "2026-12-14T00:00:00Z", "expires_at" => "2026-12-16T00:00:00Z", "keys" => key_entries }
  revocations = { "observed_at" => "2026-12-15T00:55:00Z", "expires_at" => "2026-12-15T02:00:00Z", "revoked_key_ids" => [] }
  evidence = %w[github cloudflare].map.with_index do |provider, i|
    e = { "evidence_id" => "signed-#{i}", "provider" => provider, "issuer" => "#{provider}-issuer",
      "correlation_id" => "corr-40", "observed_at" => "2026-12-15T00:58:00Z",
      "expires_at" => "2026-12-15T01:30:00Z", "payload" => { "status" => "preview_ready", "revision" => "abc123" },
      "payload_digest" => P.sha256(P.canonical_json({ "status" => "preview_ready", "revision" => "abc123" })),
      "signature" => { "algorithm" => "Ed25519", "key_id" => "key-#{provider}", "value" => "" } }
    e["signature"]["value"] = Base64.strict_encode64(private_keys[provider].sign(nil, P.signed_bytes(e)))
    e
  end
  input = { "evaluation_time" => now, "policy" => { "max_evidence_age_seconds" => 3600,
    "max_revocation_age_seconds" => 3600, "minimum_independent_providers" => 2,
    "allowed_providers" => %w[github cloudflare] },
    "trust_registry" => trust, "expected_trust_registry_digest" => P.sha256(P.canonical_json(trust)),
    "revocation_snapshot" => revocations, "evidence" => evidence }
  [input, private_keys]
end

s, keys = build_fixture
check("valid Ed25519 evidence eligible", P.evaluate(s)["decision"] == "eligible_for_cryptographic_shadow_review")
check("deterministic report digest", P.evaluate(s)["report_digest"] == P.evaluate(s)["report_digest"])
s, = build_fixture; s["evidence"][0]["signature"]["value"] = Base64.strict_encode64("x" * 64)
check("tampered signature quarantined", P.evaluate(s)["decision"] == "quarantine")
s, = build_fixture; s["evidence"][0]["payload"]["status"] = "altered"
check("payload tampering quarantined", P.evaluate(s)["decision"] == "quarantine")
s, = build_fixture; s["expected_trust_registry_digest"] = "sha256:" + ("0" * 64)
check("trust registry pin mismatch quarantined", P.evaluate(s)["decision"] == "quarantine")
s, = build_fixture; s["revocation_snapshot"]["revoked_key_ids"] << "key-github"
check("revoked key quarantined", P.evaluate(s)["decision"] == "quarantine")
s, = build_fixture; s["evidence"][0]["issuer"] = "attacker"
check("issuer binding mismatch quarantined", P.evaluate(s)["decision"] == "quarantine")
s, = build_fixture; s["evidence"][0]["provider"] = "cloudflare"
check("provider binding mismatch quarantined", P.evaluate(s)["decision"] == "quarantine")
s, = build_fixture; s["revocation_snapshot"]["observed_at"] = "2026-12-14T20:00:00Z"
check("stale revocation snapshot held", P.evaluate(s)["decision"] == "hold")
s, = build_fixture; s["evidence"][0]["signature"]["algorithm"] = "RSA"
check("unsupported algorithm held", P.evaluate(s)["decision"] == "hold")
s, = build_fixture; s["evidence"][0]["signature"]["key_id"] = "unknown"
check("unknown key held", P.evaluate(s)["decision"] == "hold")
 s, keys = build_fixture
s["evidence"][0]["expires_at"] = "2026-12-15T00:59:00Z"
s["evidence"][0]["signature"]["value"] = Base64.strict_encode64(keys["github"].sign(nil, P.signed_bytes(s["evidence"][0])))
check("expired evidence held", P.evaluate(s)["decision"] == "hold")
s, = build_fixture; s["trust_registry"]["expires_at"] = "2026-12-15T00:59:00Z"; s["expected_trust_registry_digest"] = P.sha256(P.canonical_json(s["trust_registry"]))
check("expired trust registry held", P.evaluate(s)["decision"] == "hold")
 s, keys = build_fixture
s["evidence"][0]["observed_at"] = "2026-12-15T01:01:00Z"
s["evidence"][0]["signature"]["value"] = Base64.strict_encode64(keys["github"].sign(nil, P.signed_bytes(s["evidence"][0])))
check("future evidence held", P.evaluate(s)["decision"] == "hold")
s, = build_fixture; s["evidence"][1]["evidence_id"] = s["evidence"][0]["evidence_id"]
check("duplicate evidence id quarantined", P.evaluate(s)["decision"] == "quarantine")
s, = build_fixture; s["evidence"] = [s["evidence"][0]]
check("insufficient provider quorum held", P.evaluate(s)["decision"] == "hold")
s, = build_fixture; s["revocation_snapshot"]["expires_at"] = "2026-12-15T00:59:00Z"
check("expired revocation snapshot held", P.evaluate(s)["decision"] == "hold")
puts "16 tests, 16 assertions"

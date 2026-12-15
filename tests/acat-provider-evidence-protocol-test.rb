# frozen_string_literal: true
require "json"
require_relative "../scripts/acat-provider-evidence-protocol"
P = ACAT::ProviderEvidenceProtocol

def check(name, condition)
  raise "FAIL #{name}" unless condition
  puts "PASS #{name}"
end

def fixture
  base = {
    "correlation_id" => "corr-39",
    "evaluation_time" => "2026-12-14T10:00:00Z",
    "policy" => { "max_age_seconds" => 3600, "minimum_independent_providers" => 2,
      "allowed_providers" => ["github", "cloudflare", "supabase", "exa"] },
    "evidence" => []
  }
  %w[github cloudflare].each_with_index do |provider, i|
    base["evidence"] << {
      "evidence_id" => "ev-#{i}", "provider" => provider, "issuer" => "#{provider}-attestor",
      "source" => "resource-#{provider}", "correlation_id" => "corr-39",
      "observed_at" => "2026-12-14T09:45:00Z", "expires_at" => "2026-12-14T11:00:00Z",
      "classification" => "public_metadata", "payload_digest" => "sha256:" + ("a" * 64),
      "signature_verified" => true, "claims" => { "deployment_state" => "preview_ready" }
    }
  end
  base
end

s = fixture
check("valid independent evidence eligible", P.evaluate(s)["decision"] == "eligible_for_cross_system_shadow_review")
check("deterministic digest", P.evaluate(s)["report_digest"] == P.evaluate(s)["report_digest"])
s = fixture; s["evidence"][1]["correlation_id"] = "wrong"
check("correlation mismatch held", P.evaluate(s)["decision"] == "hold")
s = fixture; s["evidence"][1]["payload_digest"] = "bad"
check("invalid digest held", P.evaluate(s)["decision"] == "hold")
s = fixture; s["evidence"][0]["signature_verified"] = false
check("unverified signature held", P.evaluate(s)["decision"] == "hold")
s = fixture; s["evidence"][0]["observed_at"] = "2026-12-14T10:01:00Z"
check("future evidence held", P.evaluate(s)["decision"] == "hold")
s = fixture; s["evidence"][0]["observed_at"] = "2026-12-14T07:00:00Z"
check("stale evidence held", P.evaluate(s)["decision"] == "hold")
s = fixture; s["evidence"][0]["expires_at"] = "2026-12-14T09:59:00Z"
check("expired evidence held", P.evaluate(s)["decision"] == "hold")
s = fixture; s["evidence"][1]["provider"] = "github"
check("single provider quorum held", P.evaluate(s)["decision"] == "hold")
s = fixture; s["evidence"][1]["evidence_id"] = s["evidence"][0]["evidence_id"]
check("duplicate evidence quarantined", P.evaluate(s)["decision"] == "quarantine")
s = fixture; s["evidence"][1]["claims"]["deployment_state"] = "production_failed"
check("cross-provider contradiction quarantined", P.evaluate(s)["decision"] == "quarantine")
s = fixture; s["evidence"][0]["provider"] = "unknown"
check("provider not allowlisted held", P.evaluate(s)["decision"] == "hold")
s = fixture; s["evidence"] = []
check("empty evidence held", P.evaluate(s)["decision"] == "hold")
s = fixture; s["evidence"][0]["issuer"] = ""
check("missing issuer held", P.evaluate(s)["decision"] == "hold")
s = fixture; s["evidence"][0]["classification"] = ""
check("missing classification held", P.evaluate(s)["decision"] == "hold")
s = fixture; s["evidence"][0]["source"] = ""
check("missing source held", P.evaluate(s)["decision"] == "hold")
s = fixture; s["correlation_id"] = ""
check("missing correlation held", P.evaluate(s)["decision"] == "hold")
s = fixture; s["evidence"][0]["claims"] = { "same_fact" => "yes" }; s["evidence"][1]["claims"] = { "other_fact" => "no" }
check("non-overlapping claims do not conflict", P.evaluate(s)["decision"] == "eligible_for_cross_system_shadow_review")
puts "17 tests, 17 assertions"

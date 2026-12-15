# frozen_string_literal: true
require "json"
require_relative "../scripts/acat-federated-runtime-attestation-resilience"
E = ACAT::FederatedRuntimeAttestationResilience

def check(name, condition)
  raise "FAIL: #{name}" unless condition
  puts "PASS: #{name}"
end

def fixture
  { "evaluation_time" => "2026-12-15T06:00:00Z",
    "policy" => { "max_heartbeat_age_seconds" => 600 },
    "satellites" => [
      { "satellite_id" => "cognitive", "issuer" => "issuer-a",
        "attestation_digest" => "sha256:" + "a" * 64,
        "verifier_report_digest" => "sha256:" + "b" * 64,
        "independent_verifier" => true, "verification_decision" => "pass",
        "heartbeat_at" => "2026-12-15T05:59:00Z", "health_status" => "healthy",
        "expected_capabilities" => %w[reasoning retrieval],
        "observed_capabilities" => %w[reasoning retrieval] },
      { "satellite_id" => "verification", "issuer" => "issuer-b",
        "attestation_digest" => "sha256:" + "c" * 64,
        "verifier_report_digest" => "sha256:" + "d" * 64,
        "independent_verifier" => true, "verification_decision" => "pass",
        "heartbeat_at" => "2026-12-15T05:58:00Z", "health_status" => "healthy",
        "expected_capabilities" => %w[verification], "observed_capabilities" => %w[verification] }
    ],
    "route_observations" => [
      { "route_id" => "route-1", "selected_satellite_id" => "cognitive",
        "proposal_digest" => "sha256:" + "e" * 64, "expected_outcome" => "success",
        "actual_outcome" => "success", "latency_ms" => 120, "latency_ceiling_ms" => 500,
        "security_violation" => false }
    ],
    "recovery_observations" => [
      { "satellite_id" => "cognitive", "circuit_breaker_state" => "closed",
        "successful_probes" => 0, "required_successful_probes" => 2, "security_violation" => false }
    ] }
end

def mutate_digestless(s)
  s
end

s = fixture
check("valid federation eligible", E.evaluate(s)["decision"] == "runtime_attestation_resilience_coherent_for_human_review")
check("deterministic digest", E.evaluate(s)["report_digest"] == E.evaluate(s)["report_digest"])
s = fixture; s["satellites"][0]["heartbeat_at"] = "2026-12-15T05:00:00Z"
check("stale heartbeat held", E.evaluate(s)["decision"] == "hold")
s = fixture; s["satellites"][0]["observed_capabilities"] << "payment_write"
check("undeclared capability quarantined", E.evaluate(s)["decision"] == "quarantine")
s = fixture; s["satellites"][0]["observed_capabilities"].delete("retrieval")
check("missing expected capability held", E.evaluate(s)["decision"] == "hold")
s = fixture; s["satellites"][1] = s["satellites"][0].dup
check("duplicate satellite quarantined", E.evaluate(s)["decision"] == "quarantine")
s = fixture; s["satellites"][0]["independent_verifier"] = false
check("unverified attestation held", E.evaluate(s)["decision"] == "hold")
s = fixture; s["satellites"][0]["heartbeat_at"] = "2026-12-15T07:00:00Z"
check("future heartbeat held", E.evaluate(s)["decision"] == "hold")
s = fixture; s["route_observations"][0]["actual_outcome"] = "timeout"
check("route outcome drift held", E.evaluate(s)["decision"] == "hold")
s = fixture; s["route_observations"][0]["security_violation"] = true
check("route security violation quarantined", E.evaluate(s)["decision"] == "quarantine")
s = fixture; s["route_observations"][0]["latency_ms"] = 900
check("route latency ceiling held", E.evaluate(s)["decision"] == "hold")
s = fixture; s["route_observations"][0]["selected_satellite_id"] = "unknown"
check("unattested route target held", E.evaluate(s)["decision"] == "hold")
s = fixture; s["recovery_observations"][0]["circuit_breaker_state"] = "half_open"
s["recovery_observations"][0]["successful_probes"] = 1
check("insufficient half-open probes held", E.evaluate(s)["decision"] == "hold")
s = fixture; s["recovery_observations"][0]["circuit_breaker_state"] = "open"
s["recovery_observations"][0]["successful_probes"] = 1
check("open breaker inconsistent evidence held", E.evaluate(s)["decision"] == "hold")
s = fixture; s["recovery_observations"][0]["security_violation"] = true
check("recovery security violation quarantined", E.evaluate(s)["decision"] == "quarantine")
s = fixture; s["satellites"][0]["attestation_digest"] = "invalid"
check("invalid digest held", E.evaluate(s)["decision"] == "hold")
s = fixture; s["satellites"][0]["health_status"] = "unavailable"
check("unavailable satellite quarantined", E.evaluate(s)["decision"] == "quarantine")
s = fixture; s["route_observations"] = Array.new(257) { s["route_observations"][0] }
check("excessive routes held", E.evaluate(s)["decision"] == "hold")
s = fixture; s["evaluation_time"] = "not-a-time"
check("malformed evaluation time held", E.evaluate(s)["decision"] == "hold")
s = { "unexpected" => true }
check("malformed manifest never crashes", E.evaluate(s)["decision"] == "hold" || E.evaluate(s)["decision"] == "quarantine")
puts "19 tests, 19 assertions"

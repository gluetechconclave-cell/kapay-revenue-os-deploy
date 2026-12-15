# frozen_string_literal: true
require "json"
require_relative "../scripts/acat-cross-satellite-qbranch-evaluation"
E = ACAT::CrossSatelliteQBranchEvaluation

def check(name, condition)
  raise "FAIL: #{name}" unless condition
  puts "PASS: #{name}"
end

def fixture
  JSON.parse(File.read(File.join(__dir__, "fixtures/acat-cross-satellite-qbranch-evaluation-valid.json")))
end

s = fixture
r = E.evaluate(s)
check("synthetic cross-satellite evidence coherent", r["decision"] == "cross_satellite_evidence_coherent_for_human_review")
check("unique best Q-Branch candidate reserved for human review", r["qbranch_decision"] == "best_candidate_for_human_review" && r["qbranch_candidates"].find { |x| x["candidate_id"] == "qbranch-strict-rest-v1" }["score"] == 100.0)

s = fixture
s["providers"].find { |x| x["provider"] == "cloudflare" }["details"]["latest_preview"]["commit_sha"] = "aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa"
check("cross-provider commit mismatch quarantined", E.evaluate(s)["decision"] == "quarantine")

s = fixture
s["providers"].first["observed_at"] = "2026-12-14T00:00:00Z"
check("stale provider evidence held", E.evaluate(s)["reasons"].include?("provider_evidence_stale:github"))

s = fixture
s["providers"].first["details"]["all_required_checks_passed"] = false
check("non-green CI held", E.evaluate(s)["decision"] == "hold")

s = fixture
s["qbranch_candidates"][1]["metrics"] = s["qbranch_candidates"][0]["metrics"].dup
check("equal Q-Branch scores do not auto-select", E.evaluate(s)["qbranch_decision"] == "hold")

s = fixture
s["qbranch_candidates"][0]["gates"]["provider_mutations"] = true
r = E.evaluate(s)
check("mutation-capable candidate excluded", r["qbranch_candidates"].find { |x| x["candidate_id"] == "qbranch-strict-rest-v1" }["eligible_for_comparison"] == false)

s = fixture
s["qbranch_candidates"] = []
check("empty Q-Branch set is not evaluated", E.evaluate(s)["qbranch_decision"] == "not_evaluated")

s = fixture
s["qbranch_candidates"] << "malformed"
check("malformed Q-Branch candidate forces hold", E.evaluate(s)["qbranch_decision"] == "hold")

s = fixture
s["qbranch_candidates"][1]["candidate_id"] = s["qbranch_candidates"][0]["candidate_id"]
check("duplicate Q-Branch identity forces hold", E.evaluate(s)["qbranch_decision"] == "hold")

live_path = File.expand_path("../docs/evidence/acat-live-satellite-snapshot-2026-12-15.json", __dir__)
live = JSON.parse(File.read(live_path))
live["evaluation_time"] = live["observed_at"]
live_report = E.evaluate(live)
check("live snapshot binds GitHub head to Pages preview", live_report.dig("metrics", "lineage", "github_to_cloudflare_preview_commit") == "exact_match")
check("live snapshot holds known Supabase governance risks", live_report["decision"] == "hold" && live_report["reasons"].any? { |x| x.start_with?("supabase_risk:") })
check("Supabase source lineage remains unproven", live_report.dig("metrics", "lineage", "github_to_supabase_migrations") == "unproven")

r1 = E.evaluate(fixture)
r2 = E.evaluate(fixture)
check("report digest deterministic", r1["report_digest"] == r2["report_digest"])
check("provider evidence digests are bound", r1.dig("metrics", "provider_evidence_digests").keys.sort == %w[cloudflare github supabase])
check("authority remains disabled", r1["authority"].values_at("provider_invoked", "credentials_accessed", "database_written", "adapter_activated", "production_mutation", "execution_authorized").all? { |v| v == false })

s = fixture
s["authority"]["adapter_activated"] = true
check("claimed snapshot authority quarantined", E.evaluate(s)["decision"] == "quarantine")

s = fixture
s["lineage"].delete("independent_verifier_report_digest")
check("missing release verifier evidence held", E.evaluate(s)["reasons"].include?("independent_verifier_report_digest_invalid"))

check("malformed input quarantined", E.evaluate("bad")["decision"] == "quarantine")
puts "19 tests, 19 assertions"

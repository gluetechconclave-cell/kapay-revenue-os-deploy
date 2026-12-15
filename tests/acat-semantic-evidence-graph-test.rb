#!/usr/bin/env ruby
# frozen_string_literal: true
require "json"
require_relative "../scripts/acat-semantic-evidence-graph"

P = ACAT::SemanticEvidenceGraph
NOW = "2026-12-15T02:00:00Z"
def fixture
  {
    "evaluation_time" => NOW,
    "policy" => { "max_evidence_age_seconds" => 86_400 },
    "claims" => [{ "id" => "claim-a" }, { "id" => "claim-b" }],
    "evidence" => [
      { "id" => "ev-a", "source_id" => "github:run:1", "provider" => "github", "observed_at" => "2026-12-15T01:00:00Z", "expires_at" => "2026-12-16T01:00:00Z", "cryptographically_verified" => true },
      { "id" => "ev-b", "source_id" => "supabase:snapshot:1", "provider" => "supabase", "observed_at" => "2026-12-15T01:10:00Z", "expires_at" => "2026-12-16T01:10:00Z", "cryptographically_verified" => true }
    ],
    "relations" => [
      { "type" => "supports", "from" => "claim-a", "to" => "ev-a" },
      { "type" => "supports", "from" => "claim-b", "to" => "ev-b" }
    ]
  }
end
$count = 0
def check(name, condition)
  abort "FAIL: #{name}" unless condition
  $count += 1
  puts "PASS: #{name}"
end
s = fixture
check("coherent graph eligible for review", P.evaluate(s)["decision"] == "coherent_for_review")
s = fixture; s["relations"] << { "type" => "refutes", "from" => "claim-a", "to" => "ev-b" }
check("support and refutation held", P.evaluate(s)["decision"] == "hold")
s = fixture; s["relations"] << { "type" => "contradicts", "from" => "claim-a", "to" => "claim-b" }
check("explicit contradiction held not auto-resolved", P.evaluate(s)["decision"] == "hold")
s = fixture; s["evidence"][0]["cryptographically_verified"] = false
check("unverified upstream evidence held", P.evaluate(s)["decision"] == "hold")
s = fixture; s["evidence"][0]["observed_at"] = "2026-12-10T00:00:00Z"
check("stale evidence held", P.evaluate(s)["decision"] == "hold")
s = fixture; s["relations"][0]["to"] = "missing"
check("dangling evidence quarantined", P.evaluate(s)["decision"] == "quarantine")
s = fixture; s["claims"] << { "id" => "claim-a" }
check("duplicate claim quarantined", P.evaluate(s)["decision"] == "quarantine")
s = fixture; s["relations"][0]["type"] = "invented"
check("unknown relation quarantined", P.evaluate(s)["decision"] == "quarantine")
s = fixture; s["claims"][0]["id"] = ""
check("invalid claim identity quarantined", P.evaluate(s)["decision"] == "quarantine")
s = fixture; s["evidence"][0]["source_id"] = ""
check("missing provenance held", P.evaluate(s)["decision"] == "hold")
s = fixture
a = P.evaluate(s); b = P.evaluate(s)
check("report digest deterministic", a["report_digest"] == b["report_digest"])
check("automatic truth selection always false", a["authority"]["truth_selected_automatically"] == false)
puts "#{$count} tests passed"

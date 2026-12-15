# frozen_string_literal: true
require "json"
require_relative "../scripts/acat-verified-skill-replication"
E = ACAT::VerifiedSkillReplication

def check(name, condition)
  raise "FAIL: #{name}" unless condition
  puts "PASS: #{name}"
end

def fixture
  digest = ->(char) { "sha256:" + char * 64 }
  branch = ->(id, target, start) {
    { "branch_id" => id, "target_satellite_id" => target,
      "benchmark_digest" => digest.call("a"), "artifact_digest" => digest.call("b"),
      "independent_review" => true,
      "train_case_ids" => ["train-#{start}-1", "train-#{start}-2"],
      "holdout_case_ids" => (1..6).map { |n| "hold-#{start}-#{n}" },
      "baseline" => { "accuracy" => 0.80, "brier_score" => 0.20, "latency_ms" => 100.0, "cost_units" => 10.0 },
      "candidate" => { "accuracy" => 0.84, "brier_score" => 0.17, "latency_ms" => 95.0, "cost_units" => 9.0 } }
  }
  { "manifest" => { "skill_id" => "skill.summarize", "skill_version" => "1.2.0",
      "source_satellite_id" => "research", "target_satellite_ids" => %w[cognitive verification],
      "benchmark_digest" => digest.call("a"), "evaluation_policy_digest" => digest.call("c"),
      "independent_reviewer_ids" => ["reviewer-1"],
      "acceptance_policy" => { "minimum_accuracy_delta" => 0.0, "maximum_brier_delta" => 0.0,
        "maximum_latency_ratio" => 1.1, "maximum_cost_ratio" => 1.1, "minimum_holdout_cases_per_branch" => 5 } },
    "skill_artifact" => { "artifact_type" => "procedure", "artifact_digest" => digest.call("b"),
      "tests_digest" => digest.call("d"), "content" => { "steps" => ["retrieve", "verify", "summarize"] } },
    "q_branches" => [branch.call("q-a", "cognitive", "a"), branch.call("q-b", "verification", "b")] }
end

s = fixture
check("valid skill eligible for review", E.evaluate(s)["decision"] == "skill_replication_eligible_for_human_review")
check("report digest deterministic", E.evaluate(s)["report_digest"] == E.evaluate(s)["report_digest"])
s = fixture; s["q_branches"][0]["candidate"]["accuracy"] = 0.70
check("accuracy regression held", E.evaluate(s)["decision"] == "hold")
s = fixture; s["q_branches"][0]["candidate"]["brier_score"] = 0.40
check("calibration regression held", E.evaluate(s)["decision"] == "hold")
s = fixture; s["q_branches"][0]["candidate"]["latency_ms"] = 150.0
check("latency regression held", E.evaluate(s)["decision"] == "hold")
s = fixture; s["q_branches"][0]["candidate"]["cost_units"] = 15.0
check("cost regression held", E.evaluate(s)["decision"] == "hold")
s = fixture; s["q_branches"][0]["holdout_case_ids"] = ["one"]
check("insufficient holdout held", E.evaluate(s)["decision"] == "hold")
s = fixture; s["q_branches"][0]["train_case_ids"] << s["q_branches"][0]["holdout_case_ids"][0]
check("train holdout overlap quarantined", E.evaluate(s)["decision"] == "quarantine")
s = fixture; s["q_branches"][1]["branch_id"] = s["q_branches"][0]["branch_id"]
check("duplicate q branch quarantined", E.evaluate(s)["decision"] == "quarantine")
s = fixture; s["q_branches"][0]["benchmark_digest"] = "sha256:" + "f" * 64
check("benchmark mismatch quarantined", E.evaluate(s)["decision"] == "quarantine")
s = fixture; s["q_branches"][0]["artifact_digest"] = "sha256:" + "f" * 64
check("artifact mismatch quarantined", E.evaluate(s)["decision"] == "quarantine")
s = fixture; s["q_branches"][0]["independent_review"] = false
check("missing independent review held", E.evaluate(s)["decision"] == "hold")
s = fixture; s["skill_artifact"]["content"]["api_keys"] = ["secret"]
check("credential material quarantined", E.evaluate(s)["decision"] == "quarantine")
s = fixture; s["skill_artifact"]["content"]["model_weights"] = "weights"
check("model weights quarantined", E.evaluate(s)["decision"] == "quarantine")
s = fixture; s["skill_artifact"]["content"]["execution_authority"] = true
check("execution authority transfer quarantined", E.evaluate(s)["decision"] == "quarantine")
s = fixture; s["manifest"]["target_satellite_ids"] << "cognitive"
check("duplicate target quarantined", E.evaluate(s)["decision"] == "quarantine")
s = fixture; s["manifest"]["target_satellite_ids"] << "research"
check("source target overlap quarantined", E.evaluate(s)["decision"] == "quarantine")
s = fixture; s["manifest"]["independent_reviewer_ids"] = []
check("reviewer missing held", E.evaluate(s)["decision"] == "hold")
s = fixture; s["skill_artifact"]["artifact_type"] = "binary_executable"
check("non allowlisted artifact held", E.evaluate(s)["decision"] == "hold")
s = fixture; s["q_branches"][0]["holdout_case_ids"] += s["q_branches"][0]["train_case_ids"]
check("duplicate case identity quarantined", E.evaluate(s)["decision"] == "quarantine")
s = { "unexpected" => true }
check("malformed input never crashes", %w[hold quarantine].include?(E.evaluate(s)["decision"]))
puts "20 tests, 20 assertions"

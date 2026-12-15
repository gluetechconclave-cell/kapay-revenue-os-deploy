# frozen_string_literal: true
require "minitest/autorun"
require "json"
require_relative "../scripts/acat-federated-evidence-feedback-loop"
class FederatedEvidenceFeedbackLoopTest < Minitest::Test
 E=ACAT::FederatedEvidenceFeedbackLoop
 def fixture;JSON.parse(File.read(File.expand_path("fixtures/acat-federated-evidence-feedback-loop-valid.json",__dir__)));end
 def test_valid_feedback_is_review_only
  r=E.evaluate(fixture);assert_equal "feedback_coherent_for_human_knowledge_review",r["decision"]
  assert_equal "support",r["claim_reviews"][0]["candidate_disposition_for_knowledge_review"];refute r["authority"]["memory_written"]
 end
 def test_deterministic;assert_equal E.evaluate(fixture)["report_digest"],E.evaluate(fixture)["report_digest"];end
 def test_conflict_holds
  x=fixture;x["feedback_events"][1]["disposition"]="refute";r=E.evaluate(x);assert_equal "hold",r["decision"]
  assert_includes r["holds"],"claim-1:conflicting_feedback_requires_semantic_review"
 end
 def test_duplicate_event_quarantines;x=fixture;x["feedback_events"]<<x["feedback_events"][0].dup;assert_equal "quarantine",E.evaluate(x)["decision"];end
 def test_duplicate_sequence_quarantines
  x=fixture;duplicate=x["feedback_events"][1].dup;duplicate["event_id"]="fb-3";duplicate["satellite_id"]="cognitive";duplicate["sequence"]=1
  x["feedback_events"]<<duplicate
  assert_equal "quarantine",E.evaluate(x)["decision"]
 end
 def test_bad_attestation_digest_quarantines;x=fixture;x["feedback_events"][0]["trust_report_digest"]="bad";assert_equal "quarantine",E.evaluate(x)["decision"];end
 def test_missing_reviewer_holds;x=fixture;x["feedback_events"][0]["independent_review"]=false;assert_equal "hold",E.evaluate(x)["decision"];end
 def test_insufficient_sample_holds;x=fixture;x["feedback_events"].pop;assert_equal "hold",E.evaluate(x)["decision"];end
 def test_unknown_satellite_quarantines;x=fixture;x["feedback_events"][0]["satellite_id"]="rogue";assert_equal "quarantine",E.evaluate(x)["decision"];end
 def test_low_source_diversity_holds;x=fixture;x["feedback_events"].each{|e|e["source_ids"]=["same-source"]};assert_equal "hold",E.evaluate(x)["decision"];end
 def test_bad_confidence_quarantines;x=fixture;x["feedback_events"][0]["confidence"]=1.2;assert_equal "quarantine",E.evaluate(x)["decision"];end
end

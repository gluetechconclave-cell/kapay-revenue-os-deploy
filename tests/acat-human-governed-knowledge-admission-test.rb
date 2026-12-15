# frozen_string_literal: true
require "minitest/autorun"
require_relative "../scripts/acat-human-governed-knowledge-admission"
class HumanGovernedKnowledgeAdmissionTest < Minitest::Test
 E=ACAT::HumanGovernedKnowledgeAdmission
 def packet
  u={"schema"=>"acat.federated-evidence-feedback-report","version"=>1,"feedback_batch_id"=>"batch-3a54-001",
   "decision"=>"feedback_coherent_for_human_knowledge_review",
   "claim_reviews"=>[{"claim_id"=>"claim-1","candidate_disposition_for_knowledge_review"=>"support","holds"=>[]}],
   "holds"=>[],"quarantine_reasons"=>[],
   "authority"=>{"memory_written"=>false,"knowledge_promoted"=>false,"trust_changed"=>false,"permissions_changed"=>false,
    "runtime_route_changed"=>false,"provider_invoked"=>false,"event_dispatched"=>false,"database_written"=>false,
    "production_mutation"=>false,"human_review_required"=>true}}
  u["report_digest"]=E.digest(u)
  a={"schema"=>"acat.human-knowledge-admission-approval","version"=>1,"approval_id"=>"approval-001",
   "feedback_batch_id"=>"batch-3a54-001","upstream_report_digest"=>u["report_digest"],
   "decision"=>"approve_for_admission_proposal","policy_digest"=>"sha256:#{'1'*64}",
   "target_namespace"=>"acat.reviewed-knowledge","expected_memory_version"=>"v0","idempotency_key"=>"admit:batch-3a54-001",
   "reviewers"=>[{"reviewer_id"=>"reviewer-a","approval_attestation_digest"=>"sha256:#{'2'*64}},
    {"reviewer_id"=>"reviewer-b","approval_attestation_digest"=>"sha256:#{'3'*64}}],
   "evaluated_at"=>"2026-12-15T00:00:00Z","expires_at"=>"2026-12-16T00:00:00Z",
   "rollback_plan_ref"=>"docs/ACAT-3A55-HUMAN-GOVERNED-KNOWLEDGE-ADMISSION.md#rollback"}
  a["approval_digest"]=E.digest(a)
  {"upstream_feedback_report"=>u,"human_approval"=>a}
 end
 def test_valid_packet_is_proposal_only
  r=E.evaluate(packet);assert_equal "knowledge_admission_proposal_ready_for_separate_execution_review",r["decision"]
  assert_equal "proposal_only_not_written",r["proposals"][0]["status"]
  refute r["authority"]["memory_written"];refute r["authority"]["execution_authorized"]
 end
 def test_deterministic;assert_equal E.evaluate(packet)["report_digest"],E.evaluate(packet)["report_digest"];end
 def test_upstream_digest_tampering_quarantines
  x=packet;x["upstream_feedback_report"]["claim_reviews"][0]["candidate_disposition_for_knowledge_review"]="refute"
  assert_equal "quarantine",E.evaluate(x)["decision"]
 end
 def test_approval_digest_tampering_quarantines
  x=packet;x["human_approval"]["target_namespace"]="unapproved";assert_equal "quarantine",E.evaluate(x)["decision"]
 end
 def test_batch_binding_mismatch_quarantines
  x=packet;x["human_approval"]["feedback_batch_id"]="other"
  x["human_approval"]["approval_digest"]=E.digest(x["human_approval"].reject{|k,_|k=="approval_digest"})
  assert_equal "quarantine",E.evaluate(x)["decision"]
 end
 def test_missing_reviewer_quorum_quarantines
  x=packet;x["human_approval"]["reviewers"].pop
  x["human_approval"]["approval_digest"]=E.digest(x["human_approval"].reject{|k,_|k=="approval_digest"})
  assert_equal "quarantine",E.evaluate(x)["decision"]
 end
 def test_duplicate_reviewer_quarantines
  x=packet;x["human_approval"]["reviewers"][1]["reviewer_id"]="reviewer-a"
  x["human_approval"]["approval_digest"]=E.digest(x["human_approval"].reject{|k,_|k=="approval_digest"})
  assert_equal "quarantine",E.evaluate(x)["decision"]
 end
 def test_invalid_expiry_quarantines
  x=packet;x["human_approval"]["expires_at"]=x["human_approval"]["evaluated_at"]
  x["human_approval"]["approval_digest"]=E.digest(x["human_approval"].reject{|k,_|k=="approval_digest"})
  assert_equal "quarantine",E.evaluate(x)["decision"]
 end
 def test_upstream_hold_blocks_admission
  x=packet;x["upstream_feedback_report"]["claim_reviews"][0]["holds"]=["conflict"]
  x["upstream_feedback_report"]["report_digest"]=E.digest(x["upstream_feedback_report"].reject{|k,_|k=="report_digest"})
  x["human_approval"]["upstream_report_digest"]=x["upstream_feedback_report"]["report_digest"]
  x["human_approval"]["approval_digest"]=E.digest(x["human_approval"].reject{|k,_|k=="approval_digest"})
  assert_equal "hold",E.evaluate(x)["decision"]
 end
 def test_authority_always_disabled
  a=E.evaluate(packet)["authority"]
  %w[memory_written knowledge_promoted trust_changed permissions_changed runtime_route_changed provider_invoked event_dispatched database_written production_mutation execution_authorized].each{|k|refute a[k]}
 end
end

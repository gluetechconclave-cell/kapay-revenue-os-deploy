# frozen_string_literal: true
require "json"
require_relative "../scripts/acat-verified-knowledge-integration-gate"
G=ACAT::VerifiedKnowledgeIntegrationGate
def seal(report); report.delete("report_digest"); report["report_digest"]=G.digest(report); report; end
def fixtures
  {
    "cryptographic_attestation"=>seal({"schema"=>"acat.cryptographic-attestation-report","decision"=>"eligible_for_cryptographic_shadow_review","evidence_count"=>4,"cryptographically_verified_count"=>4,"verified_providers"=>["p1","p2"]}),
    "semantic_evidence_graph"=>seal({"schema"=>"acat.semantic-evidence-graph-report","decision"=>"coherent_for_review","unresolved_contradictions"=>[]}),
    "cross_satellite_benchmark"=>seal({"schema"=>"acat.cross-satellite-benchmark-report","decision"=>"benchmark_valid_for_review","metrics"=>{"valid_case_count"=>30}}),
    "q_branch_evolution"=>seal({"schema"=>"acat.q-branch-evolution-report","decision"=>"eligible_for_comparative_review","branch_count"=>2,"comparable_branch_count"=>2,"pareto_frontier_branch_ids"=>["a"],"comparisons"=>[{"artifact_digest"=>"sha256:"+"1"*64},{"artifact_digest"=>"sha256:"+"2"*64}]})
  }
end
def build
  reports=fixtures
  {"policy"=>{"minimum_independent_providers"=>2,"minimum_benchmark_cases"=>20,"minimum_reviewers"=>2},
   "reports"=>reports,"expected_report_digests"=>reports.transform_values{|r|r["report_digest"]},
   "independent_review"=>{"reviewer_ids"=>["reviewer-a","reviewer-b"],"record_digest"=>"sha256:"+"d"*64}}
end
def check(name,ok); abort("FAIL: #{name}") unless ok; puts("PASS: #{name}"); end
good=G.evaluate(build)
check("complete evidence eligible for human review",good["decision"]=="eligible_for_human_knowledge_review")
check("candidate digests exposed but not transferred",good["artifact_candidate_digests"].length==2 && good["authority"]["artifact_transferred"]==false)
check("no knowledge promotion or authority grant",good["authority"].values_at("knowledge_promoted","model_updated","trust_changed","permissions_changed","execution_authority_granted")==[false,false,false,false,false])
check("deterministic report digest",good["report_digest"]==G.evaluate(build)["report_digest"])
x=build; x["reports"]["semantic_evidence_graph"]["unresolved_contradictions"]=["claim-x"]; x["reports"]["semantic_evidence_graph"]["decision"]="hold"; seal(x["reports"]["semantic_evidence_graph"]); x["expected_report_digests"]["semantic_evidence_graph"]=x["reports"]["semantic_evidence_graph"]["report_digest"]
check("unresolved contradiction holds",G.evaluate(x)["decision"]=="hold")
x=build; x["reports"]["cross_satellite_benchmark"]["metrics"]["valid_case_count"]=3; seal(x["reports"]["cross_satellite_benchmark"]); x["expected_report_digests"]["cross_satellite_benchmark"]=x["reports"]["cross_satellite_benchmark"]["report_digest"]
check("undersized benchmark holds",G.evaluate(x)["decision"]=="hold")
x=build; x["reports"]["q_branch_evolution"]["decision"]="quarantine"; seal(x["reports"]["q_branch_evolution"]); x["expected_report_digests"]["q_branch_evolution"]=x["reports"]["q_branch_evolution"]["report_digest"]
check("upstream quarantine fails closed",G.evaluate(x)["decision"]=="quarantine")
x=build; x["expected_report_digests"]["cryptographic_attestation"]="sha256:"+"f"*64
check("report pin mismatch quarantined",G.evaluate(x)["decision"]=="quarantine")
x=build; x["independent_review"]["reviewer_ids"]=["one"]
check("missing independent review holds",G.evaluate(x)["decision"]=="hold")
x=build; x["reports"]["semantic_evidence_graph"]["report_digest"]="sha256:"+"0"*64
check("tampered report quarantined",G.evaluate(x)["decision"]=="quarantine")
x=build; x["reports"]["cryptographic_attestation"]["cryptographically_verified_count"]=2; seal(x["reports"]["cryptographic_attestation"]); x["expected_report_digests"]["cryptographic_attestation"]=x["reports"]["cryptographic_attestation"]["report_digest"]
check("partial cryptographic verification holds",G.evaluate(x)["decision"]=="hold")
puts "All Verified Knowledge Integration Gate checks passed."

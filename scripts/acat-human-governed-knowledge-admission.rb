# frozen_string_literal: true
require "json"
require "digest"
require "time"
module ACAT
  module HumanGovernedKnowledgeAdmission
    module_function
    def canonical(v)
      case v
      when Hash then v.keys.sort.each_with_object({}) { |k,o| o[k]=canonical(v[k]) }
      when Array then v.map { |x| canonical(x) }
      else v end
    end
    def digest(v); "sha256:#{Digest::SHA256.hexdigest(JSON.generate(canonical(v)))}"; end
    def valid_digest?(v); v.is_a?(String) && v.match?(/\\Asha256:[0-9a-f]{64}\\z/); end
    def verified?(obj,key)
      return false unless obj.is_a?(Hash) && valid_digest?(obj[key])
      digest(obj.reject { |k,_| k==key }) == obj[key]
    end
    def report(decision,batch,proposals,holds,bad)
      r={"schema"=>"acat.human-knowledge-admission-report","version"=>1,"feedback_batch_id"=>batch,
        "decision"=>decision,"proposals"=>proposals.sort_by{|x|x["claim_id"]},"holds"=>holds.uniq.sort,
        "quarantine_reasons"=>bad.uniq.sort,
        "authority"=>{"memory_written"=>false,"knowledge_promoted"=>false,"trust_changed"=>false,
          "permissions_changed"=>false,"runtime_route_changed"=>false,"provider_invoked"=>false,
          "event_dispatched"=>false,"database_written"=>false,"production_mutation"=>false,
          "execution_authorized"=>false,"human_review_required"=>true},
        "limitations"=>["offline proposal generation only","reviewer attestation digests are references and signatures are not reverified here",
          "no durable global idempotency reservation is performed","no Memory adapter or write operation is invoked"]}
      r["report_digest"]=digest(r); r
    end
    def evaluate(input)
      return report("quarantine",nil,[],[],["input_not_object"]) unless input.is_a?(Hash)
      u=input["upstream_feedback_report"]; a=input["human_approval"]; holds=[]; bad=[]
      bad << "upstream_report_digest_mismatch" unless verified?(u,"report_digest")
      if u.is_a?(Hash)
        bad << "upstream_schema_invalid" unless u["schema"]=="acat.federated-evidence-feedback-report" && u["version"]==1
        bad << "upstream_not_review_coherent" unless u["decision"]=="feedback_coherent_for_human_knowledge_review"
        bad << "upstream_batch_id_missing" unless u["feedback_batch_id"].is_a?(String) && !u["feedback_batch_id"].empty?
        bad << "upstream_claim_reviews_invalid" unless u["claim_reviews"].is_a?(Array) && !u["claim_reviews"].empty?
        au=u["authority"]
        bad << "upstream_authority_invalid" unless au.is_a?(Hash) &&
          %w[memory_written knowledge_promoted trust_changed permissions_changed runtime_route_changed provider_invoked event_dispatched database_written production_mutation].all?{|k|au[k]==false} &&
          au["human_review_required"]==true
        bad << "upstream_holds_present" if u["holds"].is_a?(Array) && !u["holds"].empty?
        bad << "upstream_quarantine_reasons_present" if u["quarantine_reasons"].is_a?(Array) && !u["quarantine_reasons"].empty?
      end
      bad << "approval_digest_mismatch" unless verified?(a,"approval_digest")
      if a.is_a?(Hash)
        bad << "approval_schema_invalid" unless a["schema"]=="acat.human-knowledge-admission-approval" && a["version"]==1
        bad << "approval_decision_invalid" unless a["decision"]=="approve_for_admission_proposal"
        bad << "approval_identity_missing" unless a["approval_id"].is_a?(String) && !a["approval_id"].empty?
        bad << "approval_batch_mismatch" unless u.is_a?(Hash) && a["feedback_batch_id"]==u["feedback_batch_id"]
        bad << "approval_upstream_digest_mismatch" unless u.is_a?(Hash) && a["upstream_report_digest"]==u["report_digest"]
        bad << "approval_policy_digest_invalid" unless valid_digest?(a["policy_digest"])
        bad << "target_namespace_invalid" unless a["target_namespace"].is_a?(String) && a["target_namespace"].match?(/\\A[a-zA-Z0-9._-]{3,120}\\z/)
        bad << "expected_memory_version_missing" unless a["expected_memory_version"].is_a?(String) && !a["expected_memory_version"].empty?
        bad << "idempotency_key_missing" unless a["idempotency_key"].is_a?(String) && a["idempotency_key"].match?(/\\A[a-zA-Z0-9:_-]{8,180}\\z/)
        bad << "rollback_plan_ref_missing" unless a["rollback_plan_ref"].is_a?(String) && !a["rollback_plan_ref"].empty?
        reviewers=a["reviewers"].is_a?(Array) ? a["reviewers"] : []
        valid=reviewers.select{|x|x.is_a?(Hash)&&x["reviewer_id"].is_a?(String)&&!x["reviewer_id"].empty?&&valid_digest?(x["approval_attestation_digest"])}
        ids=valid.map{|x|x["reviewer_id"]}
        bad << "reviewer_quorum_invalid" if ids.uniq.length<2 || valid.length!=reviewers.length
        bad << "reviewer_identity_duplicate" if ids.uniq.length!=ids.length
        begin
          t1=Time.iso8601(a.fetch("evaluated_at"));t2=Time.iso8601(a.fetch("expires_at"))
          bad << "approval_expiry_invalid" unless t2>t1
        rescue KeyError,ArgumentError,TypeError
          bad << "approval_time_invalid"
        end
      end
      proposals=[]
      if u.is_a?(Hash) && u["claim_reviews"].is_a?(Array)
        u["claim_reviews"].each do |c|
          unless c.is_a?(Hash)&&c["claim_id"].is_a?(String)&&!c["claim_id"].empty?
            bad << "claim_identity_invalid";next
          end
          holds << "#{c["claim_id"]}:upstream_claim_has_holds" if c["holds"].is_a?(Array)&&!c["holds"].empty?
          d=c["candidate_disposition_for_knowledge_review"]
          holds << "#{c["claim_id"]}:candidate_disposition_missing" unless %w[support refute].include?(d)
          if a.is_a?(Hash)&&%w[support refute].include?(d)
            proposals << {"claim_id"=>c["claim_id"],"candidate_disposition"=>d,"upstream_report_digest"=>u["report_digest"],
              "target_namespace"=>a["target_namespace"],"expected_memory_version"=>a["expected_memory_version"],
              "idempotency_key"=>"#{a["idempotency_key"]}:#{c["claim_id"]}",
              "rollback_plan_ref"=>a["rollback_plan_ref"],"status"=>"proposal_only_not_written"}
          end
        end
      end
      decision=bad.any? ? "quarantine" : (holds.any?||proposals.empty? ? "hold" : "knowledge_admission_proposal_ready_for_separate_execution_review")
      report(decision,u.is_a?(Hash) ? u["feedback_batch_id"] : nil,proposals,holds,bad)
    end
  end
end
if $PROGRAM_NAME==__FILE__
  puts JSON.pretty_generate(ACAT::HumanGovernedKnowledgeAdmission.evaluate(JSON.parse(File.read(ARGV.fetch(0)))))
end

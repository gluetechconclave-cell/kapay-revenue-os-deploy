#!/usr/bin/env ruby
# frozen_string_literal: true
require "json"
require "digest"
require "set"

module ACAT
  module VerifiedKnowledgeIntegrationGate
    module_function
    def canonical(v)
      case v
      when Hash then v.keys.sort.each_with_object({}) { |k,h| h[k]=canonical(v[k]) }
      when Array then v.map { |x| canonical(x) }
      else v
      end
    end
    def digest(v)
      "sha256:#{Digest::SHA256.hexdigest(JSON.generate(canonical(v)))}"
    end
    def valid_digest?(v)
      v.is_a?(String) && v.match?(/\Asha256:[0-9a-f]{64}\z/)
    end
    def verify_report(label, report, expected, schema, quarantine, reasons)
      unless report.is_a?(Hash)
        quarantine << "#{label}_report_missing_or_invalid"
        return false
      end
      actual = report["report_digest"]
      unsigned = report.reject { |k,_| k == "report_digest" }
      quarantine << "#{label}_report_digest_invalid" unless valid_digest?(actual) && digest(unsigned) == actual
      quarantine << "#{label}_report_digest_pin_mismatch" unless expected == actual && valid_digest?(expected)
      quarantine << "#{label}_schema_mismatch" unless report["schema"] == schema
      true
    end
    def evaluate(input)
      reasons, quarantine = [], []
      policy = input["policy"].is_a?(Hash) ? input["policy"] : {}
      reports = input["reports"].is_a?(Hash) ? input["reports"] : {}
      pins = input["expected_report_digests"].is_a?(Hash) ? input["expected_report_digests"] : {}
      definitions = {
        "cryptographic_attestation"=>["acat.cryptographic-attestation-report","eligible_for_cryptographic_shadow_review"],
        "semantic_evidence_graph"=>["acat.semantic-evidence-graph-report","coherent_for_review"],
        "cross_satellite_benchmark"=>["acat.cross-satellite-benchmark-report","benchmark_valid_for_review"],
        "q_branch_evolution"=>["acat.q-branch-evolution-report","eligible_for_comparative_review"]
      }
      verified = {}
      definitions.each do |key,(schema,accepted)|
        report = reports[key]
        verified[key] = verify_report(key,report,pins[key],schema,quarantine,reasons)
        next unless report.is_a?(Hash)
        quarantine << "#{key}_decision_quarantined" if report["decision"] == "quarantine"
        reasons << "#{key}_not_eligible" unless report["decision"] == accepted
      end

      crypto = reports["cryptographic_attestation"].is_a?(Hash) ? reports["cryptographic_attestation"] : {}
      crypto_count = crypto["cryptographically_verified_count"]
      evidence_count = crypto["evidence_count"]
      providers = crypto["verified_providers"]
      minimum_providers = policy["minimum_independent_providers"].is_a?(Integer) ? policy["minimum_independent_providers"] : 2
      unless crypto_count.is_a?(Integer) && evidence_count.is_a?(Integer) && crypto_count > 0 && crypto_count == evidence_count
        reasons << "cryptographic_evidence_incomplete"
      end
      unless providers.is_a?(Array) && providers.uniq.length >= minimum_providers
        reasons << "verified_provider_quorum_insufficient"
      end

      graph = reports["semantic_evidence_graph"].is_a?(Hash) ? reports["semantic_evidence_graph"] : {}
      contradictions = graph["unresolved_contradictions"]
      reasons << "semantic_contradictions_unresolved" unless contradictions == []

      benchmark = reports["cross_satellite_benchmark"].is_a?(Hash) ? reports["cross_satellite_benchmark"] : {}
      metrics = benchmark["metrics"].is_a?(Hash) ? benchmark["metrics"] : {}
      valid_cases = metrics["valid_case_count"]
      min_cases = policy["minimum_benchmark_cases"].is_a?(Integer) ? policy["minimum_benchmark_cases"] : 20
      reasons << "benchmark_sample_below_minimum" unless valid_cases.is_a?(Integer) && valid_cases >= min_cases

      qbranch = reports["q_branch_evolution"].is_a?(Hash) ? reports["q_branch_evolution"] : {}
      branch_count = qbranch["branch_count"]
      comparable_count = qbranch["comparable_branch_count"]
      reasons << "q_branch_comparison_incomplete" unless branch_count.is_a?(Integer) && branch_count >= 2 && comparable_count == branch_count
      frontier = qbranch["pareto_frontier_branch_ids"]
      reasons << "q_branch_frontier_missing" unless frontier.is_a?(Array) && !frontier.empty?

      review = input["independent_review"].is_a?(Hash) ? input["independent_review"] : {}
      reviewers = review["reviewer_ids"]
      minimum_reviewers = policy["minimum_reviewers"].is_a?(Integer) ? policy["minimum_reviewers"] : 2
      reasons << "independent_review_quorum_missing" unless reviewers.is_a?(Array) && reviewers.all? { |x| x.is_a?(String) && !x.empty? } && reviewers.uniq.length >= minimum_reviewers
      quarantine << "independent_review_record_digest_invalid" unless valid_digest?(review["record_digest"])

      decision = if quarantine.any?
        "quarantine"
      elsif reasons.any?
        "hold"
      else
        "eligible_for_human_knowledge_review"
      end
      candidates = qbranch["comparisons"].is_a?(Array) ? qbranch["comparisons"].map { |x| x["artifact_digest"] if x.is_a?(Hash) }.compact.uniq.sort : []
      report = {
        "schema"=>"acat.verified-knowledge-integration-report","version"=>1,"decision"=>decision,
        "verified_input_reports"=>definitions.keys.select { |k| verified[k] }.sort,
        "artifact_candidate_digests"=>decision == "eligible_for_human_knowledge_review" ? candidates : [],
        "benchmark_valid_case_count"=>valid_cases,"minimum_benchmark_cases"=>min_cases,
        "reviewer_count"=>reviewers.is_a?(Array) ? reviewers.uniq.length : 0,
        "unresolved_contradiction_count"=>contradictions.is_a?(Array) ? contradictions.length : nil,
        "reasons"=>reasons.uniq.sort,"quarantine_reasons"=>quarantine.uniq.sort,
        "authority"=>{"knowledge_promoted"=>false,"artifact_transferred"=>false,"model_updated"=>false,"trust_changed"=>false,"permissions_changed"=>false,"execution_authority_granted"=>false,"runtime_actions"=>false,"human_approval_required"=>true}
      }
      report["report_digest"]=digest(report)
      report
    end
  end
end

if $PROGRAM_NAME == __FILE__
  puts JSON.pretty_generate(ACAT::VerifiedKnowledgeIntegrationGate.evaluate(JSON.parse(File.read(ARGV.fetch(0)))))
end

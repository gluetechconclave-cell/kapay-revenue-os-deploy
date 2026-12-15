#!/usr/bin/env ruby
# frozen_string_literal: true
require "json"
require "digest"
require "time"

module ACAT
  module SemanticEvidenceGraph
    module_function

    RELATIONS = %w[supports refutes depends_on contradicts derived_from].freeze

    def canonical(value)
      case value
      when Hash
        value.keys.sort.each_with_object({}) { |key, out| out[key] = canonical(value[key]) }
      when Array
        value.map { |item| canonical(item) }
      else
        value
      end
    end

    def digest(value)
      "sha256:#{Digest::SHA256.hexdigest(JSON.generate(canonical(value)))}"
    end

    def time(value)
      Time.iso8601(value.to_s)
    rescue ArgumentError, TypeError
      nil
    end

    def evaluate(input)
      policy = input["policy"].is_a?(Hash) ? input["policy"] : {}
      now = time(input["evaluation_time"])
      claims = input["claims"].is_a?(Array) ? input["claims"] : []
      evidence = input["evidence"].is_a?(Array) ? input["evidence"] : []
      relations = input["relations"].is_a?(Array) ? input["relations"] : []
      reasons = []
      quarantine = []
      claim_ids = {}
      evidence_ids = {}
      claims.each do |item|
        unless item.is_a?(Hash) && item["id"].is_a?(String) && !item["id"].empty?
          quarantine << "claim_identity_invalid"
          next
        end
        quarantine << "duplicate_claim_id:#{item["id"]}" if claim_ids[item["id"]]
        claim_ids[item["id"]] = true
      end
      evidence.each do |item|
        unless item.is_a?(Hash) && item["id"].is_a?(String) && !item["id"].empty?
          quarantine << "evidence_identity_invalid"
          next
        end
        quarantine << "duplicate_evidence_id:#{item["id"]}" if evidence_ids[item["id"]]
        evidence_ids[item["id"]] = item
      end
      reasons << "evaluation_time_invalid" unless now
      reasons << "claims_missing" if claims.empty?
      reasons << "evidence_missing" if evidence.empty?
      max_age = policy["max_evidence_age_seconds"].is_a?(Integer) ? policy["max_evidence_age_seconds"] : 86_400
      evidence.each do |item|
        next unless item.is_a?(Hash)
        observed = time(item["observed_at"])
        expires = time(item["expires_at"])
        reasons << "evidence_time_invalid:#{item["id"]}" unless observed && expires
        if now && observed && expires
          reasons << "evidence_future_dated:#{item["id"]}" if observed > now
          reasons << "evidence_expired:#{item["id"]}" if expires <= now
          reasons << "evidence_stale:#{item["id"]}" if now - observed > max_age
        end
        reasons << "evidence_provenance_missing:#{item["id"]}" if item["source_id"].to_s.empty? || item["provider"].to_s.empty?
        reasons << "evidence_not_cryptographically_verified:#{item["id"]}" unless item["cryptographically_verified"] == true
      end
      support = Hash.new { |h, k| h[k] = [] }
      refute = Hash.new { |h, k| h[k] = [] }
      relation_pairs = {}
      relations.each do |rel|
        unless rel.is_a?(Hash) && RELATIONS.include?(rel["type"]) &&
               rel["from"].is_a?(String) && rel["to"].is_a?(String)
          quarantine << "relation_shape_or_type_invalid"
          next
        end
        from, to, type = rel.values_at("from", "to", "type")
        quarantine << "relation_self_loop:#{from}" if from == to
        quarantine << "relation_duplicate:#{type}:#{from}:#{to}" if relation_pairs[[type, from, to]]
        relation_pairs[[type, from, to]] = true
        if %w[supports refutes].include?(type)
          quarantine << "relation_unknown_claim:#{from}" unless claim_ids[from]
          quarantine << "relation_unknown_evidence:#{to}" unless evidence_ids[to]
          (type == "supports" ? support : refute)[from] << to
        elsif type == "depends_on"
          quarantine << "dependency_unknown_claim:#{from}" unless claim_ids[from]
          quarantine << "dependency_unknown_claim:#{to}" unless claim_ids[to]
        elsif type == "contradicts"
          quarantine << "contradiction_unknown_claim:#{from}" unless claim_ids[from]
          quarantine << "contradiction_unknown_claim:#{to}" unless claim_ids[to]
        elsif type == "derived_from"
          quarantine << "derivation_unknown_node:#{from}" unless claim_ids[from] || evidence_ids[from]
          quarantine << "derivation_unknown_node:#{to}" unless claim_ids[to] || evidence_ids[to]
        end
      end
      unresolved = []
      claim_ids.keys.sort.each do |id|
        if !support[id].empty? && !refute[id].empty?
          unresolved << "claim_has_support_and_refutation:#{id}"
        elsif support[id].empty? && refute[id].empty?
          reasons << "claim_without_direct_evidence:#{id}"
        end
      end
      relations.select { |r| r.is_a?(Hash) && r["type"] == "contradicts" }.each do |r|
        unresolved << "explicit_contradiction:#{[r["from"], r["to"]].sort.join(":")}"
      end
      # Contradictions are reviewable uncertainty, not structural corruption.
      decision = if quarantine.any?
        "quarantine"
      elsif reasons.any? || unresolved.any?
        "hold"
      else
        "coherent_for_review"
      end
      report = {
        "schema" => "acat.semantic-evidence-graph-report",
        "version" => 1,
        "decision" => decision,
        "claim_count" => claims.length,
        "evidence_count" => evidence.length,
        "relation_count" => relations.length,
        "supported_claim_ids" => support.keys.select { |k| !support[k].empty? }.sort,
        "refuted_claim_ids" => refute.keys.select { |k| !refute[k].empty? }.sort,
        "unresolved_contradictions" => unresolved.uniq.sort,
        "reasons" => reasons.uniq.sort,
        "quarantine_reasons" => quarantine.uniq.sort,
        "authority" => {
          "truth_selected_automatically" => false,
          "knowledge_promoted" => false,
          "authority_transferred" => false,
          "runtime_actions" => false,
          "human_review_required" => true
        },
        "limitations" => [
          "cryptographic_verification_is_an_upstream_input_not_reperformed_here",
          "signature_validity_does_not_prove_claim_truth",
          "source_id_or_provider_distinctness_does_not_prove_independence",
          "coherent_graph_is_internal_consistency_not_a_truth_certificate"
        ]
      }
      report["report_digest"] = digest(report)
      report
    end
  end
end

if $PROGRAM_NAME == __FILE__
  input = JSON.parse(File.read(ARGV.fetch(0)))
  puts JSON.pretty_generate(ACAT::SemanticEvidenceGraph.evaluate(input))
end

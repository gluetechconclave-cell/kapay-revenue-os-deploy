#!/usr/bin/env ruby
# frozen_string_literal: true
require "yaml"
require "json"
require "digest"

module ACAT
  module FederationConvergence
    module_function

    def audit(manifest)
      errors = []
      candidates = manifest["candidates"]
      errors << "candidates_missing_or_invalid" unless candidates.is_a?(Array) && !candidates.empty?
      candidates = [] unless candidates.is_a?(Array)

      prs = candidates.map { |item| item["pr"] if item.is_a?(Hash) }
      errors << "duplicate_pr_ids" unless prs.compact.uniq.length == prs.compact.length

      stage_groups = candidates.group_by { |item| item["stage"] if item.is_a?(Hash) }
      collisions = stage_groups.filter_map do |stage, items|
        next unless stage && items.length > 1
        { "stage" => stage, "prs" => items.map { |item| item["pr"] }.sort }
      end

      candidates.each do |item|
        errors << "candidate_not_object" unless item.is_a?(Hash)
        next unless item.is_a?(Hash)
        errors << "candidate_pr_invalid" unless item["pr"].is_a?(Integer) && item["pr"].positive?
        errors << "candidate_stage_missing" if item["stage"].to_s.empty?
        errors << "candidate_workstream_missing" if item["workstream"].to_s.empty?
        errors << "candidate_relationship_invalid" unless %w[parallel_candidate dependent_candidate].include?(item["relationship"])
      end

      report = {
        "schema" => "acat.federation-convergence-report",
        "version" => 1,
        "decision" => errors.empty? ? "human_reconciliation_required" : "invalid_manifest",
        "stage_collisions" => collisions,
        "candidate_count" => candidates.length,
        "errors" => errors.uniq.sort,
        "policy" => {
          "automatic_merge" => false,
          "automatic_deploy" => false,
          "provider_calls" => false,
          "production_mutations" => false,
          "human_approval_required" => true
        },
        "limitations" => [
          "inventory_is_a_point_in_time_snapshot",
          "no_live_provider_metadata_or_ci_is_fetched",
          "stage_collision_is_a_review_signal_not_proof_of_code_conflict",
          "changed_path_and_schema_overlap_require_separate_provider_evidence"
        ]
      }
      report["digest"] = "sha256:#{Digest::SHA256.hexdigest(JSON.generate(report))}"
      report
    end
  end
end

if $PROGRAM_NAME == __FILE__
  manifest = YAML.safe_load_file(ARGV.fetch(0), permitted_classes: [], aliases: false)
  puts JSON.pretty_generate(ACAT::FederationConvergence.audit(manifest))
end

#!/usr/bin/env ruby
# frozen_string_literal: true
require "yaml"
require "json"
require "digest"
require "time"

module ACAT
  module LineageConvergence
    module_function

    def audit(input)
      errors = []
      errors << "manifest_not_object" unless input.is_a?(Hash)
      return build_report(["manifest_not_object"], [], []) unless input.is_a?(Hash)

      errors << "schema_invalid" unless input["schema"] == "acat.lineage_convergence"
      errors << "version_invalid" unless input["version"] == 1
      begin
        Time.iso8601(input.fetch("snapshot_at"))
      rescue StandardError
        errors << "snapshot_at_invalid"
      end

      policy = input["policy"]
      required_false = %w[automatic_merge automatic_rebase automatic_cherry_pick branch_deletion production_deploy provider_writes supabase_migrations permission_changes]
      errors << "policy_missing" unless policy.is_a?(Hash)
      if policy.is_a?(Hash)
        required_false.each { |key| errors << "policy_#{key}_must_be_false" unless policy[key] == false }
        errors << "human_review_required_must_be_true" unless policy["human_review_required"] == true
      end

      lines = input["candidate_lines"]
      errors << "candidate_lines_invalid" unless lines.is_a?(Array) && lines.length >= 2
      lines = [] unless lines.is_a?(Array)
      ids = []
      lines.each do |line|
        unless line.is_a?(Hash)
          errors << "candidate_line_not_object"
          next
        end
        ids << line["id"]
        %w[branch head parent common_ancestor status].each do |key|
          errors << "candidate_#{key}_missing" if line[key].to_s.empty?
        end
        %w[head parent common_ancestor].each do |key|
          errors << "candidate_#{key}_invalid" unless line[key].to_s.match?(/\A[0-9a-f]{40}\z/)
        end
        %w[ahead_by behind_by].each do |key|
          errors << "candidate_#{key}_invalid" unless line[key].is_a?(Integer) && line[key] >= 0
        end
      end
      errors << "duplicate_candidate_ids" unless ids.uniq.length == ids.length

      shared = input["shared_paths"]
      errors << "shared_paths_invalid" unless shared.is_a?(Array) && shared.all? { |p| p.is_a?(String) && !p.empty? }
      shared = [] unless shared.is_a?(Array)

      divergence = input["divergence"]
      pair = divergence.is_a?(Hash) ? divergence["federation_vs_knowledge"] : nil
      errors << "divergence_evidence_missing" unless pair.is_a?(Hash)
      is_diverged = pair.is_a?(Hash) && pair["status"] == "diverged" &&
        pair["ahead_by"].is_a?(Integer) && pair["ahead_by"] > 0 &&
        pair["behind_by"].is_a?(Integer) && pair["behind_by"] > 0 &&
        pair["common_ancestor"].to_s.match?(/\A[0-9a-f]{40}\z/)

      errors << "divergence_claim_inconsistent" if pair.is_a?(Hash) && pair["status"] == "diverged" && !is_diverged
      decision = if !errors.empty?
        "invalid_manifest"
      elsif is_diverged || !shared.empty?
        "manual_reconciliation_required"
      else
        "eligible_for_review"
      end
      build_report(errors.uniq.sort, lines, shared, decision)
    end

    def build_report(errors, lines, shared, forced_decision = nil)
      result = {
        "schema" => "acat.lineage-convergence-report",
        "version" => 1,
        "decision" => forced_decision || "invalid_manifest",
        "candidate_count" => lines.length,
        "shared_path_count" => shared.length,
        "shared_paths" => shared.sort,
        "errors" => errors,
        "authority" => {
          "automatic_merge" => false,
          "automatic_rebase" => false,
          "automatic_cherry_pick" => false,
          "branch_deletion" => false,
          "production_deploy" => false,
          "provider_writes" => false,
          "human_review_required" => true
        }
      }
      result["report_digest"] = "sha256:#{Digest::SHA256.hexdigest(JSON.generate(result))}"
      result
    end
  end
end

if $PROGRAM_NAME == __FILE__
  manifest = YAML.safe_load_file(ARGV.fetch(0), permitted_classes: [], aliases: false)
  puts JSON.pretty_generate(ACAT::LineageConvergence.audit(manifest))
end

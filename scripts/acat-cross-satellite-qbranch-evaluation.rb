#!/usr/bin/env ruby
# frozen_string_literal: true
require "json"
require "digest"
require "time"

module ACAT
  module CrossSatelliteQBranchEvaluation
    module_function

    METRIC_WEIGHTS = {
      "contract_conformance" => 30,
      "security_controls" => 25,
      "test_pass_rate" => 20,
      "evidence_freshness" => 15,
      "resource_binding" => 10
    }.freeze
    REQUIRED_PROVIDERS = %w[github cloudflare supabase].freeze
    DECISIONS = %w[cross_satellite_evidence_coherent_for_human_review hold quarantine].freeze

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

    def parse_time(value)
      Time.iso8601(value.to_s)
    rescue ArgumentError, TypeError
      nil
    end

    def evaluate(input)
      return report("quarantine", ["input_not_object"], [], "not_evaluated", [], {}) unless input.is_a?(Hash)

      reasons = []
      quarantine = []
      providers = input["providers"].is_a?(Array) ? input["providers"] : []
      policy = input["policy"].is_a?(Hash) ? input["policy"] : {}
      reasons << "collection_mode_not_read_only" unless input["collection_mode"] == "read_only_connected_control_plane"
      snapshot_authority = input["authority"].is_a?(Hash) ? input["authority"] : {}
      required_false_flags = %w[provider_invocations credentials_accessed database_written production_mutation route_changed adapter_activated]
      required_false_flags.each do |flag|
        quarantine << "snapshot_authority_not_false:#{flag}" unless snapshot_authority[flag] == false
      end
      max_age = policy["max_evidence_age_seconds"]
      now = parse_time(input["evaluation_time"] || input["observed_at"])
      reasons << "evaluation_time_invalid" unless now
      reasons << "evidence_age_policy_invalid" unless max_age.is_a?(Integer) && max_age.between?(1, 604_800)

      index = {}
      providers.each_with_index do |provider, i|
        unless provider.is_a?(Hash) && provider["provider"].is_a?(String)
          quarantine << "provider_record_invalid:#{i}"
          next
        end
        id = provider["provider"]
        quarantine << "provider_duplicate:#{id}" if index.key?(id)
        index[id] ||= provider
      end
      missing = REQUIRED_PROVIDERS - index.keys
      reasons << "required_provider_missing:#{missing.join(',')}" unless missing.empty?

      freshness = {}
      evidence_digests = {}
      REQUIRED_PROVIDERS.each do |id|
        item = index[id]
        next unless item
        reasons << "provider_status_not_connected:#{id}" unless item["status"] == "connected"
        reasons << "provider_evidence_source_missing:#{id}" if item["evidence_source"].to_s.empty?
        reasons << "provider_resource_missing:#{id}" if item["resource"].to_s.empty?
        evidence_digests[id] = digest(item)
        observed = parse_time(item["observed_at"])
        age = now && observed ? (now - observed).to_i : nil
        freshness[id] = age
        reasons << "provider_observation_time_invalid:#{id}" unless observed && now
        reasons << "provider_observation_from_future:#{id}" if age && age.negative?
        reasons << "provider_evidence_stale:#{id}" if age && max_age.is_a?(Integer) && age > max_age
      end

      github = index["github"] && index["github"]["details"].is_a?(Hash) ? index["github"]["details"] : {}
      cloudflare = index["cloudflare"] && index["cloudflare"]["details"].is_a?(Hash) ? index["cloudflare"]["details"] : {}
      supabase = index["supabase"] && index["supabase"]["details"].is_a?(Hash) ? index["supabase"]["details"] : {}

      github_repo = github["repository"]
      github_head = github["head_sha"]
      github_branch = github["production_branch"]
      quarantine << "github_repository_identity_missing" if github_repo.to_s.empty?
      quarantine << "github_head_sha_invalid" unless github_head.is_a?(String) && github_head.match?(/\A[a-f0-9]{40}\z/)
      reasons << "github_required_checks_not_green" unless github["all_required_checks_passed"] == true
      reasons << "github_pr_not_open_draft" unless github["pull_request_state"] == "open" && github["pull_request_draft"] == true

      preview = cloudflare["latest_preview"].is_a?(Hash) ? cloudflare["latest_preview"] : {}
      quarantine << "cloudflare_source_repository_mismatch" unless cloudflare["source_repository"] == github_repo
      quarantine << "cloudflare_production_branch_mismatch" unless cloudflare["production_branch"] == github_branch
      quarantine << "preview_commit_identity_mismatch" unless preview["commit_sha"] == github_head
      reasons << "cloudflare_preview_not_successful" unless preview["status"] == "success"
      quarantine << "cloudflare_preview_url_invalid" unless preview["url"].to_s.match?(/\Ahttps:\/\/[a-z0-9-]+(?:\.[a-z0-9-]+)*\.pages\.dev\z/)

      reasons << "supabase_project_not_active_healthy" unless supabase["project_status"] == "ACTIVE_HEALTHY"
      reasons << "supabase_migration_count_invalid" unless supabase["migration_count"].is_a?(Integer) && supabase["migration_count"] >= 0
      functions = supabase["active_edge_functions"].is_a?(Array) ? supabase["active_edge_functions"] : []
      reasons << "supabase_edge_function_inventory_missing" if functions.empty?
      risks = Array(index["supabase"] && index["supabase"]["risks"]).map(&:to_s)
      reasons.concat(risks.map { |risk| "supabase_risk:#{risk}" })
      reasons << "supabase_migration_lineage_unproven" unless supabase["release_lineage_to_github"] == "verified"
      reasons << "supabase_function_lineage_unproven" unless supabase["edge_function_source_lineage_to_github"] == "verified"
      manifest = input["lineage"].is_a?(Hash) ? input["lineage"] : {}
      if manifest["signed_release_manifest_present"] == true
        reasons << "signed_release_manifest_digest_invalid" unless manifest["manifest_digest"].to_s.match?(/\\Asha256:[0-9a-f]{64}\\z/)
        reasons << "independent_verifier_report_digest_invalid" unless manifest["independent_verifier_report_digest"].to_s.match?(/\\Asha256:[0-9a-f]{64}\\z/)
        reasons << "release_manifest_trust_root_missing" if manifest["trust_root_ref"].to_s.empty?
      else
        reasons << "signed_release_manifest_missing"
      end

      lineage = {
        "github_to_cloudflare_preview_commit" => preview["commit_sha"] == github_head ? "exact_match" : "mismatch",
        "github_to_cloudflare_source_repository" => cloudflare["source_repository"] == github_repo ? "exact_match" : "mismatch",
        "github_to_cloudflare_production_branch" => cloudflare["production_branch"] == github_branch ? "exact_match" : "mismatch",
        "github_to_supabase_migrations" => supabase["release_lineage_to_github"] == "verified" ? "verified" : "unproven",
        "github_to_supabase_edge_functions" => supabase["edge_function_source_lineage_to_github"] == "verified" ? "verified" : "unproven"
      }

      decision = if quarantine.any?
        "quarantine"
      elsif reasons.any?
        "hold"
      else
        "cross_satellite_evidence_coherent_for_human_review"
      end

      qbranch = evaluate_candidates(Array(input["qbranch_candidates"]), policy)
      report(decision, reasons, quarantine, qbranch["decision"], qbranch["candidates"],
        { "provider_freshness_age_seconds" => freshness, "provider_evidence_digests" => evidence_digests, "lineage" => lineage,
          "supabase_risk_count" => risks.length,
          "github_required_checks_passed" => github["all_required_checks_passed"] == true,
          "cloudflare_preview_commit_matches_github_head" => preview["commit_sha"] == github_head,
          "supabase_migration_count" => supabase["migration_count"],
          "supabase_active_edge_functions" => functions.length,
          "qbranch" => qbranch })
    rescue StandardError => error
      report("quarantine", ["evaluation_error:#{error.class.name}"], ["malformed_evidence"], "not_evaluated", [], {})
    end

    def evaluate_candidates(candidates, policy)
      minimum = policy["minimum_qbranch_score"]
      minimum = 85 unless minimum.is_a?(Integer) && minimum.between?(0, 100)
      seen_ids = {}
      invalid_records = 0
      evaluated = candidates.filter_map do |candidate|
        unless candidate.is_a?(Hash)
          invalid_records += 1
          next
        end
        id = candidate["candidate_id"]
        unless id.is_a?(String) && id.match?(/\A[a-zA-Z0-9][a-zA-Z0-9._:-]{0,127}\z/) && !seen_ids[id]
          invalid_records += 1
          next
        end
        seen_ids[id] = true
        metrics = candidate["metrics"].is_a?(Hash) ? candidate["metrics"] : {}
        gates = candidate["gates"].is_a?(Hash) ? candidate["gates"] : {}
        valid_metrics = METRIC_WEIGHTS.keys.all? do |key|
          metrics[key].is_a?(Integer) && metrics[key].between?(0, 100)
        end
        score = valid_metrics ? METRIC_WEIGHTS.sum { |key, weight| metrics[key] * weight } / 100.0 : nil
        gate_pass = candidate["synthetic_benchmark"] == true &&
          gates["read_only"] == true &&
          gates["resource_binding_verified"] == true &&
          gates["secret_redaction_verified"] == true &&
          gates["exact_head_ci_passed"] == true &&
          gates["provider_mutations"] == false &&
          gates["production_approved"] == false
        {
          "candidate_id" => id,
          "score" => score,
          "eligible_for_comparison" => !!(valid_metrics && gate_pass),
          "gate_pass" => !!gate_pass,
          "minimum_score_met" => !!(score && score >= minimum),
          "metrics_valid" => !!valid_metrics
        }
      end
      eligible = evaluated.select { |item| item["eligible_for_comparison"] && item["minimum_score_met"] }
      ranked = eligible.sort_by { |item| [-item["score"], item["candidate_id"]] }
      decision = if candidates.empty?
        "not_evaluated"
      elsif invalid_records.positive?
        "hold"
      elsif ranked.empty?
        "hold"
      elsif ranked.length > 1 && ranked[0]["score"] == ranked[1]["score"]
        "hold"
      else
        "best_candidate_for_human_review"
      end
      selected = decision == "best_candidate_for_human_review" ? ranked.first["candidate_id"] : nil
      { "decision" => decision, "selected_candidate" => selected, "minimum_score" => minimum,
        "invalid_candidate_records" => invalid_records,
        "candidates" => evaluated.sort_by { |item| item["candidate_id"].to_s } }
    end

    def report(decision, reasons, quarantine, qbranch_decision, candidates, metrics)
      output = {
        "schema" => "acat.cross-satellite-qbranch-evaluation-report",
        "version" => 1,
        "decision" => decision,
        "reasons" => reasons.uniq.sort,
        "quarantine_reasons" => quarantine.uniq.sort,
        "qbranch_decision" => qbranch_decision,
        "qbranch_candidates" => candidates,
        "metrics" => metrics,
        "authority" => {
          "provider_invoked" => false,
          "credentials_accessed" => false,
          "task_dispatched" => false,
          "event_dispatched" => false,
          "memory_written" => false,
          "database_written" => false,
          "adapter_activated" => false,
          "runtime_route_changed" => false,
          "trust_changed" => false,
          "permissions_changed" => false,
          "budget_changed" => false,
          "production_mutation" => false,
          "execution_authorized" => false,
          "human_review_required" => true
        },
        "limitations" => [
          "live provider evidence is a point-in-time read-only snapshot, not continuous monitoring",
          "CI validates committed evidence structure and synthetic Q-Branch fixtures; it does not call provider APIs",
          "GitHub-to-Supabase migration and Edge Function source lineage remains unproven until a signed release manifest binds immutable artifacts",
          "Q-Branch scores are comparative test evidence only and cannot activate or promote an adapter",
          "provider health and API connectivity do not prove application-level data-plane correctness"
        ]
      }
      output["report_digest"] = digest(output)
      output
    end
  end
end

if $PROGRAM_NAME == __FILE__
  input = JSON.parse(File.read(ARGV.fetch(0)))
  puts JSON.pretty_generate(ACAT::CrossSatelliteQBranchEvaluation.evaluate(input))
end

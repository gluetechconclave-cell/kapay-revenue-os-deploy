#!/usr/bin/env ruby
# frozen_string_literal: true
require "json"
require "digest"
require "set"

module ACAT
  module QBranchEvolutionLab
    module_function
    def canonical(v)
      case v
      when Hash then v.keys.sort.each_with_object({}) { |k,h| h[k] = canonical(v[k]) }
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
    def evaluate(input)
      reasons, quarantine = [], []
      m = input["manifest"].is_a?(Hash) ? input["manifest"] : {}
      branches = input["branches"].is_a?(Array) ? input["branches"] : []
      quarantine << "benchmark_digest_invalid" unless valid_digest?(m["benchmark_digest"])
      quarantine << "policy_version_missing" if m["policy_version"].to_s.empty?
      quarantine << "metric_suite_digest_invalid" unless valid_digest?(m["metric_suite_digest"])
      dirs = m["metric_directions"].is_a?(Hash) ? m["metric_directions"] : {}
      quarantine << "metric_directions_invalid" if dirs.empty? || dirs.values.any? { |v| !%w[maximize minimize].include?(v) }
      reasons << "minimum_branch_count_not_met" if branches.length < (m["minimum_branches"].is_a?(Integer) ? m["minimum_branches"] : 2)
      ids, artifacts, rows = Set.new, Set.new, []
      branches.each do |b|
        unless b.is_a?(Hash) && b["branch_id"].is_a?(String) && !b["branch_id"].empty?
          quarantine << "branch_identity_invalid"
          next
        end
        id = b["branch_id"]
        quarantine << "duplicate_branch_id:#{id}" unless ids.add?(id)
        %w[experiment_id artifact_digest environment_digest rollback_ref].each { |f| reasons << "#{f}_missing:#{id}" if b[f].to_s.empty? }
        quarantine << "artifact_digest_invalid:#{id}" unless valid_digest?(b["artifact_digest"])
        quarantine << "environment_digest_invalid:#{id}" unless valid_digest?(b["environment_digest"])
        quarantine << "duplicate_artifact_digest:#{id}" unless artifacts.add?(b["artifact_digest"])
        quarantine << "benchmark_mismatch:#{id}" unless b["benchmark_digest"] == m["benchmark_digest"]
        quarantine << "policy_mismatch:#{id}" unless b["policy_version"] == m["policy_version"]
        budget = b["budget"].is_a?(Hash) ? b["budget"] : {}
        limit, actual = budget.values_at("limit", "actual")
        if ![limit, actual].all? { |v| v.is_a?(Numeric) && v.finite? && v >= 0 }
          reasons << "budget_measurement_invalid:#{id}"
        elsif actual > limit
          quarantine << "budget_overrun:#{id}"
        end
        reg = b["regression_count"]
        reasons << "regression_measurement_missing:#{id}" unless reg.is_a?(Integer) && reg >= 0
        metrics = b["metrics"].is_a?(Hash) ? b["metrics"] : {}
        dirs.each_key { |k| reasons << "metric_missing_or_invalid:#{id}:#{k}" unless metrics[k].is_a?(Numeric) && metrics[k].finite? }
        rows << {"branch_id"=>id,"artifact_digest"=>b["artifact_digest"],"metrics"=>metrics,"regression_count"=>reg,"budget_actual"=>actual}
      end
      comparable = rows.select { |r| dirs.all? { |k,_| r["metrics"][k].is_a?(Numeric) && r["metrics"][k].finite? } && r["regression_count"].is_a?(Integer) && r["budget_actual"].is_a?(Numeric) }
      dominates = lambda do |a,b|
        no_worse = dirs.all? { |k,d| d == "maximize" ? a["metrics"][k] >= b["metrics"][k] : a["metrics"][k] <= b["metrics"][k] }
        better = dirs.any? { |k,d| d == "maximize" ? a["metrics"][k] > b["metrics"][k] : a["metrics"][k] < b["metrics"][k] }
        no_worse && better && a["regression_count"] <= b["regression_count"] && a["budget_actual"] <= b["budget_actual"]
      end
      frontier = comparable.reject { |b| comparable.any? { |a| a["branch_id"] != b["branch_id"] && dominates.call(a,b) } }.map { |r| r["branch_id"] }.sort
      decision = !quarantine.empty? ? "quarantine" : (!reasons.empty? || comparable.length != branches.length ? "hold" : "eligible_for_comparative_review")
      report = {
        "schema"=>"acat.q-branch-evolution-report","version"=>1,"decision"=>decision,
        "benchmark_digest"=>m["benchmark_digest"],"policy_version"=>m["policy_version"],"metric_suite_digest"=>m["metric_suite_digest"],
        "branch_count"=>branches.length,"comparable_branch_count"=>comparable.length,
        "pareto_frontier_branch_ids"=>decision == "eligible_for_comparative_review" ? frontier : [],
        "comparisons"=>comparable,"reasons"=>reasons.uniq.sort,"quarantine_reasons"=>quarantine.uniq.sort,
        "authority"=>{"automatic_winner_selection"=>false,"automatic_artifact_transfer"=>false,"model_weight_transfer"=>false,"identity_or_credential_transfer"=>false,"trust_or_permission_transfer"=>false,"execution_authority_transfer"=>false,"human_review_required"=>true}
      }
      report["report_digest"] = digest(report)
      report
    end
  end
end
if $PROGRAM_NAME == __FILE__
  puts JSON.pretty_generate(ACAT::QBranchEvolutionLab.evaluate(JSON.parse(File.read(ARGV.fetch(0)))))
end

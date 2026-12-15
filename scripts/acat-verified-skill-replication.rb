# frozen_string_literal: true
require "json"
require "digest"
require "set"

module ACAT
  module VerifiedSkillReplication
    module_function

    DIGEST = /\Asha256:[0-9a-f]{64}\z/
    ID = /\A[a-zA-Z0-9][a-zA-Z0-9._:-]{0,127}\z/
    ALLOWED_ARTIFACTS = %w[procedure prompt_template evaluation_rubric code_module adapter_spec workflow_template documentation].freeze
    FORBIDDEN_TRANSFER_FIELDS = %w[credentials secrets api_keys tokens passwords private_keys model_weights model_identity agent_identity trust_roots permissions capabilities execution_authority budget_ceiling oauth_scopes system_policy].freeze
    METRICS = %w[accuracy brier_score latency_ms cost_units].freeze

    def canonical(value)
      case value
      when Hash then value.keys.sort.each_with_object({}) { |key, out| out[key] = canonical(value[key]) }
      when Array then value.map { |item| canonical(item) }
      else value
      end
    end

    def digest(value)
      "sha256:#{Digest::SHA256.hexdigest(JSON.generate(canonical(value)))}"
    end

    def valid_digest?(value)
      value.is_a?(String) && value.match?(DIGEST)
    end

    def valid_id?(value)
      value.is_a?(String) && value.match?(ID)
    end

    def numeric?(value)
      value.is_a?(Numeric) && value.finite?
    end

    def scan_forbidden(value, path = "artifact", found = [])
      case value
      when Hash
        value.each do |key, child|
          normalized = key.to_s.downcase.gsub(/[^a-z0-9_]/, "")
          found << "#{path}.#{key}" if FORBIDDEN_TRANSFER_FIELDS.include?(normalized)
          scan_forbidden(child, "#{path}.#{key}", found)
        end
      when Array
        value.each_with_index { |child, index| scan_forbidden(child, "#{path}[#{index}]", found) }
      end
      found
    end

    def report(decision, skill_id, cohorts, holds, quarantine)
      result = {
        "schema" => "acat.verified-skill-replication-report",
        "version" => 1,
        "skill_id" => skill_id,
        "decision" => decision,
        "cohort_results" => cohorts,
        "holds" => holds.uniq.sort,
        "quarantine_reasons" => quarantine.uniq.sort,
        "transfer_contract" => {
          "artifact_only" => true,
          "model_weights_transfer" => false,
          "identity_transfer" => false,
          "credentials_transfer" => false,
          "trust_transfer" => false,
          "permissions_transfer" => false,
          "capabilities_transfer" => false,
          "execution_authority_transfer" => false,
          "human_approval_required" => true
        },
        "authority" => {
          "skill_promoted" => false, "target_modified" => false,
          "memory_written" => false, "provider_invoked" => false,
          "runtime_route_changed" => false, "trust_changed" => false,
          "permissions_changed" => false, "budget_changed" => false,
          "production_mutation" => false, "execution_authorized" => false,
          "human_review_required" => true
        },
        "limitations" => [
          "offline evaluation of supplied benchmark observations only",
          "artifact digest binds the supplied representation but does not prove its safety or provenance",
          "declared independent branches and reviewers are not independently verified",
          "holdout representativeness and benchmark label quality require external review",
          "eligibility is a proposal for human review, not skill promotion or execution authority"
        ]
      }
      result["report_digest"] = digest(result)
      result
    end

    def evaluate(input)
      return report("quarantine", nil, [], [], ["input_not_object"]) unless input.is_a?(Hash)

      manifest = input["manifest"].is_a?(Hash) ? input["manifest"] : {}
      artifact = input["skill_artifact"].is_a?(Hash) ? input["skill_artifact"] : {}
      branches = input["q_branches"].is_a?(Array) ? input["q_branches"] : []
      holds = []
      quarantine = []
      skill_id = manifest["skill_id"]

      quarantine << "skill_identity_invalid" unless valid_id?(skill_id)
      holds << "skill_version_missing" unless manifest["skill_version"].is_a?(String) && !manifest["skill_version"].empty?
      holds << "source_satellite_invalid" unless valid_id?(manifest["source_satellite_id"])
      holds << "benchmark_digest_invalid" unless valid_digest?(manifest["benchmark_digest"])
      holds << "policy_digest_invalid" unless valid_digest?(manifest["evaluation_policy_digest"])
      holds << "independent_review_missing" unless manifest["independent_reviewer_ids"].is_a?(Array) && manifest["independent_reviewer_ids"].length >= 1 && manifest["independent_reviewer_ids"].all? { |id| valid_id?(id) } && manifest["independent_reviewer_ids"].uniq.length == manifest["independent_reviewer_ids"].length

      kind = artifact["artifact_type"]
      holds << "artifact_type_not_allowlisted" unless ALLOWED_ARTIFACTS.include?(kind)
      holds << "artifact_digest_invalid" unless valid_digest?(artifact["artifact_digest"])
      holds << "artifact_tests_digest_invalid" unless valid_digest?(artifact["tests_digest"])
      quarantine.concat(scan_forbidden(artifact))
      targets = manifest["target_satellite_ids"].is_a?(Array) ? manifest["target_satellite_ids"] : []
      quarantine << "target_satellite_registry_invalid" if targets.empty? || targets.any? { |id| !valid_id?(id) } || targets.uniq.length != targets.length
      quarantine << "source_in_target_set" if targets.include?(manifest["source_satellite_id"])

      policy = manifest["acceptance_policy"].is_a?(Hash) ? manifest["acceptance_policy"] : {}
      floors = {
        "minimum_accuracy_delta" => 0.0,
        "maximum_brier_delta" => 0.0,
        "maximum_latency_ratio" => 1.0,
        "maximum_cost_ratio" => 1.0
      }
      floors.each do |key, default|
        value = policy.fetch(key, default)
        holds << "acceptance_policy_invalid:#{key}" unless numeric?(value) && value >= 0
      end
      min_holdout = policy.fetch("minimum_holdout_cases_per_branch", 5)
      holds << "minimum_holdout_invalid" unless min_holdout.is_a?(Integer) && min_holdout >= 2

      branch_ids = branches.map { |item| item.is_a?(Hash) ? item["branch_id"] : nil }
      quarantine << "q_branch_identity_invalid_or_duplicate" if branches.length < 2 || branch_ids.any? { |id| !valid_id?(id) } || branch_ids.uniq.length != branch_ids.length
      cohort_results = []
      branches.each do |branch|
        unless branch.is_a?(Hash)
          quarantine << "q_branch_not_object"
          next
        end
        bid = branch["branch_id"]
        quarantine << "q_branch_benchmark_mismatch:#{bid}" unless branch["benchmark_digest"] == manifest["benchmark_digest"]
        quarantine << "q_branch_artifact_mismatch:#{bid}" unless branch["artifact_digest"] == artifact["artifact_digest"]
        holds << "q_branch_not_independently_reviewed:#{bid}" unless branch["independent_review"] == true
        holds << "q_branch_missing_target_validation:#{bid}" unless targets.include?(branch["target_satellite_id"])
        baseline = branch["baseline"].is_a?(Hash) ? branch["baseline"] : {}
        candidate = branch["candidate"].is_a?(Hash) ? branch["candidate"] : {}
        %w[accuracy brier_score latency_ms cost_units].each do |metric|
          holds << "q_branch_metric_invalid:#{bid}:#{metric}" unless numeric?(baseline[metric]) && numeric?(candidate[metric])
        end
        train_ids = branch["train_case_ids"].is_a?(Array) ? branch["train_case_ids"] : []
        holdout_ids = branch["holdout_case_ids"].is_a?(Array) ? branch["holdout_case_ids"] : []
        holds << "q_branch_train_holdout_empty:#{bid}" if train_ids.empty? || holdout_ids.empty?
        quarantine << "q_branch_train_holdout_overlap:#{bid}" unless (train_ids & holdout_ids).empty?
        quarantine << "q_branch_duplicate_case_ids:#{bid}" if (train_ids + holdout_ids).uniq.length != train_ids.length + holdout_ids.length
        holds << "q_branch_holdout_sample_too_small:#{bid}" if holdout_ids.length < min_holdout

        if METRICS.all? { |metric| numeric?(baseline[metric]) && numeric?(candidate[metric]) }
          accuracy_delta = candidate["accuracy"] - baseline["accuracy"]
          brier_delta = candidate["brier_score"] - baseline["brier_score"]
          latency_ratio = baseline["latency_ms"].positive? ? candidate["latency_ms"] / baseline["latency_ms"] : Float::INFINITY
          cost_ratio = baseline["cost_units"].positive? ? candidate["cost_units"] / baseline["cost_units"] : Float::INFINITY
          holds << "q_branch_accuracy_regression:#{bid}" if accuracy_delta < policy.fetch("minimum_accuracy_delta", 0.0)
          holds << "q_branch_calibration_regression:#{bid}" if brier_delta > policy.fetch("maximum_brier_delta", 0.0)
          holds << "q_branch_latency_guardrail_exceeded:#{bid}" if latency_ratio > policy.fetch("maximum_latency_ratio", 1.0)
          holds << "q_branch_cost_guardrail_exceeded:#{bid}" if cost_ratio > policy.fetch("maximum_cost_ratio", 1.0)
          cohort_results << {
            "branch_id" => bid, "target_satellite_id" => branch["target_satellite_id"],
            "accuracy_delta" => accuracy_delta, "brier_delta" => brier_delta,
            "latency_ratio" => latency_ratio.finite? ? latency_ratio : nil,
            "cost_ratio" => cost_ratio.finite? ? cost_ratio : nil,
            "holdout_case_count" => holdout_ids.length
          }
        end
      end

      decision = if quarantine.any?
        "quarantine"
      elsif holds.any?
        "hold"
      else
        "skill_replication_eligible_for_human_review"
      end
      report(decision, skill_id, cohort_results, holds, quarantine)
    rescue StandardError => error
      report("quarantine", nil, [], ["evaluation_error:#{error.class.name}"], ["malformed_input"])
    end
  end
end

if $PROGRAM_NAME == __FILE__
  input = JSON.parse(File.read(ARGV.fetch(0)))
  puts JSON.pretty_generate(ACAT::VerifiedSkillReplication.evaluate(input))
end

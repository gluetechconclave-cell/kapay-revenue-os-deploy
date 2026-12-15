#!/usr/bin/env ruby
# frozen_string_literal: true
require "json"
require "digest"

module ACATAutomationCredentialGovernance
  REQUIRED = {
    "github" => ["GitHub", "GITHUB_API_TOKEN_AUTOMATION"],
    "cloudflare" => ["Cloudflare", "CLOUDFLARE_API_TOKEN_AUTOMATION"],
    "supabase" => ["Supabase", "SUPABASE_API_TOKEN_AUTOMATION"],
    "circleci" => ["CircleCI", "CIRCLECI_API_TOKEN_AUTOMATION"],
    "buildkite" => ["Buildkite", "BUILDKITE_API_TOKEN_AUTOMATION"],
    "vercel" => ["Vercel", "VERCEL_API_TOKEN_AUTOMATION"],
    "posthog" => ["PostHog", "POSTHOG_API_TOKEN_AUTOMATION"],
    "coinmarketcap" => ["CoinMarketCap", "COINMARKETCAP_API_TOKEN_AUTOMATION"],
    "context7" => ["Context7", "CONTEXT7_API_TOKEN_AUTOMATION"]
  }.freeze
  FORBIDDEN_SCOPES = ["*", "admin", "all", "root", "write:*", "delete:*"].freeze
  DIGEST = /\Asha256:[0-9a-f]{64}\z/i
  module_function

  def canonical(value)
    case value
    when Hash then value.keys.sort.each_with_object({}) { |key, out| out[key] = canonical(value[key]) }
    when Array then value.map { |item| canonical(item) }
    else value
    end
  end

  def evaluate(input)
    holds = []
    quarantine = []
    limitations = []
    unless input.is_a?(Hash) && input["schema"] == "acat.automation-credential-governance" && input["version"] == 1
      return report("quarantine", ["invalid_contract_schema"], [], [], [])
    end
    mode = input["mode"]
    return report("quarantine", [], ["invalid_evaluation_mode"], [], []) unless %w[design_only live_evidence].include?(mode)
    providers = input["providers"]
    return report("quarantine", [], ["providers_must_be_array"], [], []) unless providers.is_a?(Array)

    ids = providers.map { |item| item.is_a?(Hash) ? item["provider_id"] : nil }
    quarantine << "duplicate_or_missing_provider_identity" if ids.any? { |id| !id.is_a?(String) || id.empty? } || ids.uniq.length != ids.length
    names = providers.map { |item| item.is_a?(Hash) ? item["secret_name"] : nil }
    quarantine << "duplicate_or_missing_secret_name" if names.any? { |name| !name.is_a?(String) || name.empty? } || names.compact.uniq.length != names.compact.length

    REQUIRED.each do |id, (provider, secret_name)|
      holds << "missing_required_provider:#{id}" unless providers.any? { |item| item.is_a?(Hash) && item["provider_id"] == id }
    end

    providers.each do |item|
      next unless item.is_a?(Hash)
      id = item["provider_id"]
      expected = REQUIRED[id]
      quarantine << "unknown_provider:#{id}" unless expected
      next unless expected
      provider, secret_name = expected
      quarantine << "provider_name_mismatch:#{id}" unless item["provider"] == provider
      quarantine << "noncanonical_secret_name:#{id}" unless item["secret_name"] == secret_name
      quarantine << "generic_alias_not_isolated:#{id}" if item["secret_name"] == "API_TOKEN_AUTOMATION" && item["provider_isolated_namespace"] != true
      alias_name = item["environment_alias"]
      quarantine << "invalid_environment_alias:#{id}" if alias_name && alias_name != "API_TOKEN_AUTOMATION"
      quarantine << "generic_alias_not_isolated:#{id}" if alias_name == "API_TOKEN_AUTOMATION" && item["provider_isolated_namespace"] != true
      quarantine << "global_generic_alias_forbidden:#{id}" if item["global_generic_alias"] == true
      quarantine << "secret_material_in_fixture:#{id}" if item["secret_value_in_fixture"] == true
      quarantine << "secret_material_in_git:#{id}" if item["secret_value_in_git"] == true
      quarantine << "secret_material_in_logs:#{id}" if item["secret_value_in_logs"] == true
      quarantine << "secret_material_in_chat:#{id}" if item["secret_value_in_chat"] == true
      quarantine << "provider_invocation_out_of_scope:#{id}" if item["provider_invoked"] == true
      quarantine << "live_handshake_out_of_scope:#{id}" if item["live_handshake_performed"] == true

      status = item["credential_status"]
      quarantine << "invalid_credential_status:#{id}" unless %w[unverified planned issued stored bound authenticated authorized tested preview_verified production_approved revoked expired quarantined unknown].include?(status)
      holds << "credential_state_not_verified:#{id}" if %w[unverified planned unknown].include?(status) && mode == "live_evidence"
      quarantine << "live_credential_state_in_design_only:#{id}" if mode == "design_only" && %w[issued stored bound authenticated authorized tested preview_verified production_approved].include?(status)
      holds << "credential_revoked_or_expired:#{id}" if %w[revoked expired].include?(status)
      quarantine << "credential_quarantined:#{id}" if status == "quarantined"
      holds << "credential_type_missing:#{id}" unless item["credential_type"].is_a?(String) && !item["credential_type"].empty?
      holds << "target_store_missing:#{id}" unless item["target_store"].is_a?(String) && !item["target_store"].empty?
      if !%w[unverified planned unknown].include?(status)
        ref = item["evidence_ref"]
        digest = item["evidence_digest"]
        holds << "missing_lifecycle_evidence:#{id}" unless ref.is_a?(String) && !ref.empty?
        holds << "missing_lifecycle_digest:#{id}" if digest.nil? || digest == ""
        quarantine << "invalid_lifecycle_digest:#{id}" if digest && !(digest.is_a?(String) && DIGEST.match?(digest))
      end
      if status == "production_approved" && item["human_approval_evidence"] != true
        quarantine << "production_approval_without_human_evidence:#{id}"
      end

      scopes = item["capabilities"]
      if !scopes.is_a?(Array) || scopes.empty?
        holds << "missing_capabilities:#{id}"
      elsif scopes.any? { |scope| !scope.is_a?(String) || scope.empty? || FORBIDDEN_SCOPES.include?(scope) || scope.include?("*") }
        quarantine << "wildcard_or_invalid_capability:#{id}"
      end
      if item["provider_scopes_verified"] != true
        mode == "design_only" ? limitations << "provider_scope_mapping_pending:#{id}" : holds << "provider_scopes_not_verified:#{id}"
      end
      holds << "least_privilege_not_confirmed:#{id}" unless item["least_privilege"] == true
      holds << "rotation_policy_missing:#{id}" unless item["rotation_policy_days"].is_a?(Integer) && item["rotation_policy_days"].between?(1, 365)
      holds << "revocation_path_missing:#{id}" unless item["revocation_path_documented"] == true
      holds << "provider_namespace_not_isolated:#{id}" unless item["provider_isolated_namespace"] == true
      holds << "human_approval_not_required:#{id}" unless item["human_approval_required"] == true
      holds << "invalid_environment:#{id}" unless %w[nonproduction preview production].include?(item["environment"])
      ttl = item["evidence_ttl_seconds"]
      age = item["evidence_age_seconds"]
      if mode == "live_evidence" && ttl.nil?
        holds << "unknown_evidence_ttl:#{id}"
      elsif ttl && (!ttl.is_a?(Integer) || ttl < 1 || ttl > 86_400)
        quarantine << "invalid_evidence_ttl:#{id}"
      elsif mode == "live_evidence" && age.nil?
        holds << "unknown_evidence_age:#{id}"
      elsif age && (!age.is_a?(Numeric) || age.negative?)
        quarantine << "invalid_evidence_age:#{id}"
      elsif ttl && age && age > ttl
        holds << "stale_credential_evidence:#{id}"
      end
    end

    decision = if !quarantine.empty?
      "quarantine"
    elsif !holds.empty?
      "hold"
    else
      "credential_plan_coherent_for_human_review"
    end
    report(decision, holds.uniq.sort, quarantine.uniq.sort, providers, limitations.uniq.sort)
  end

  def report(decision, holds, quarantine, providers, limitations = [])
    body = {
      "schema" => "acat.automation-credential-governance-report",
      "version" => 1,
      "decision" => decision,
      "provider_count" => providers.length,
      "planned_or_unverified_count" => providers.count { |item| item.is_a?(Hash) && %w[planned unverified unknown].include?(item["credential_status"]) },
      "verified_credential_count" => providers.count { |item| item.is_a?(Hash) && %w[authenticated authorized tested preview_verified production_approved].include?(item["credential_status"]) },
      "holds" => holds,
      "limitations" => limitations,
      "quarantine_reasons" => quarantine,
      "authority" => {
        "network_accessed" => false,
        "credentials_issued" => false,
        "credentials_accessed" => false,
        "secrets_written" => false,
        "provider_invoked" => false,
        "live_handshake_performed" => false,
        "task_dispatched" => false,
        "event_dispatched" => false,
        "database_written" => false,
        "runtime_route_changed" => false,
        "permissions_changed" => false,
        "trust_changed" => false,
        "budget_changed" => false,
        "production_deployed" => false,
        "merge_authorized" => false,
        "human_review_required" => true
      }
    }
    body["report_digest"] = "sha256:" + Digest::SHA256.hexdigest(JSON.generate(canonical(body)))
    body
  end
end

if $PROGRAM_NAME == __FILE__
  puts JSON.pretty_generate(ACATAutomationCredentialGovernance.evaluate(JSON.parse(File.read(ARGV.fetch(0)))))
end

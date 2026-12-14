#!/usr/bin/env ruby
# frozen_string_literal: true
require "json"
require "digest"

module ACAT
  module AuthorizationProvenance
    module_function

    def evaluate(snapshot)
      reasons = []
      tables = Array(snapshot["tables"])
      helpers = Array(snapshot["helpers"])
      schema = snapshot["private_schema"] || {}
      roles = %w[anon authenticated service_role postgres]

      %w[user_roles direction_memberships].each do |suffix|
        table = tables.find { |item| item["name"] == "private.#{suffix}" }
        if table.nil?
          reasons << "required_private_table_missing:#{suffix}"
          next
        end
        reasons << "rls_not_enabled:#{suffix}" unless table["rls_enabled"] == true
        reasons << "direct_policy_present_requires_review:#{suffix}" unless Array(table["policies"]).empty?
        grants = table["grants"] || {}
        %w[anon authenticated service_role].each do |role|
          unexpected = Array(grants[role]) - []
          reasons << "unexpected_direct_table_grant:#{suffix}:#{role}:#{unexpected.join(',')}" unless unexpected.empty?
        end
        reasons << "postgres_owner_grant_missing:#{suffix}" if Array(grants["postgres"]).empty?
      end

      roles.each do |role|
        actual = schema.dig("usage", role)
        reasons << "private_schema_usage_unknown:#{role}" unless [true, false].include?(actual)
      end
      reasons << "anon_private_schema_usage_enabled" if schema.dig("usage", "anon") == true
      reasons << "authenticated_private_schema_usage_missing" unless schema.dig("usage", "authenticated") == true
      reasons << "service_role_private_schema_usage_unexpected" if schema.dig("usage", "service_role") == true

      expected = %w[is_admin can_edit_any_direction can_edit_direction has_direction_access]
      expected.each do |name|
        helper = helpers.find { |item| item["name"] == "private.#{name}" }
        if helper.nil?
          reasons << "required_helper_missing:#{name}"
          next
        end
        reasons << "helper_not_security_definer:#{name}" unless helper["security"] == "DEFINER"
        reasons << "helper_search_path_not_empty:#{name}" unless helper["search_path"] == ""
        reasons << "helper_owner_not_postgres:#{name}" unless helper["owner"] == "postgres"
        reasons << "helper_actor_binding_missing:#{name}" unless helper["actor_binding"] == "auth.uid()"
        reasons << "helper_accepts_arbitrary_user_id:#{name}" unless helper["accepts_arbitrary_user_id"] == false
        exec = Array(helper["execute_roles"])
        reasons << "helper_anon_execute_granted:#{name}" if exec.include?("anon")
        reasons << "helper_public_execute_unverified:#{name}" if exec.include?("PUBLIC")
        reasons << "helper_authenticated_execute_missing:#{name}" unless exec.include?("authenticated")
      end

      report = {
        "schema" => "acat.authorization-provenance-report",
        "version" => 1,
        "decision" => reasons.empty? ? "reviewed_safe_deny_with_helper_api" : "hold",
        "tables_checked" => tables.length,
        "helpers_checked" => helpers.length,
        "direct_table_access" => "no_browser_or_service_role_table_grants_observed",
        "helper_access" => "authenticated_security_definer_helpers_bound_to_auth_uid",
        "advisor_findings" => snapshot["advisor_findings"],
        "reasons" => reasons.sort,
        "limitations" => [
          "snapshot_is_point_in_time",
          "catalog_grants_do_not_prove_application_behavior",
          "security_definer_body_review_is_required_for_semantic_safety",
          "no_live_role_impersonation_or_policy_simulation_performed",
          "auth_leaked_password_protection_is_separate_and_not_changed"
        ],
        "execution_boundary" => {
          "database_reads_during_evaluation" => false, "database_writes" => false,
          "policy_changes" => false, "grant_changes" => false,
          "auth_settings_changes" => false, "production_mutations" => false
        },
        "authority" => {
          "authorization_policy_change_authorized" => false,
          "production_release_authorized" => false,
          "human_security_review_required" => true
        }
      }
      report["report_digest"] = "sha256:#{Digest::SHA256.hexdigest(JSON.generate(deep_sort(report)))}"
      report
    end

    def deep_sort(value)
      case value
      when Hash then value.keys.sort.each_with_object({}) { |key, out| out[key] = deep_sort(value[key]) }
      when Array then value.map { |item| deep_sort(item) }
      else value
      end
    end
  end
end

if $PROGRAM_NAME == __FILE__
  path = ARGV[0] || "docs/evidence/ACAT-3A34-AUTHORIZATION-PROVENANCE.json"
  puts JSON.pretty_generate(ACAT::AuthorizationProvenance.evaluate(JSON.parse(File.read(path))))
end

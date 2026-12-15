#!/usr/bin/env ruby
# frozen_string_literal: true
require "yaml"
require "json"
require "digest"
require "time"

module ACAT
  module CollaborationMesh
    STATES = %w[live_read_only_observation_confirmed assistant_tool_surface_available no_connector_tool_observed unknown].freeze
    RUNTIME = %w[unknown observed verified].freeze
    module_function

    def audit(manifest)
      errors = []
      errors << "manifest_not_object" unless manifest.is_a?(Hash)
      return report(["manifest_not_object"], []) unless manifest.is_a?(Hash)

      errors << "schema_invalid" unless manifest["schema"] == "acat.collaboration_capability_mesh"
      errors << "version_invalid" unless manifest["version"] == 1
      begin
        Time.iso8601(manifest.fetch("snapshot_at"))
      rescue StandardError
        errors << "snapshot_at_invalid"
      end

      policy = manifest["promotion_policy"]
      required_true = %w[connected_requires_project_handshake runtime_integration_requires_runtime_evidence unknown_blocks_promotion]
      required_false = %w[write_capabilities_default automatic_merge automatic_deploy production_mutations]
      errors << "promotion_policy_missing" unless policy.is_a?(Hash)
      if policy.is_a?(Hash)
        required_true.each { |key| errors << "policy_#{key}_must_be_true" unless policy[key] == true }
        required_false.each { |key| errors << "policy_#{key}_must_be_false" unless policy[key] == false }
      end

      providers = manifest["providers"]
      errors << "providers_missing_or_empty" unless providers.is_a?(Array) && !providers.empty?
      providers = [] unless providers.is_a?(Array)
      ids = []
      providers.each do |provider|
        unless provider.is_a?(Hash)
          errors << "provider_not_object"
          next
        end
        id = provider["id"]
        errors << "provider_id_invalid" unless id.is_a?(String) && id.match?(/\\A[a-z][a-z0-9_]*\\z/)
        ids << id if id.is_a?(String)
        errors << "provider_capabilities_invalid" unless provider["capabilities"].is_a?(Array) && !provider["capabilities"].empty?
        errors << "provider_evidence_state_invalid" unless STATES.include?(provider["evidence_state"])
        errors << "provider_runtime_state_invalid" unless RUNTIME.include?(provider["runtime_integration"])
        errors << "provider_write_must_remain_disabled" unless provider["write_enabled"] == false
        if provider["evidence_state"] == "no_connector_tool_observed" && provider["runtime_integration"] != "unknown"
          errors << "unobserved_provider_runtime_must_be_unknown"
        end
      end
      errors << "duplicate_provider_ids" unless ids.uniq.length == ids.length
      report(errors.uniq.sort, providers)
    end

    def report(errors, providers)
      result = {
        "schema" => "acat.collaboration-capability-mesh-report",
        "version" => 1,
        "decision" => errors.empty? ? "human_review_required" : "invalid_manifest",
        "provider_count" => providers.length,
        "errors" => errors,
        "runtime_actions" => {
          "provider_calls" => false,
          "database_writes" => false,
          "automatic_merge" => false,
          "automatic_deploy" => false,
          "production_mutations" => false
        }
      }
      result["digest"] = "sha256:#{Digest::SHA256.hexdigest(JSON.generate(result))}"
      result
    end
  end
end

if $PROGRAM_NAME == __FILE__
  input = YAML.safe_load_file(ARGV.fetch(0), permitted_classes: [], aliases: false)
  puts JSON.pretty_generate(ACAT::CollaborationMesh.audit(input))
end

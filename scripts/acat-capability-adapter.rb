#!/usr/bin/env ruby
# frozen_string_literal: true

# Normalize read-only provider snapshots into a minimal, deterministic ACAT
# evidence envelope. This file performs no network requests and accepts no
# credentials. Provider API calls are made by the authorized control plane;
# only allowlisted metadata is retained here.

require "json"
require "digest"
require "time"

module ACAT
  module CapabilityAdapter
    class ContractError < StandardError; end

    SCHEMA = "acat.capability_evidence"
    VERSION = 1

    ALLOWLIST = {
      ["github", "repository"] => %w[full_name default_branch commit_sha files],
      ["github", "workflow_runs"] => %w[runs],
      ["github", "pull_request"] => %w[number title state draft merged mergeable base head head_sha updated_at],
      ["cloudflare", "worker"] => %w[name version deployment_id deployment_created_on logs_enabled traces_enabled previews_enabled workers_dev_enabled resource_bindings],
      ["cloudflare", "pages_deployment"] => %w[project deployment_id stage commit_sha branch url environment created_on],
      ["cloudflare", "pages_project"] => %w[name production_branch build_command root_dir destination_dir deployments_enabled production_deployments_enabled preview_deployment_setting source_owner source_repo],
      ["cloudflare", "pages_projects"] => %w[projects],
      ["cloudflare", "pages_deployments"] => %w[deployments],
      ["cloudflare", "worker_scripts"] => %w[scripts],
      ["supabase", "project"] => %w[ref status region database_version engine],
      ["supabase", "schema"] => %w[table_count table_names rls_enabled_tables],
      ["supabase", "edge_functions"] => %w[functions],
      ["supabase", "migrations"] => %w[migration_count latest_version]
    }.freeze

    module_function

    def normalize(snapshot)
      raise ContractError, "snapshot must be an object" unless snapshot.is_a?(Hash)

      provider = snapshot["provider"]
      resource = snapshot["resource"]
      fields = ALLOWLIST[[provider, resource]]
      raise ContractError, "unsupported provider/resource pair" unless fields

      observed_at = snapshot["observed_at"]
      begin
        normalized_time = Time.iso8601(observed_at.to_s).utc.iso8601
      rescue ArgumentError
        raise ContractError, "observed_at must be ISO-8601"
      end

      payload = snapshot["payload"]
      raise ContractError, "payload must be an object" unless payload.is_a?(Hash)

      facts = {}
      fields.each do |field|
        next unless payload.key?(field)
        facts[field] = normalize_value(field, payload[field])
      end

      identity = {
        "schema" => SCHEMA,
        "schema_version" => VERSION,
        "provider" => provider,
        "resource" => resource,
        "observed_at" => normalized_time,
        "status" => "observed",
        "facts" => facts
      }
      digest = Digest::SHA256.hexdigest(canonical_json(identity))
      identity.merge("evidence_digest" => "sha256:#{digest}")
    end

    def normalize_value(field, value)
      case field
      when "files"
        bounded_array(value, 500).filter_map do |item|
          next unless item.is_a?(Hash) && item["path"].is_a?(String) && item["sha"].is_a?(String)
          { "path" => item["path"], "sha" => item["sha"] }
        end
      when "runs"
        bounded_array(value, 100).filter_map do |item|
          next unless item.is_a?(Hash)
          allowed = %w[id name status conclusion head_sha event html_url]
          item.select { |key, val| allowed.include?(key) && scalar?(val) }
        end
      when "resource_bindings"
        bounded_array(value, 100).filter_map do |item|
          next unless item.is_a?(Hash)
          allowed = %w[type name resource_id]
          item.select { |key, val| allowed.include?(key) && scalar?(val) }
        end
      when "projects"
        bounded_array(value, 50).filter_map do |item|
          next unless item.is_a?(Hash)
          allowed = %w[name production_branch build_command root_dir destination_dir deployments_enabled production_deployments_enabled preview_deployment_setting source_owner source_repo]
          item.select { |key, val| allowed.include?(key) && scalar?(val) }
        end
      when "deployments"
        bounded_array(value, 100).filter_map do |item|
          next unless item.is_a?(Hash)
          allowed = %w[id environment created_on latest_stage branch]
          item.select { |key, val| allowed.include?(key) && scalar?(val) }
        end
      when "scripts"
        bounded_array(value, 100).filter_map do |item|
          next unless item.is_a?(Hash)
          allowed = %w[id created_on modified_on etag has_assets]
          item.select { |key, val| allowed.include?(key) && scalar?(val) }
        end
      when "functions"
        bounded_array(value, 100).filter_map do |item|
          next unless item.is_a?(Hash)
          allowed = %w[slug status version verify_jwt]
          item.select { |key, val| allowed.include?(key) && scalar?(val) }
        end
      when "table_names", "rls_enabled_tables"
        bounded_array(value, 500).select { |item| item.is_a?(String) }
      else
        scalar?(value) ? value : nil
      end
    end

    def bounded_array(value, max)
      raise ContractError, "expected an array" unless value.is_a?(Array)
      value.first(max)
    end
    private_class_method :bounded_array

    def scalar?(value)
      value.nil? || value.is_a?(String) || value.is_a?(Numeric) || value == true || value == false
    end
    private_class_method :scalar?

    def canonical_json(value)
      case value
      when Hash
        "{" + value.keys.sort.map { |key| JSON.generate(key) + ":" + canonical_json(value[key]) }.join(",") + "}"
      when Array
        "[" + value.map { |item| canonical_json(item) }.join(",") + "]"
      else
        JSON.generate(value)
      end
    end
    private_class_method :canonical_json
  end
end

if $PROGRAM_NAME == __FILE__
  begin
    input = JSON.parse($stdin.read)
    puts JSON.pretty_generate(ACAT::CapabilityAdapter.normalize(input))
  rescue JSON::ParserError => error
    warn "invalid JSON: #{error.message}"
    exit 2
  rescue ACAT::CapabilityAdapter::ContractError => error
    warn "contract error: #{error.message}"
    exit 2
  end
end

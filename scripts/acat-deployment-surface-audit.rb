#!/usr/bin/env ruby
# frozen_string_literal: true
require "json"
require "digest"

module ACAT
  module DeploymentSurfaceAudit
    VERSION = "1.0.0"
    module_function

    def audit(input)
      raise ArgumentError, "input must be an object" unless input.is_a?(Hash)
      paths = input.fetch("repository_paths")
      raise ArgumentError, "repository_paths must be an array of strings" unless paths.is_a?(Array) && paths.all? { |p| p.is_a?(String) }

      pages = input.fetch("pages")
      worker = input.fetch("worker_build")
      deployed = input.fetch("deployed_worker")
      [pages, worker, deployed].each { |v| raise ArgumentError, "surface evidence must be an object" unless v.is_a?(Hash) }

      findings = []
      pages_root = normalize_root(pages["root_directory"])
      worker_root = normalize_root(worker["root_directory"])
      worker_config = paths.any? { |p| %w[wrangler.toml wrangler.json wrangler.jsonc].include?(p) || p.end_with?("/wrangler.toml", "/wrangler.json", "/wrangler.jsonc") }
      worker_entry = paths.any? { |p| p.match?(%r{\A(?:workers?/|src/|worker/).+\.(?:m?[jt]s|[jt]sx)\z}) }

      findings << finding("worker_source_config_missing", "blocker", "No Wrangler configuration exists in the inspected repository tree.") unless worker_config
      findings << finding("worker_entrypoint_missing", "blocker", "No Worker entrypoint was found in the inspected repository tree.") unless worker_entry

      if worker["previews_enabled"] != true
        findings << finding("worker_build_previews_disabled", "blocker", "Cloudflare Workers Builds PR previews are disabled.")
      end
      preview = worker["previews_base_config"]
      unless preview.is_a?(Hash) && preview["deploy_command"].is_a?(String) && !preview["deploy_command"].strip.empty?
        findings << finding("worker_preview_config_missing", "blocker", "A separate preview build/deploy configuration is absent.")
      end

      prod_command = worker.dig("production_settings", "deploy_command")
      if prod_command.to_s.match?(/wrangler\s+preview/)
        findings << finding("preview_command_in_production_settings", "critical", "Production settings point to a preview command instead of a production deploy command.")
      end

      if worker["auto_build_enabled"] == true && (!worker_config || !worker_entry)
        findings << finding("auto_build_without_worker_source", "high", "Automatic Worker builds are enabled although this repository does not contain the Worker source contract.")
      end

      if roots_overlap?(pages_root, worker_root)
        findings << finding("shared_build_root", "high", "Pages and Worker Builds use the same root directory.")
      end

      if deployed["version_preview_enabled"] == true && worker["previews_enabled"] != true
        findings << finding("preview_semantics_mismatch", "info", "A deployed Worker version-preview endpoint exists, but Workers Builds Git previews are disabled. These are different preview mechanisms.")
      end

      blockers = findings.count { |f| %w[critical blocker high].include?(f["severity"]) }
      status = blockers.positive? ? "blocked" : "reviewable"
      result = {
        "contract" => "acat.deployment_surface_audit",
        "version" => VERSION,
        "status" => status,
        "findings" => findings,
        "evidence_summary" => {
          "pages_root" => pages_root,
          "worker_build_root" => worker_root,
          "worker_config_present" => worker_config,
          "worker_entrypoint_present" => worker_entry,
          "workers_build_previews_enabled" => worker["previews_enabled"] == true,
          "worker_version_preview_enabled" => deployed["version_preview_enabled"] == true
        },
        "safety" => {
          "cloudflare_api_called" => false,
          "configuration_changed" => false,
          "worker_deployed" => false,
          "production_mutated" => false,
          "credentials_read" => false
        }
      }
      result["digest"] = Digest::SHA256.hexdigest(canonical_json(result))
      result
    end

    def normalize_root(value)
      return nil unless value.is_a?(String) && !value.strip.empty?
      value == "/" ? "/" : value.sub(%r{/\z}, "")
    end

    def roots_overlap?(left, right)
      return false unless left && right
      left == right || left == "/" || right == "/" || left.start_with?("#{right}/") || right.start_with?("#{left}/")
    end

    def finding(code, severity, message)
      { "code" => code, "severity" => severity, "message" => message }
    end

    def canonical_json(value)
      case value
      when Hash
        value.keys.sort.to_h { |key| [key, JSON.parse(canonical_json(value[key]))] }.to_json
      when Array
        value.map { |item| JSON.parse(canonical_json(item)) }.to_json
      else
        JSON.generate(value)
      end
    end
  end
end

if $PROGRAM_NAME == __FILE__
  begin
    input = JSON.parse(STDIN.read)
    puts JSON.generate(ACAT::DeploymentSurfaceAudit.audit(input))
  rescue StandardError => error
    warn({ "error" => error.class.name, "message" => error.message }.to_json)
    exit 1
  end
end

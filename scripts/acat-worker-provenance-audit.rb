#!/usr/bin/env ruby
# frozen_string_literal: true
require "json"
require "digest"

module ACAT
  module WorkerProvenanceAudit
    VERSION = "1.0.0"
    module_function

    def audit(input)
      raise ArgumentError, "input must be an object" unless input.is_a?(Hash)
      worker = input.fetch("deployed_worker")
      repo = input.fetch("repository")
      build = input.fetch("worker_build")
      [worker, repo, build].each { |v| raise ArgumentError, "evidence sections must be objects" unless v.is_a?(Hash) }

      findings = []
      assets = worker["assets"]
      assets = {} unless assets.is_a?(Hash)
      bindings = worker["bindings"]
      bindings = [] unless bindings.is_a?(Array)
      paths = repo["paths"]
      raise ArgumentError, "repository.paths must be an array" unless paths.is_a?(Array) && paths.all? { |p| p.is_a?(String) }

      assets_only_candidate = assets["serve_directly"] == true && bindings.empty? && worker["handlers_present"] != true
      artifact_class = assets_only_candidate ? "static_assets_only_candidate" : "worker_runtime_or_mixed"
      findings << finding("static_assets_artifact_candidate", "info",
                          "Cloudflare metadata indicates direct static asset serving; this is not proof of source lineage.") if assets_only_candidate

      wrangler = paths.any? { |p| %w[wrangler.toml wrangler.json wrangler.jsonc].include?(p) || p.match?(%r{(?:^|/)wrangler\.(?:toml|json|jsonc)\z}) }
      findings << finding("wrangler_config_missing", "blocker",
                          "No Wrangler configuration was found in the inspected repository tree.") unless wrangler

      source_root = build["root_directory"]
      pages_root = repo["pages_root"]
      if source_root == pages_root
        findings << finding("worker_pages_root_collision", "high",
                            "Worker build root equals the Pages root; isolate deployable surfaces before enabling builds.")
      end

      if repo["asset_manifest_digest_match"] != true
        findings << finding("asset_lineage_unverified", "blocker",
                            "No verified digest links the deployed asset artifact to a repository commit/build output.")
      end
      if repo["source_commit"] == nil || repo["source_commit"].to_s.empty?
        findings << finding("source_commit_unresolved", "blocker",
                            "No exact repository commit is proven as the source of the deployed Worker artifact.")
      end
      if repo["asset_output_path"] == nil || repo["asset_output_path"].to_s.empty?
        findings << finding("asset_output_path_unresolved", "blocker",
                            "The exact repository asset output path has not been proven.")
      end
      if build["production_deploy_command"].to_s.match?(/wrangler\s+preview/)
        findings << finding("preview_command_in_production", "critical",
                            "Production build settings use a preview command.")
      end

      blockers = findings.count { |f| %w[critical blocker high].include?(f["severity"]) }
      result = {
        "contract" => "acat.worker_provenance_audit",
        "version" => VERSION,
        "artifact_class" => artifact_class,
        "status" => blockers.positive? ? "blocked" : "reviewable",
        "provenance" => {
          "source_commit_verified" => !repo["source_commit"].to_s.empty?,
          "asset_digest_match_verified" => repo["asset_manifest_digest_match"] == true,
          "asset_output_path_verified" => !repo["asset_output_path"].to_s.empty?
        },
        "findings" => findings,
        "safety" => {
          "provider_invocation" => false,
          "credentials_read" => false,
          "configuration_changed" => false,
          "worker_deployed" => false,
          "production_mutated" => false
        }
      }
      result["digest"] = Digest::SHA256.hexdigest(canonical_json(result))
      result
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
    puts JSON.generate(ACAT::WorkerProvenanceAudit.audit(JSON.parse(STDIN.read)))
  rescue StandardError => error
    warn({ "error" => error.class.name, "message" => error.message }.to_json)
    exit 1
  end
end

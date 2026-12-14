#!/usr/bin/env ruby
# frozen_string_literal: true
require "json"
require "digest"

module ACAT
  module BuildAttestation
    VERSION = "1.0.0"
    SHA256 = /\\A[a-f0-9]{64}\\z/
    COMMIT = /\\A(?:[a-f0-9]{40}|[a-f0-9]{64})\\z/
    module_function

    def canonical(value)
      case value
      when Hash
        "{" + value.keys.sort.map { |k| JSON.generate(k.to_s) + ":" + canonical(value[k]) }.join(",") + "}"
      when Array
        "[" + value.map { |v| canonical(v) }.join(",") + "]"
      else
        JSON.generate(value)
      end
    end

    def attest(input)
      raise ArgumentError, "input must be an object" unless input.is_a?(Hash)
      source = input.fetch("source")
      workflow = input.fetch("workflow")
      build = input.fetch("build")
      artifact = input.fetch("artifact")
      raise ArgumentError, "invalid repository identity" unless source["repository"].to_s.match?(/\\A[a-zA-Z0-9_.-]+\\/[a-zA-Z0-9_.-]+\\z/)
      raise ArgumentError, "invalid full commit SHA" unless source["commit"].to_s.match?(COMMIT)
      raise ArgumentError, "workflow path must be repository-relative" unless safe_relative?(workflow["path"])
      raise ArgumentError, "workflow run identity is invalid" unless workflow["run_id"].is_a?(Integer) && workflow["run_id"] > 0 && workflow["run_attempt"].is_a?(Integer) && workflow["run_attempt"] > 0
      raise ArgumentError, "build command digest invalid" unless build["command_sha256"].to_s.match?(SHA256)
      raise ArgumentError, "dependency lock digest invalid" unless build["dependency_lock_sha256"].to_s.match?(SHA256)
      raise ArgumentError, "output directory invalid" unless safe_relative?(build["output_directory"])
      raise ArgumentError, "artifact manifest digest invalid" unless artifact["manifest_sha256"].to_s.match?(SHA256)
      raise ArgumentError, "artifact source commit mismatch" unless artifact["source_commit"] == source["commit"]
      payload = {
        "contract" => "acat.build_attestation",
        "version" => VERSION,
        "source" => source,
        "workflow" => workflow,
        "build" => build,
        "artifact" => artifact,
        "release_authorized" => false
      }
      payload["attestation_sha256"] = Digest::SHA256.hexdigest(canonical(payload))
      payload
    end

    def validate(attestation)
      raise ArgumentError, "attestation must be an object" unless attestation.is_a?(Hash)
      supplied = attestation["attestation_sha256"]
      payload = attestation.reject { |k, _| k == "attestation_sha256" }
      raise ArgumentError, "unsupported contract" unless payload["contract"] == "acat.build_attestation" && payload["version"] == VERSION
      raise ArgumentError, "attestation digest mismatch" unless supplied.to_s.match?(SHA256) && supplied == Digest::SHA256.hexdigest(canonical(payload))
      raise ArgumentError, "release authorization must remain false" unless payload["release_authorized"] == false
      raise ArgumentError, "artifact/source commit mismatch" unless payload.dig("artifact", "source_commit") == payload.dig("source", "commit")
      true
    end

    def reconcile(attestation:, deployment:)
      validate(attestation)
      raise ArgumentError, "deployment evidence must be an object" unless deployment.is_a?(Hash)
      checks = {
        "source_commit_match" => deployment["source_commit"] == attestation.dig("source", "commit"),
        "artifact_digest_match" => deployment["artifact_manifest_sha256"] == attestation.dig("artifact", "manifest_sha256"),
        "environment_is_preview" => deployment["environment"] == "preview",
        "deployment_success" => deployment["status"] == "success"
      }
      {
        "contract" => "acat.build_deployment_reconciliation",
        "version" => VERSION,
        "status" => checks.values.all? ? "reconciled_preview" : "evidence_mismatch",
        "checks" => checks,
        "release_eligible" => false,
        "production_authorized" => false,
        "safety" => {
          "provider_invocation" => false,
          "credentials_read" => false,
          "deployment_performed" => false,
          "production_mutated" => false
        }
      }
    end

    def safe_relative?(path)
      return false unless path.is_a?(String) && !path.empty?
      !path.start_with?("/", "../") && !path.split("/").include?("..") && !path.split("/").include?(".")
    end
  end
end

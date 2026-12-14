#!/usr/bin/env ruby
# frozen_string_literal: true

# Normalize trusted GitHub event envelopes into minimal ACAT observations.
# No network calls, credentials, raw payload retention, or provider mutations.

require "json"
require "digest"
require "time"

module ACAT
  module EventObserver
    SCHEMA = "acat.event_observation"
    VERSION = 1
    MAX_INPUT_BYTES = 1_000_000
    MAX_TEXT = 200
    WORKFLOW_ALLOWLIST = [
      "ACAT integration registry validation",
      "Validate application JavaScript",
      "Release browser and endpoint smoke tests"
    ].freeze
    CHECK_ALLOWLIST = [
      "Cloudflare Pages: kapay-revenue-os",
      "Workers Builds: kapay-revenue-os-deploy",
      "Supabase Preview"
    ].freeze
    DEPLOYMENT_ENVIRONMENTS = %w[preview production].freeze
    WORKFLOW_ALLOWLIST = [
      "ACAT integration registry validation",
      "Validate application JavaScript",
      "Release browser and endpoint smoke tests"
    ].freeze
    CHECK_ALLOWLIST = [
      "Cloudflare Pages: kapay-revenue-os",
      "Workers Builds: kapay-revenue-os-deploy",
      "Supabase Preview"
    ].freeze
    DEPLOYMENT_ENVIRONMENTS = %w[preview production].freeze
    REPOSITORY_PATTERN = /\\A[A-Za-z0-9_.-]+\\/[A-Za-z0-9_.-]+\\z/

    class ContractError < StandardError; end
    module_function

    def safe_text(value, field)
      raise ContractError, "#{field} must be a string" unless value.is_a?(String)
      cleaned = value.encode("UTF-8", invalid: :replace, undef: :replace, replace: "")
                    .gsub(/[[:cntrl:]]/, " ").strip
      raise ContractError, "#{field} is empty" if cleaned.empty?
      cleaned[0, MAX_TEXT]
    end

    def sha(value, field)
      text = safe_text(value, field)
      raise ContractError, "#{field} must be a hexadecimal commit SHA" unless text.match?(/\\A[0-9a-fA-F]{40,64}\\z/)
      text.downcase
    end

    def source_timestamp(value, observed)
      return nil if value.nil? || value == ""
      parsed = Time.iso8601(value.to_s).utc
      raise ContractError, "source timestamp is in the future" if parsed > Time.iso8601(observed)
      parsed.iso8601
    rescue ArgumentError
      raise ContractError, "source timestamp must be ISO-8601"
    end

    def source_timestamp(value, observed)
      return nil if value.nil? || value == ""
      parsed = Time.iso8601(value.to_s).utc
      raise ContractError, "source timestamp is in the future" if parsed > Time.iso8601(observed)
      parsed.iso8601
    rescue ArgumentError
      raise ContractError, "source timestamp must be ISO-8601"
    end

    def repository(payload, expected)
      actual = payload.dig("repository", "full_name")
      actual = expected if actual.nil? && payload["repository"].nil?
      actual = safe_text(actual, "repository")
      raise ContractError, "repository name is invalid" unless actual.match?(REPOSITORY_PATTERN)
      raise ContractError, "event repository does not match workflow repository" unless actual.casecmp?(expected)
      actual
    end

    def build(event_name:, expected_repository:, payload:, observed_at: Time.now.utc.iso8601)
      raise ContractError, "payload must be an object" unless payload.is_a?(Hash)
      raise ContractError, "expected repository is invalid" unless expected_repository.is_a?(String) && expected_repository.match?(REPOSITORY_PATTERN)

      observed = begin
        Time.iso8601(observed_at.to_s).utc.iso8601
      rescue ArgumentError
        raise ContractError, "observed_at must be ISO-8601"
      end
      repo = repository(payload, expected_repository)
      facts = {}
      kind = nil
      source_id = nil
      state = nil

      case event_name
      when "workflow_run"
        run = payload["workflow_run"]
        raise ContractError, "workflow_run object is required" unless run.is_a?(Hash)
        kind = "workflow_run"
        source_id = safe_text(run["id"].to_s, "workflow_run.id")
        facts["workflow_name"] = safe_text(run["name"], "workflow_run.name")
        raise ContractError, "workflow is not allowlisted" unless WORKFLOW_ALLOWLIST.include?(facts["workflow_name"])
        facts["source_timestamp"] = source_timestamp(run["completed_at"], observed)
        raise ContractError, "workflow is not allowlisted" unless WORKFLOW_ALLOWLIST.include?(facts["workflow_name"])
        facts["source_timestamp"] = source_timestamp(run["completed_at"], observed)
        facts["workflow_event"] = safe_text(run["event"], "workflow_run.event")
        facts["run_attempt"] = Integer(run["run_attempt"] || 1)
        facts["head_sha"] = sha(run["head_sha"], "workflow_run.head_sha")
        facts["head_branch"] = safe_text(run["head_branch"], "workflow_run.head_branch")
        state = safe_text(run["conclusion"], "workflow_run.conclusion")
        raise ContractError, "workflow_run must be completed" unless run["status"] == "completed"
      when "check_run"
        check = payload["check_run"]
        raise ContractError, "check_run object is required" unless check.is_a?(Hash)
        kind = "check_run"
        source_id = safe_text(check["id"].to_s, "check_run.id")
        facts["check_name"] = safe_text(check["name"], "check_run.name")
        raise ContractError, "check is not allowlisted" unless CHECK_ALLOWLIST.include?(facts["check_name"])
        facts["source_timestamp"] = source_timestamp(check["completed_at"], observed)
        raise ContractError, "check is not allowlisted" unless CHECK_ALLOWLIST.include?(facts["check_name"])
        facts["source_timestamp"] = source_timestamp(check["completed_at"], observed)
        facts["head_sha"] = sha(check["head_sha"], "check_run.head_sha")
        state = safe_text(check["conclusion"], "check_run.conclusion")
        raise ContractError, "check_run must be completed" unless check["status"] == "completed"
      when "deployment_status"
        deployment = payload["deployment"]
        status = payload["deployment_status"]
        raise ContractError, "deployment object is required" unless deployment.is_a?(Hash)
        raise ContractError, "deployment_status object is required" unless status.is_a?(Hash)
        kind = "deployment_status"
        source_id = safe_text(status["id"].to_s, "deployment_status.id")
        facts["deployment_id"] = safe_text(deployment["id"].to_s, "deployment.id")
        facts["environment"] = safe_text(deployment["environment"], "deployment.environment")
        raise ContractError, "deployment environment is not allowlisted" unless DEPLOYMENT_ENVIRONMENTS.include?(facts["environment"].downcase)
        facts["source_timestamp"] = source_timestamp(status["created_at"], observed)
        raise ContractError, "deployment environment is not allowlisted" unless DEPLOYMENT_ENVIRONMENTS.include?(facts["environment"].downcase)
        facts["source_timestamp"] = source_timestamp(status["created_at"], observed)
        facts["production_environment"] = deployment["production_environment"] == true
        facts["transient_environment"] = deployment["transient_environment"] == true
        facts["deployment_ref"] = safe_text(deployment["ref"], "deployment.ref")
        facts["deployment_sha"] = sha(deployment["sha"], "deployment.sha")
        state = safe_text(status["state"], "deployment_status.state")
      when "workflow_dispatch"
        kind = "workflow_dispatch"
        source_id = safe_text(ENV.fetch("GITHUB_RUN_ID", "manual"), "workflow_dispatch.run_id")
        state = "requested"
      else
        raise ContractError, "unsupported event type"
      end

      facts.delete("source_timestamp") if facts["source_timestamp"].nil?
      facts.delete("source_timestamp") if facts["source_timestamp"].nil?
      identity = {
        "schema" => SCHEMA,
        "version" => VERSION,
        "event_name" => event_name,
        "repository" => repo,
        "kind" => kind,
        "source_id" => source_id,
        "state" => state,
        "facts" => facts
      }
      digest = Digest::SHA256.hexdigest(canonical(identity))
      identity.merge(
        "observed_at" => observed,
        "event_id" => "sha256:#{digest}",
        "execution" => {
          "network_access" => false,
          "credential_access" => false,
          "raw_payload_retained" => false,
          "provider_actions" => false,
          "production_mutations" => false
        }
      )
    rescue ArgumentError, TypeError => error
      raise ContractError, "invalid event field: #{error.message}"
    end

    def canonical(value)
      case value
      when Hash
        "{" + value.keys.sort.map { |key| JSON.generate(key) + ":" + canonical(value[key]) }.join(",") + "}"
      when Array
        "[" + value.map { |item| canonical(item) }.join(",") + "]"
      else
        JSON.generate(value)
      end
    end
    private_class_method :canonical
  end
end

if $PROGRAM_NAME == __FILE__
  begin
    event_name = ARGV.fetch(0)
    expected_repository = ARGV.fetch(1)
    raw = $stdin.read
    raise ACAT::EventObserver::ContractError, "input exceeds 1 MB" if raw.bytesize > ACAT::EventObserver::MAX_INPUT_BYTES
    payload = JSON.parse(raw)
    puts JSON.pretty_generate(
      ACAT::EventObserver.build(
        event_name: event_name,
        expected_repository: expected_repository,
        payload: payload
      )
    )
  rescue JSON::ParserError => error
    warn "invalid event JSON: #{error.message}"
    exit 2
  rescue IndexError
    warn "usage: ruby scripts/acat-event-observer.rb EVENT_NAME OWNER/REPOSITORY"
    exit 2
  rescue ACAT::EventObserver::ContractError => error
    warn "ACAT event observer: #{error.message}"
    exit 2
  end
end

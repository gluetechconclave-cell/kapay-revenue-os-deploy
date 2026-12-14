#!/usr/bin/env ruby
# frozen_string_literal: true

# Offline-only adaptive integration planner.
# It selects among declared, already-observed provider capabilities but never
# calls providers, reads credentials, sends events, or mutates infrastructure.

require "json"
require "digest"
require "time"

module ACAT
  module AdaptiveOrchestrator
    class ContractError < StandardError; end

    SAFE_ENVIRONMENTS = %w[offline test preview].freeze
    SAFE_CAPABILITIES = %w[
      source_control workflow_evidence deployment_metadata project_metadata
      schema_metadata edge_function_metadata migration_metadata research_read
      health_read
    ].freeze
    SAFE_STATUSES = %w[connected tested].freeze
    SAFE_COSTS = %w[free existing_quota].freeze

    module_function

    def plan(input, now: nil, max_evidence_age_seconds: 86_400)
      raise ContractError, "input must be an object" unless input.is_a?(Hash)
      environment = input["environment"]
      raise ContractError, "only offline/test/preview planning is allowed" unless SAFE_ENVIRONMENTS.include?(environment)

      request_id = required_string(input, "request_id")
      planning_time = parse_time(now || input["planning_at"], "planning_at")
      nodes = input["nodes"]
      providers = input["providers"]
      raise ContractError, "nodes must be a non-empty array" unless nodes.is_a?(Array) && !nodes.empty?
      raise ContractError, "providers must be an array" unless providers.is_a?(Array)

      node_map = {}
      nodes.each do |node|
        raise ContractError, "node must be an object" unless node.is_a?(Hash)
        id = required_string(node, "id")
        raise ContractError, "duplicate node id: #{id}" if node_map.key?(id)
        capability = required_string(node, "capability")
        raise ContractError, "capability is not allowed in offline mode: #{capability}" unless SAFE_CAPABILITIES.include?(capability)
        deps = node.fetch("depends_on", [])
        raise ContractError, "depends_on must be an array" unless deps.is_a?(Array) && deps.all? { |dep| dep.is_a?(String) }
        node_map[id] = {"id" => id, "capability" => capability, "depends_on" => deps}
      end

      node_map.each_value do |node|
        node["depends_on"].each do |dep|
          raise ContractError, "unknown dependency #{dep} for #{node["id"]}" unless node_map.key?(dep)
          raise ContractError, "self dependency for #{node["id"]}" if dep == node["id"]
        end
      end

      ordered = topological_order(node_map)
      steps = ordered.map do |node|
        provider = select_provider(node["capability"], providers, planning_time, max_evidence_age_seconds)
        {
          "node_id" => node["id"],
          "capability" => node["capability"],
          "depends_on" => node["depends_on"].sort,
          "provider_id" => provider.fetch("id"),
          "provider" => provider.fetch("provider"),
          "contract_version" => provider.fetch("contract_version"),
          "evidence_observed_at" => provider.fetch("evidence_observed_at"),
          "execution" => "not_executed"
        }
      end

      result = {
        "schema" => "acat.adaptive_plan",
        "schema_version" => 1,
        "request_id" => request_id,
        "environment" => environment,
        "execution_mode" => "preview_simulation",
        "network_access" => false,
        "credential_access" => false,
        "production_mutations" => false,
        "steps" => steps
      }
      result["plan_digest"] = "sha256:#{Digest::SHA256.hexdigest(canonical_json(result))}"
      result
    end

    def select_provider(capability, providers, planning_time, max_age)
      candidates = providers.filter_map do |provider|
        next unless provider.is_a?(Hash)
        next unless provider["id"].is_a?(String) && provider["provider"].is_a?(String)
        next unless provider["capabilities"].is_a?(Array) && provider["capabilities"].include?(capability)
        next unless provider["scopes"].is_a?(Array) && provider["scopes"].include?(capability)
        next unless SAFE_STATUSES.include?(provider["status"])
        next unless provider["read_only"] == true
        next unless SAFE_COSTS.include?(provider["cost_class"])
        next unless provider["contract_version"].is_a?(String) && !provider["contract_version"].empty?

        observed = parse_time(provider["evidence_observed_at"], "evidence_observed_at")
        age = planning_time - observed
        next if age.negative? || age > max_age

        [provider, age]
      end
      raise ContractError, "no eligible fresh read-only provider for capability #{capability}" if candidates.empty?

      # Stable policy: prefer free quota, then freshest evidence, then provider ID.
      candidates.sort_by do |provider, age|
        [provider["cost_class"] == "free" ? 0 : 1, age, provider["id"]]
      end.first.first
    end
    private_class_method :select_provider

    def topological_order(node_map)
      indegree = node_map.transform_values { |node| node["depends_on"].length }
      dependents = Hash.new { |hash, key| hash[key] = [] }
      node_map.each_value do |node|
        node["depends_on"].each { |dep| dependents[dep] << node["id"] }
      end
      ready = indegree.select { |_id, degree| degree.zero? }.keys.sort
      result = []
      until ready.empty?
        id = ready.shift
        result << node_map.fetch(id)
        dependents[id].sort.each do |child|
          indegree[child] -= 1
          ready << child if indegree[child].zero?
        end
        ready.sort!
      end
      raise ContractError, "dependency cycle detected" unless result.length == node_map.length
      result
    end
    private_class_method :topological_order

    def parse_time(value, field)
      return value.utc if value.is_a?(Time)
      raise ContractError, "#{field} must be ISO-8601" unless value.is_a?(String)
      Time.iso8601(value).utc
    rescue ArgumentError
      raise ContractError, "#{field} must be ISO-8601"
    end
    private_class_method :parse_time

    def required_string(hash, key)
      value = hash[key]
      raise ContractError, "#{key} must be a non-empty string" unless value.is_a?(String) && !value.empty?
      value
    end
    private_class_method :required_string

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

    class EventLedger
      def initialize
        @seen = {}
      end

      def accept!(event)
        raise ContractError, "event must be an object" unless event.is_a?(Hash)
        source = event["source"]
        key = event["idempotency_key"]
        raise ContractError, "source and idempotency_key are required" unless source.is_a?(String) && key.is_a?(String) && !key.empty?
        identity = [source, key]
        digest = Digest::SHA256.hexdigest(AdaptiveOrchestrator.send(:canonical_json, event))
        previous = @seen[identity]
        raise ContractError, "idempotency payload conflict" if previous && previous != digest
        return :duplicate if previous
        @seen[identity] = digest
        :accepted
      end
    end

    def redact(message)
      message.to_s
        .gsub(/(?i)(authorization\s*[:=]\s*bearer\s+)[^\s,;]+/, '\\1[REDACTED]')
        .gsub(/(?i)((?:api[_-]?key|access[_-]?token|secret)\s*[:=]\s*)[^\s,;]+/, '\\1[REDACTED]')
    end
  end
end

if $PROGRAM_NAME == __FILE__
  begin
    input = JSON.parse($stdin.read)
    puts JSON.pretty_generate(ACAT::AdaptiveOrchestrator.plan(input))
  rescue JSON::ParserError => error
    warn "invalid JSON: #{error.message}"
    exit 2
  rescue ACAT::AdaptiveOrchestrator::ContractError => error
    warn "contract error: #{ACAT::AdaptiveOrchestrator.redact(error.message)}"
    exit 2
  end
end

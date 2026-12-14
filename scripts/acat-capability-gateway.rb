#!/usr/bin/env ruby
# frozen_string_literal: true
require "json"
require "time"
require "digest"

module ACAT
  module CapabilityGateway
    VERSION = "1.0.0"
    ALLOWED_ENVIRONMENTS = %w[development preview test].freeze
    ALLOWED_COSTS = %w[free existing_quota].freeze
    ALLOWED_STATUSES = %w[connected tested].freeze
    module_function

    def build(input)
      raise ArgumentError, "input must be an object" unless input.is_a?(Hash)
      environment = input.fetch("environment")
      raise ArgumentError, "unsupported environment" unless ALLOWED_ENVIRONMENTS.include?(environment)
      now = Time.iso8601(input.fetch("now"))
      max_age = input.fetch("max_evidence_age_seconds", 86_400)
      raise ArgumentError, "invalid evidence age" unless max_age.is_a?(Integer) && max_age.positive?
      providers = input.fetch("providers")
      tasks = input.fetch("tasks")
      raise ArgumentError, "providers/tasks must be arrays" unless providers.is_a?(Array) && tasks.is_a?(Array)
      provider_ids = providers.map { |p| text(p, "provider_id") }
      raise ArgumentError, "duplicate provider_id" unless provider_ids.uniq.length == provider_ids.length
      task_ids = tasks.map { |t| text(t, "task_id") }
      raise ArgumentError, "duplicate task_id" unless task_ids.uniq.length == task_ids.length

      routes = tasks.map do |task|
        task_id = text(task, "task_id")
        capability = text(task, "capability")
        required_scopes = task.fetch("required_scopes", [])
        raise ArgumentError, "required_scopes must be an array" unless required_scopes.is_a?(Array) && required_scopes.all? { |s| s.is_a?(String) && !s.empty? }
        write = task.fetch("write", false)
        raise ArgumentError, "write must be boolean" unless [true, false].include?(write)
        candidates = providers.filter_map do |provider|
          next unless eligible?(provider, capability, required_scopes, write, now, max_age)
          evidence_time = Time.iso8601(provider.fetch("evidence_at"))
          {
            "provider_id" => provider["provider_id"],
            "cost_class" => provider["cost_class"],
            "evidence_age_seconds" => (now - evidence_time).to_i,
            "latency_ms" => provider.fetch("latency_ms", 1_000)
          }
        end
        candidates.sort_by! do |c|
          [c["cost_class"] == "free" ? 0 : 1, c["evidence_age_seconds"], c["latency_ms"], c["provider_id"]]
        end
        approval = task.fetch("approval", false)
        raise ArgumentError, "approval must be boolean" unless [true, false].include?(approval)
        decision = if write
          "approval_required"
        elsif candidates.empty?
          "unavailable"
        elsif approval
          "approval_required"
        else
          "proposed"
        end
        {
          "task_id" => task_id, "capability" => capability,
          "write" => write, "decision" => decision,
          "selected_provider" => decision == "proposed" ? candidates.first["provider_id"] : nil,
          "candidates" => candidates,
          "human_approval_required" => write || approval,
          "execution_status" => "not_executed"
        }
      end

      body = {
        "contract" => "acat.capability_gateway_plan", "version" => VERSION,
        "environment" => environment, "routes" => routes,
        "summary" => {
          "tasks_total" => routes.length,
          "proposed" => routes.count { |r| r["decision"] == "proposed" },
          "approval_required" => routes.count { |r| r["decision"] == "approval_required" },
          "unavailable" => routes.count { |r| r["decision"] == "unavailable" }
        },
        "execution" => {
          "provider_invoked" => false, "network_access" => false,
          "credential_access" => false, "external_write" => false,
          "production_mutation" => false, "paid_fallback" => false
        }
      }
      body["digest"] = Digest::SHA256.hexdigest(canonical_json(body))
      body
    end

    def eligible?(provider, capability, scopes, write, now, max_age)
      return false unless provider.is_a?(Hash)
      return false unless ALLOWED_STATUSES.include?(provider["status"])
      return false unless provider["read_only"] == true && !write
      return false unless ALLOWED_COSTS.include?(provider["cost_class"])
      return false unless provider.fetch("capabilities", []).include?(capability)
      return false unless (scopes - provider.fetch("scopes", [])).empty?
      age = now - Time.iso8601(provider.fetch("evidence_at"))
      return false if age.negative? || age > max_age
      latency = provider.fetch("latency_ms", 1_000)
      latency.is_a?(Numeric) && latency >= 0
    rescue ArgumentError, TypeError, KeyError
      false
    end

    def text(hash, key)
      value = hash[key]
      raise ArgumentError, "#{key} must be non-empty text" unless value.is_a?(String) && !value.strip.empty?
      value
    end

    def canonical_json(value)
      case value
      when Hash
        value.keys.sort.to_h { |k| [k, JSON.parse(canonical_json(value[k]))] }.to_json
      when Array
        value.map { |v| JSON.parse(canonical_json(v)) }.to_json
      else
        JSON.generate(value)
      end
    end
  end
end

if $PROGRAM_NAME == __FILE__
  begin
    puts JSON.generate(ACAT::CapabilityGateway.build(JSON.parse(STDIN.read)))
  rescue StandardError => error
    warn({ "error" => error.class.name, "message" => error.message }.to_json)
    exit 1
  end
end

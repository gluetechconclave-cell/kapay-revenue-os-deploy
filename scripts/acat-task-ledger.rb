#!/usr/bin/env ruby
# frozen_string_literal: true
require "json"
require "time"
require "digest"

module ACAT
  module TaskLedger
    VERSION = "1.0.0"
    STATES = %w[queued claimed retry_wait succeeded failed dead_letter cancelled].freeze
    TRANSITIONS = {
      "queued" => %w[claimed cancelled],
      "claimed" => %w[succeeded failed retry_wait dead_letter cancelled],
      "retry_wait" => %w[queued dead_letter cancelled],
      "succeeded" => [], "failed" => [], "dead_letter" => [], "cancelled" => []
    }.freeze
    module_function

    def plan(input)
      raise ArgumentError, "input must be an object" unless input.is_a?(Hash)
      task = input.fetch("task")
      raise ArgumentError, "task must be an object" unless task.is_a?(Hash)
      %w[task_id idempotency_key correlation_id adapter_id contract_version].each { |k| text(task, k) }
      state = text(task, "state")
      target = text(input, "target_state")
      raise ArgumentError, "unknown task state" unless STATES.include?(state)
      raise ArgumentError, "unknown target state" unless STATES.include?(target)
      allowed = TRANSITIONS.fetch(state)
      raise ArgumentError, "invalid transition #{state} -> #{target}" unless allowed.include?(target)

      now = Time.iso8601(input.fetch("now"))
      attempt = task.fetch("attempt", 1)
      max_attempts = task.fetch("max_attempts", 3)
      raise ArgumentError, "invalid attempt budget" unless attempt.is_a?(Integer) && max_attempts.is_a?(Integer) && attempt.positive? && max_attempts.positive? && attempt <= max_attempts

      adapter = input.fetch("adapter")
      adapter_valid = validate_adapter(adapter, task)
      raise ArgumentError, "adapter contract mismatch" unless adapter_valid

      lease = input["lease"]
      if state == "claimed" && target != "claimed"
        raise ArgumentError, "claimed task requires valid lease" unless valid_lease?(lease, task, now)
      end
      if target == "retry_wait" && attempt >= max_attempts
        raise ArgumentError, "retry budget exhausted; dead_letter required"
      end
      if target == "dead_letter" && input.fetch("dead_letter_reason", "").to_s.strip.empty?
        raise ArgumentError, "dead-letter reason required"
      end

      body = {
        "contract" => "acat.task_ledger_transition", "version" => VERSION,
        "task_id" => task["task_id"], "correlation_id" => task["correlation_id"],
        "idempotency_key" => task["idempotency_key"],
        "transition" => { "from" => state, "to" => target, "allowed" => true },
        "adapter" => { "adapter_id" => adapter["adapter_id"], "contract_version" => adapter["contract_version"], "validated" => true },
        "retry" => { "attempt" => attempt, "max_attempts" => max_attempts, "budget_remaining" => max_attempts - attempt },
        "lease" => { "required" => target == "claimed", "owner" => target == "claimed" ? lease&.fetch("owner", nil) : nil },
        "dead_letter" => { "required" => target == "dead_letter", "replay_requires_approval" => true },
        "ledger" => { "write_required" => true, "write_executed" => false, "append_only_expected" => true },
        "execution" => { "adapter_invoked" => false, "network_access" => false, "credential_access" => false, "external_write" => false, "production_mutation" => false }
      }
      body["digest"] = Digest::SHA256.hexdigest(canonical_json(body))
      body
    end

    def validate_adapter(adapter, task)
      return false unless adapter.is_a?(Hash)
      return false unless adapter["adapter_id"] == task["adapter_id"]
      return false unless adapter["contract_version"] == task["contract_version"]
      return false unless adapter["status"] == "tested" || adapter["status"] == "connected"
      return false unless adapter["enabled"] == true
      return false unless adapter["capabilities"].is_a?(Array) && adapter["capabilities"].include?(task.fetch("capability"))
      return false unless adapter["scopes"].is_a?(Array) && (task.fetch("required_scopes", []) - adapter["scopes"]).empty?
      true
    end

    def valid_lease?(lease, task, now)
      return false unless lease.is_a?(Hash)
      return false unless lease["task_id"] == task["task_id"] && lease["owner"].is_a?(String) && !lease["owner"].empty?
      expiry = Time.iso8601(lease.fetch("expires_at"))
      expiry > now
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
    puts JSON.generate(ACAT::TaskLedger.plan(JSON.parse(STDIN.read)))
  rescue StandardError => error
    warn({ "error" => error.class.name, "message" => error.message }.to_json)
    exit 1
  end
end

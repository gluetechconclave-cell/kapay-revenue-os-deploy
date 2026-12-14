#!/usr/bin/env ruby
# frozen_string_literal: true
require "json"
require "digest"

module ACAT
  module TransactionalOutbox
    VERSION = "1.0.0"
    TASK_STATES = %w[queued claimed succeeded failed retry_wait dead_letter cancelled].freeze
    OUTBOX_STATES = %w[pending dispatched acknowledged retry_wait quarantined].freeze
    module_function

    def transition(input)
      task = object(input, "task")
      %w[task_id idempotency_key correlation_id].each { |k| required_text(task, k) }
      revision = integer(task, "revision", min: 0)
      expected = integer(input, "expected_revision", min: 0)
      raise ArgumentError, "revision_conflict" unless revision == expected
      from = required_text(task, "state")
      to = required_text(input, "target_state")
      raise ArgumentError, "unknown task state" unless TASK_STATES.include?(from) && TASK_STATES.include?(to)
      raise ArgumentError, "invalid task transition" unless allowed_transition?(from, to)
      event = object(input, "event")
      %w[event_id event_type payload_digest].each { |k| required_text(event, k) }
      raise ArgumentError, "invalid payload digest" unless event["payload_digest"].match?(/\A[a-f0-9]{64}\z/)
      raise ArgumentError, "event/task correlation mismatch" unless event["correlation_id"] == task["correlation_id"]
      event_revision = integer(event, "task_revision", min: 0)
      raise ArgumentError, "event revision must equal next task revision" unless event_revision == revision + 1
      result = {
        "contract" => "acat.transactional_outbox_transition", "version" => VERSION,
        "task_id" => task["task_id"], "correlation_id" => task["correlation_id"],
        "idempotency_key" => task["idempotency_key"],
        "compare_and_swap" => { "expected_revision" => expected, "observed_revision" => revision, "next_revision" => revision + 1, "valid" => true },
        "task_transition" => { "from" => from, "to" => to },
        "outbox_event" => { "event_id" => event["event_id"], "event_type" => event["event_type"], "payload_digest" => event["payload_digest"], "task_revision" => event_revision, "state" => "pending" },
        "transaction" => { "task_and_outbox_atomicity_required" => true, "database_transaction_executed" => false, "outbox_write_executed" => false },
        "safety" => { "provider_invoked" => false, "network_access" => false, "credential_access" => false, "external_write" => false, "production_mutation" => false }
      }
      result["digest"] = Digest::SHA256.hexdigest(canonical_json(result))
      result
    end

    def inbox_decision(input)
      key = required_text(input, "event_id")
      digest = required_text(input, "payload_digest")
      raise ArgumentError, "invalid payload digest" unless digest.match?(/\A[a-f0-9]{64}\z/)
      prior = input["prior_payload_digest"]
      decision = if prior.nil?
        "accept_new"
      elsif prior == digest
        "duplicate_noop"
      else
        "quarantine_conflict"
      end
      { "event_id" => key, "decision" => decision, "consumer_invoked" => false,
        "durable_inbox_write_executed" => false }
    end

    def delivery_plan(input)
      event = object(input, "event")
      adapter = object(input, "adapter")
      %w[event_id payload_digest].each { |k| required_text(event, k) }
      raise ArgumentError, "event is not pending" unless event["state"] == "pending"
      raise ArgumentError, "invalid payload digest" unless event["payload_digest"].match?(/\A[a-f0-9]{64}\z/)
      %w[adapter_id contract_version].each { |k| required_text(adapter, k) }
      raise ArgumentError, "adapter not eligible" unless %w[tested connected].include?(adapter["status"]) && adapter["enabled"] == true
      capability = required_text(input, "capability")
      scope = required_text(input, "required_scope")
      raise ArgumentError, "capability missing" unless adapter.fetch("capabilities", []).include?(capability)
      raise ArgumentError, "scope missing" unless adapter.fetch("scopes", []).include?(scope)
      write = input.fetch("operation_class", "read") == "write"
      approved = input.fetch("approval_granted", false) == true
      raise ArgumentError, "write delivery requires explicit approval" if write && !approved
      outcome = input.fetch("prior_delivery_outcome", "not_attempted")
      raise ArgumentError, "ambiguous outcome requires reconciliation" if outcome == "ambiguous"
      raise ArgumentError, "unsupported prior outcome" unless %w[not_attempted confirmed_not_delivered delivered].include?(outcome)
      action = outcome == "delivered" ? "mark_acknowledged_after_evidence" : "prepare_single_delivery"
      {
        "contract" => "acat.federated_delivery_plan", "version" => VERSION,
        "event_id" => event["event_id"], "payload_digest" => event["payload_digest"],
        "adapter" => { "adapter_id" => adapter["adapter_id"], "contract_version" => adapter["contract_version"], "validated" => true },
        "operation_class" => write ? "write" : "read", "approval_granted" => approved,
        "prior_delivery_outcome" => outcome, "action" => action,
        "retry_policy" => { "automatic_retry" => false, "ambiguous_outcome" => "reconcile_before_retry" },
        "execution" => { "provider_invoked" => false, "network_access" => false, "credential_access" => false, "external_write" => false }
      }
    end

    def allowed_transition?(from, to)
      map = {
        "queued" => %w[claimed cancelled], "claimed" => %w[succeeded failed retry_wait dead_letter cancelled],
        "retry_wait" => %w[queued dead_letter cancelled]
      }
      map.fetch(from, []).include?(to)
    end

    def object(input, key)
      value = input[key]
      raise ArgumentError, "#{key} must be an object" unless value.is_a?(Hash)
      value
    end

    def required_text(hash, key)
      value = hash[key]
      raise ArgumentError, "#{key} must be non-empty text" unless value.is_a?(String) && !value.strip.empty?
      value
    end

    def integer(hash, key, min:)
      value = hash[key]
      raise ArgumentError, "#{key} must be an integer >= #{min}" unless value.is_a?(Integer) && value >= min
      value
    end

    def canonical_json(value)
      case value
      when Hash then value.keys.sort.to_h { |k| [k, JSON.parse(canonical_json(value[k]))] }.to_json
      when Array then value.map { |v| JSON.parse(canonical_json(v)) }.to_json
      else JSON.generate(value)
      end
    end
  end
end

if $PROGRAM_NAME == __FILE__
  begin
    input = JSON.parse(STDIN.read)
    puts JSON.generate(ACAT::TransactionalOutbox.transition(input))
  rescue StandardError => error
    warn({ "error" => error.class.name, "message" => error.message }.to_json)
    exit 1
  end
end

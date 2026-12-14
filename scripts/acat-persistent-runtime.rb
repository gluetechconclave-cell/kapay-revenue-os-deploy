#!/usr/bin/env ruby
# frozen_string_literal: true
require "json"
require "time"
require "digest"

module ACAT
  module PersistentRuntime
    VERSION = "1.0.0"
    MAX_LEASE_SECONDS = 900
    MAX_RETRY_DELAY_SECONDS = 3600
    module_function

    def claim(input)
      task = object(input, "task")
      task_id = text(task, "task_id")
      correlation_id = text(task, "correlation_id")
      worker_id = text(input, "worker_id")
      now = timestamp(input, "now")
      ttl = integer(input, "lease_ttl_seconds", min: 1, max: MAX_LEASE_SECONDS)
      prior = input["lease"] || {}
      raise ArgumentError, "lease must be an object" unless prior.is_a?(Hash)
      generation = integer(prior, "generation", min: 0, default: 0)
      expires_at = optional_timestamp(prior["expires_at"])
      raise ArgumentError, "lease is currently held" if expires_at && expires_at > now
      decision = expires_at ? "reclaim" : "claim"
      next_generation = generation + 1
      envelope("lease_claim", decision, {
        "task_id" => task_id, "correlation_id" => correlation_id,
        "worker_id" => worker_id, "fencing_token" => next_generation,
        "previous_generation" => generation,
        "lease_expires_at" => (now + ttl).utc.iso8601
      })
    end

    def authorize_completion(input)
      task_id = text(input, "task_id")
      worker_id = text(input, "worker_id")
      now = timestamp(input, "now")
      lease = object(input, "current_lease")
      lease_owner = text(lease, "owner")
      generation = integer(lease, "generation", min: 1)
      supplied = integer(input, "fencing_token", min: 1)
      expiry = timestamp(lease, "expires_at")
      raise ArgumentError, "stale_fencing_token" unless supplied == generation
      raise ArgumentError, "lease_owner_mismatch" unless worker_id == lease_owner
      raise ArgumentError, "lease_expired" unless expiry > now
      envelope("completion_guard", "authorized_for_commit_check", {
        "task_id" => task_id, "worker_id" => worker_id,
        "fencing_token" => supplied, "current_generation" => generation,
        "lease_valid" => true
      })
    end

    def recover(input)
      task_id = text(input, "task_id")
      outcome = text(input, "outcome")
      attempt = integer(input, "attempt", min: 1)
      max_attempts = integer(input, "max_attempts", min: 1)
      raise ArgumentError, "attempt exceeds max_attempts" if attempt > max_attempts
      delay = integer(input, "retry_delay_seconds", min: 0, max: MAX_RETRY_DELAY_SECONDS, default: 0)
      decision = case outcome
      when "definite_failure"
        attempt < max_attempts ? "schedule_bounded_retry" : "dead_letter"
      when "ambiguous"
        "reconcile_before_retry"
      when "permanent_failure"
        "dead_letter"
      when "lease_expired"
        "reclaim_with_new_fencing_token"
      when "contract_drift"
        "quarantine_and_review"
      when "unauthorized"
        "halt_and_review_permissions"
      else
        "hold_and_collect_evidence"
      end
      envelope("recovery_decision", decision, {
        "task_id" => task_id, "outcome" => outcome,
        "attempt" => attempt, "max_attempts" => max_attempts,
        "retry_delay_seconds" => decision == "schedule_bounded_retry" ? delay : 0,
        "automatic_retry" => decision == "schedule_bounded_retry"
      })
    end

    def envelope(operation, decision, evidence)
      result = {
        "contract" => "acat.persistent_runtime_decision",
        "version" => VERSION,
        "operation" => operation,
        "decision" => decision,
        "evidence" => evidence,
        "safety" => {
          "database_write_executed" => false,
          "queue_write_executed" => false,
          "provider_invoked" => false,
          "network_access" => false,
          "credential_access" => false,
          "production_mutation" => false
        }
      }
      result["digest"] = Digest::SHA256.hexdigest(canonical_json(result))
      result
    end

    def object(hash, key)
      value = hash[key]
      raise ArgumentError, "#{key} must be an object" unless value.is_a?(Hash)
      value
    end

    def text(hash, key)
      value = hash[key]
      raise ArgumentError, "#{key} must be non-empty text" unless value.is_a?(String) && !value.strip.empty?
      value
    end

    def integer(hash, key, min:, max: nil, default: nil)
      value = hash.fetch(key, default)
      valid = value.is_a?(Integer) && value >= min && (max.nil? || value <= max)
      raise ArgumentError, "#{key} is outside its allowed integer range" unless valid
      value
    end

    def timestamp(hash, key)
      value = text(hash, key)
      Time.iso8601(value)
    rescue ArgumentError
      raise ArgumentError, "#{key} must be an ISO-8601 timestamp"
    end

    def optional_timestamp(value)
      return nil if value.nil?
      raise ArgumentError, "expires_at must be text" unless value.is_a?(String)
      Time.iso8601(value)
    rescue ArgumentError
      raise ArgumentError, "expires_at must be an ISO-8601 timestamp"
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
    operation = input.fetch("operation")
    result = case operation
    when "claim" then ACAT::PersistentRuntime.claim(input)
    when "complete" then ACAT::PersistentRuntime.authorize_completion(input)
    when "recover" then ACAT::PersistentRuntime.recover(input)
    else raise ArgumentError, "unsupported operation"
    end
    puts JSON.generate(result)
  rescue StandardError => error
    warn({ "error" => error.class.name, "message" => error.message }.to_json)
    exit 1
  end
end

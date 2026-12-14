#!/usr/bin/env ruby
# frozen_string_literal: true

# Offline contract harness. Uses only Ruby stdlib and synthetic fixtures.
# It never calls providers, reads credentials, or mutates project infrastructure.

require "json"
require "minitest/autorun"

module ACAT
  REQUIRED_EVENT_FIELDS = %w[
    event_id event_type schema_version occurred_at received_at source environment
    correlation_id idempotency_key actor resource_ref sensitivity approval_state
  ].freeze

  class ContractError < StandardError; end

  module EventContract
    module_function

    def validate!(event)
      raise ContractError, "event must be a Hash" unless event.is_a?(Hash)

      missing = REQUIRED_EVENT_FIELDS.reject { |field| event.key?(field) && !event[field].nil? && event[field] != "" }
      raise ContractError, "missing event fields: #{missing.join(", ")}" unless missing.empty?
      raise ContractError, "schema_version must be a positive integer" unless event["schema_version"].is_a?(Integer) && event["schema_version"].positive?
      raise ContractError, "idempotency_key must be a non-empty string" unless event["idempotency_key"].is_a?(String)

      true
    end
  end

  class IdempotencyLedger
    def initialize
      @seen = {}
    end

    # Returns :accepted for the first event and :duplicate for an identical replay.
    # A reused key with a different payload is a hard conflict, never silently accepted.
    def accept!(event)
      EventContract.validate!(event)
      key = [event.fetch("source"), event.fetch("idempotency_key")]
      fingerprint = Digest::SHA256.hexdigest(JSON.generate(event.sort.to_h))
      previous = @seen[key]
      raise ContractError, "idempotency conflict for #{key.join(":")}" if previous && previous != fingerprint
      return :duplicate if previous

      @seen[key] = fingerprint
      :accepted
    end
  end

  module Policy
    module_function

    def authorize!(environment:, capability:, approval_state:, scopes:)
      return true if environment == "preview" && scopes.include?(capability)
      raise ContractError, "production approval required" unless approval_state == "production_approved"
      raise ContractError, "capability scope missing" unless scopes.include?(capability)

      true
    end
  end

  module Retry
    module_function

    TRANSIENT = %w[timeout rate_limited unavailable].freeze

    def allowed?(error_class:, attempt:, max_attempts:)
      return false if attempt >= max_attempts
      TRANSIENT.include?(error_class)
    end
  end

  module Redaction
    module_function

    def normalize(message)
      message.to_s
        .gsub(/(?i)(authorization\s*[:=]\s*bearer\s+)[^\s,;]+/, '\\1[REDACTED]')
        .gsub(/(?i)((?:api[_-]?key|access[_-]?token|secret)\s*[:=]\s*)[^\s,;]+/, '\\1[REDACTED]')
    end
  end
end

require "digest"

class ACATContractHarnessTest < Minitest::Test
  def valid_event
    {
      "event_id" => "evt_demo_001", "event_type" => "affiliate.conversion",
      "schema_version" => 1, "occurred_at" => "2026-12-14T00:00:00Z",
      "received_at" => "2026-12-14T00:00:01Z", "source" => "mock-provider",
      "environment" => "test", "correlation_id" => "corr_demo_001",
      "idempotency_key" => "conversion_demo_001", "actor" => "system",
      "resource_ref" => "demo:conversion:001", "sensitivity" => "financial",
      "approval_state" => "not_required"
    }
  end

  def test_accepts_complete_event_envelope
    assert ACAT::EventContract.validate!(valid_event)
  end

  def test_rejects_event_without_correlation_id
    event = valid_event.reject { |key, _| key == "correlation_id" }
    error = assert_raises(ACAT::ContractError) { ACAT::EventContract.validate!(event) }
    assert_includes error.message, "correlation_id"
  end

  def test_idempotency_accepts_first_and_identical_replay
    ledger = ACAT::IdempotencyLedger.new
    assert_equal :accepted, ledger.accept!(valid_event)
    assert_equal :duplicate, ledger.accept!(valid_event)
  end

  def test_idempotency_rejects_same_key_with_changed_payload
    ledger = ACAT::IdempotencyLedger.new
    ledger.accept!(valid_event)
    changed = valid_event.merge("resource_ref" => "demo:conversion:tampered")
    assert_raises(ACAT::ContractError) { ledger.accept!(changed) }
  end

  def test_preview_requires_capability_scope
    assert ACAT::Policy.authorize!(environment: "preview", capability: "read_metrics",
      approval_state: "not_required", scopes: ["read_metrics"])
    assert_raises(ACAT::ContractError) do
      ACAT::Policy.authorize!(environment: "preview", capability: "write_payout",
        approval_state: "not_required", scopes: ["read_metrics"])
    end
  end

  def test_production_requires_explicit_approval_and_scope
    assert_raises(ACAT::ContractError) do
      ACAT::Policy.authorize!(environment: "production", capability: "publish",
        approval_state: "pending", scopes: ["publish"])
    end
    assert ACAT::Policy.authorize!(environment: "production", capability: "publish",
      approval_state: "production_approved", scopes: ["publish"])
  end

  def test_retry_is_bounded_and_transient_only
    assert ACAT::Retry.allowed?(error_class: "timeout", attempt: 1, max_attempts: 3)
    refute ACAT::Retry.allowed?(error_class: "timeout", attempt: 3, max_attempts: 3)
    refute ACAT::Retry.allowed?(error_class: "invalid_signature", attempt: 1, max_attempts: 3)
  end

  def test_error_normalization_redacts_credentials
    normalized = ACAT::Redaction.normalize("Authorization: Bearer abc123 api_key=xyz789")
    refute_includes normalized, "abc123"
    refute_includes normalized, "xyz789"
    assert_includes normalized, "[REDACTED]"
  end
end

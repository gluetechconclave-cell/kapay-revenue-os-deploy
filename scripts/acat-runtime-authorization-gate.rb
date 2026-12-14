#!/usr/bin/env ruby
# frozen_string_literal: true
require "json"
require "digest"
require "time"

module ACAT
  module RuntimeAuthorizationGate
    module_function

    ACTIONS = %w[observe analyze].freeze
    DATA_RANK = { "public" => 0, "internal" => 1, "confidential" => 2, "restricted" => 3 }.freeze

    def canonical(value)
      case value
      when Hash then value.keys.sort.each_with_object({}) { |k, h| h[k] = canonical(value[k]) }
      when Array then value.map { |v| canonical(v) }
      else value
      end
    end

    def digest(value)
      "sha256:#{Digest::SHA256.hexdigest(JSON.generate(canonical(value)))}"
    end

    def valid_digest?(value)
      value.to_s.match?(/\Asha256:[0-9a-f]{64}\z/)
    end

    def evaluate(input, now: nil)
      reasons = []
      quarantine = []
      now ||= input["evaluation_time"]
      begin
        at = Time.iso8601(now.to_s)
      rescue ArgumentError
        at = nil
        reasons << "invalid_evaluation_time"
      end

      req = input["request"] || {}
      grant = input["grant"] || {}
      rev = input["revocation_snapshot"] || {}
      ledger = Array(input["replay_ledger"])

      reasons << "request_id_missing" if req["request_id"].to_s.empty?
      reasons << "correlation_id_missing" if req["correlation_id"].to_s.empty?
      reasons << "nonce_missing" if req["nonce"].to_s.empty?
      reasons << "actor_identity_missing" if req["actor_id"].to_s.empty?
      reasons << "service_identity_missing" if req["service_id"].to_s.empty?
      reasons << "issuer_or_audience_missing" if req["issuer"].to_s.empty? || req["audience"].to_s.empty?
      reasons << "request_digest_invalid" unless valid_digest?(req["request_digest"])
      reasons << "request_digest_mismatch" if req["request_digest"] && req["request_digest"] != digest(req.reject { |k, _| k == "request_digest" })
      reasons << "unsupported_action_class" unless ACTIONS.include?(req["action_class"])
      reasons << "production_or_wildcard_scope_forbidden" if req["resource"].to_s.match?(/production|prod|live_write|\*/i)
      reasons << "request_cost_unknown" unless req["estimated_cost"].is_a?(Numeric) && req["estimated_cost"] >= 0
      reasons << "human_approval_missing" unless req["human_approved"] == true

      reasons << "grant_missing_or_inactive" unless grant["status"] == "active"
      reasons << "grant_id_missing" if grant["grant_id"].to_s.empty?
      reasons << "grant_actor_mismatch" unless req["actor_id"] == grant["actor_id"]
      reasons << "grant_service_mismatch" unless req["service_id"] == grant["service_id"]
      reasons << "issuer_mismatch" unless req["issuer"] == grant["issuer"]
      reasons << "audience_mismatch" unless req["audience"] == grant["audience"]
      reasons << "capability_mismatch" unless req["capability_id"] == grant["capability_id"]
      reasons << "resource_scope_mismatch" unless req["resource"] == grant["resource_scope"]
      reasons << "action_not_granted" unless Array(grant["actions"]).include?(req["action_class"])
      req_rank = DATA_RANK[req["data_classification"]]
      grant_rank = DATA_RANK[grant["max_data_classification"]]
      reasons << "unknown_data_classification" if req_rank.nil? || grant_rank.nil?
      reasons << "data_classification_exceeds_grant" if req_rank && grant_rank && req_rank > grant_rank
      reasons << "policy_epoch_mismatch" unless req["policy_epoch"] == grant["policy_epoch"]
      reasons << "grant_approval_missing" unless grant["approved"] == true
      reasons << "grant_expiry_missing" if grant["expires_at"].to_s.empty?
      if at && grant["expires_at"]
        begin
          reasons << "grant_expired" if Time.iso8601(grant["expires_at"]) <= at
        rescue ArgumentError
          reasons << "grant_expiry_invalid"
        end
      end
      reasons << "budget_ceiling_missing" unless grant["budget_ceiling"].is_a?(Numeric) && grant["budget_ceiling"] >= 0
      if req["estimated_cost"].is_a?(Numeric) && grant["budget_ceiling"].is_a?(Numeric)
        reasons << "budget_ceiling_exceeded" if req["estimated_cost"] > grant["budget_ceiling"]
      end

      reasons << "revocation_snapshot_incomplete" unless rev["complete"] == true
      reasons << "revocation_snapshot_epoch_mismatch" unless rev["policy_epoch"] == grant["policy_epoch"]
      reasons << "revocation_snapshot_timestamp_missing" if rev["observed_at"].to_s.empty?
      if at && rev["observed_at"]
        begin
          age = at - Time.iso8601(rev["observed_at"])
          max_age = rev["max_age_seconds"]
          reasons << "revocation_snapshot_stale" unless max_age.is_a?(Numeric) && max_age >= 0 && age >= 0 && age <= max_age
        rescue ArgumentError
          reasons << "revocation_snapshot_timestamp_invalid"
        end
      end
      reasons << "grant_revoked" if Array(rev["revoked_grant_ids"]).include?(grant["grant_id"])
      reasons << "actor_revoked" if Array(rev["revoked_actor_ids"]).include?(req["actor_id"])
      reasons << "service_revoked" if Array(rev["revoked_service_ids"]).include?(req["service_id"])

      reasons << "kill_switch_state_unknown" unless [true, false].include?(input["kill_switch_active"])
      reasons << "kill_switch_active" if input["kill_switch_active"] == true

      replayed = ledger.any? { |entry| entry["actor_id"] == req["actor_id"] && entry["service_id"] == req["service_id"] && entry["nonce"] == req["nonce"] }
      quarantine << "request_nonce_replay_detected" if replayed

      decision = if quarantine.any?
        "quarantine"
      elsif reasons.any?
        "deny"
      else
        "allow_shadow"
      end

      report = {
        "schema" => "acat.runtime-authorization-gate-report",
        "version" => 1,
        "decision" => decision,
        "request_id" => req["request_id"],
        "grant_id" => grant["grant_id"],
        "reasons" => reasons.sort,
        "quarantine_reasons" => quarantine.sort,
        "execution" => {
          "request_dispatched" => false,
          "provider_called" => false,
          "database_written" => false,
          "production_mutated" => false,
          "execution_authorized" => false,
          "shadow_review_only" => decision == "allow_shadow"
        },
        "limitations" => [
          "offline_preflight_contract_only",
          "replay_ledger_is_read_only_snapshot_without_concurrency_guarantee",
          "revocation_freshness_depends_on_trusted_snapshot_issuer",
          "digest_integrity_does_not_authenticate_issuer_or_signature",
          "provider_side_enforcement_not_exercised"
        ]
      }
      report["report_digest"] = digest(report)
      report
    end
  end
end

if $PROGRAM_NAME == __FILE__
  path = ARGV[0] || "tests/fixtures/acat-runtime-authorization-valid.json"
  puts JSON.pretty_generate(ACAT::RuntimeAuthorizationGate.evaluate(JSON.parse(File.read(path))))
end

# frozen_string_literal: true
require "json"
require "digest"
require "time"
require_relative "acat-runtime-evidence"
require_relative "acat-trust-continuity"
require_relative "acat-cryptographic-attestation"
require_relative "acat-satellite-adapter-contract"
require_relative "acat-policy-gateway"
require_relative "acat-federated-task-ledger-verifier"
require_relative "acat-resilient-event-planner"

module ACAT
  module FederatedReadinessGate
    CLASSIFICATION = %w[public internal confidential restricted].freeze
    module_function

    def evaluate(input)
      errors = []
      quarantine = []
      return report("hold", ["input must be an object"], []) unless input.is_a?(Hash)
      now = parse_time(input["evaluation_time"])
      return report("hold", ["evaluation_time_invalid"], []) unless now

      request = input["request"]
      manifest = input["adapter_manifest"]
      evidence_input = input["runtime_evidence"]
      trust_input = input["trust_input"]
      attestation_input = input["attestation_input"]
      ledger_events = input["task_ledger_events"]
      event_input = input["event_input"]
      unless [request, manifest, evidence_input, trust_input, attestation_input, event_input].all? { |v| v.is_a?(Hash) } && ledger_events.is_a?(Array)
        return report("hold", ["one or more component inputs have invalid types"], [])
      end

      evidence = begin
        Acat::RuntimeEvidence.normalize(evidence_input, now: now)
      rescue StandardError => e
        errors << "runtime_evidence_invalid:#{e.class}"
        nil
      end
      if evidence
        supplied_digest = evidence_input["evidence_digest"]
        errors << "runtime_evidence_digest_mismatch" unless supplied_digest == evidence["evidence_digest"]
        errors << "runtime_evidence_not_observed" unless evidence["status"] == "observed"
        errors << "runtime_evidence_provider_mismatch" unless evidence["provider"] == request["provider"]
        errors << "runtime_evidence_resource_mismatch" unless evidence["resource_id"] == request["target_resource"]
      end

      trust = begin
        trust_eval_input = trust_input.merge("evaluation_time" => input["evaluation_time"])
        ACAT::TrustContinuity.evaluate(trust_eval_input)
      rescue StandardError => e
        errors << "trust_verification_error:#{e.class}"
        nil
      end
      if trust
        quarantine.concat(trust["quarantine_reasons"] || [])
        errors << "trust_state_not_eligible" unless trust["decision"] == "eligible_for_trust_state_shadow_review"
        errors << "trust_report_has_side_effects" unless safe_flags?(trust["runtime_actions"], %w[provider_calls network_access key_storage database_writes dispatch_performed authority_transferred production_mutations])
      end

      attestation = begin
        signed_input = attestation_input.merge("evaluation_time" => input["evaluation_time"])
        ACAT::CryptographicAttestation.evaluate(signed_input)
      rescue StandardError => e
        errors << "cryptographic_attestation_error:#{e.class}"
        nil
      end
      if attestation
        quarantine.concat(attestation["quarantine_reasons"] || [])
        errors << "cryptographic_attestation_not_eligible" unless attestation["decision"] == "eligible_for_cryptographic_shadow_review"
        errors << "attestation_report_has_side_effects" unless safe_flags?(attestation["runtime_actions"], %w[provider_calls database_writes dispatch_performed skill_promoted authority_transferred production_mutations])
        registry_keys = attestation_input.dig("trust_registry", "keys")
        continuity_keys = trust_input.dig("trust_registry", "payload", "keys")
        errors << "trust_registry_keyset_mismatch" unless registry_keys == continuity_keys
        revoked_a = attestation_input.dig("revocation_snapshot", "revoked_key_ids")
        revoked_b = trust_input.dig("revocation_snapshot", "payload", "revoked_key_ids")
        errors << "revocation_snapshot_mismatch" unless revoked_a == revoked_b
        signed_evidence = attestation_input["evidence"].is_a?(Array) ? attestation_input["evidence"] : []
        errors << "provider_attestation_count_must_be_one" unless signed_evidence.length == 1
        signed = signed_evidence.first || {}
        signed_payload = signed["payload"].is_a?(Hash) ? signed["payload"] : {}
        errors << "signed_evidence_provider_mismatch" unless signed["provider"] == request["provider"]
        errors << "signed_evidence_correlation_mismatch" unless signed["correlation_id"] == ledger_events.last&.fetch("correlation_id", nil)
        errors << "signed_evidence_resource_mismatch" unless signed_payload["resource_id"] == request["target_resource"]
        errors << "signed_evidence_request_mismatch" unless signed_payload["request_id"] == evidence&.fetch("request_id", nil)
        errors << "signed_evidence_digest_binding_mismatch" unless signed_payload["evidence_digest"] == evidence&.fetch("evidence_digest", nil)
      end

      adapter = ACAT::SatelliteAdapterContract.validate(manifest)
      errors << "adapter_manifest_invalid" unless adapter["valid"]
      errors.concat(adapter["errors"].map { |e| "adapter:#{e}" })
      errors << "adapter_provider_mismatch" unless manifest["provider"] == request["provider"]
      errors << "adapter_resource_not_declared" unless Array(manifest["resources"]).include?(request["target_resource"])
      errors << "adapter_capability_not_declared" unless Array(manifest["capabilities"]).include?(request["capability"])
      errors << "adapter_scope_escalation" unless subset?(request["requested_scopes"], manifest["scopes"])
      errors << "adapter_must_be_read_only" unless manifest["read_only"] == true && manifest["side_effects"] == ["none"]
      errors << "adapter_must_remain_disabled" unless manifest["enabled"] == false
      errors << "adapter_cost_mismatch" unless manifest["cost_tier"] == request["cost_tier"]
      errors << "adapter_environment_mismatch" unless Array(manifest["environments"]).include?(request["environment"])
      errors << "data_classification_exceeds_adapter_ceiling" unless classification_allowed?(request["data_classification"], manifest["data_classification_max"])

      ledger = begin
        ACAT::FederatedTaskLedger.verify(ledger_events, now: now)
      rescue StandardError => e
        errors << "task_ledger_verification_error:#{e.class}"
        nil
      end
      if ledger
        quarantine.concat(ledger["errors"].grep(/digest mismatch|identity drift|idempotency collision|duplicate event_id/))
        errors << "task_ledger_invalid" unless ledger["valid"]
        errors << "task_ledger_must_end_planned" unless ledger["final_state"] == "planned"
        last = ledger_events.last || {}
        errors << "task_ledger_task_mismatch" unless last["task_id"] == request["task_id"] && last["task_digest"] == request["task_digest"]
        errors << "task_ledger_correlation_mismatch" unless last["correlation_id"] == event_input.dig("event", "correlation_id")
      end

      event = event_input["event"]
      event_plan = begin
        ACAT::ResilientEventPlanner.plan(event, now: now, previous_sequences: event_input["previous_sequences"] || {})
      rescue StandardError => e
        errors << "event_plan_error:#{e.class}"
        nil
      end
      if event_plan
        errors << "event_plan_invalid" unless event_plan["valid"]
        errors << "event_plan_not_first_delivery" unless event_plan.dig("plan", "decision") == "dispatch_candidate"
        errors << "event_plan_automatic_replay_forbidden" unless event_plan.dig("plan", "automatic_replay") == false
        errors << "event_task_mismatch" unless event["task_id"] == request["task_id"]
        errors << "event_correlation_mismatch" unless event["correlation_id"] == ledger_events.last&.fetch("correlation_id", nil)
        errors << "event_operation_mismatch" unless event["operation"] == request["operation"]
        errors << "event_idempotency_mismatch" unless event["idempotency_key"] == ledger_events.last&.fetch("idempotency_key", nil)
      end

      policy = if evidence
        policy_input = request.merge("evidence" => {
          "status" => evidence["status"],
          "observed_at" => evidence["observed_at"],
          "digest" => evidence["evidence_digest"]
        })
        begin
          ACAT::PolicyGateway.evaluate(policy_input, now: now)
        rescue StandardError => e
          errors << "policy_evaluation_error:#{e.class}"
          nil
        end
      else
        errors << "policy_evidence_unavailable"
        nil
      end
      if policy
        errors << "policy_not_read_only_candidate" unless policy["status"] == "allow_read_only_candidate"
        errors << "policy_authority_must_remain_ungranted" unless policy["authority_granted"] == false
        errors << "policy_report_has_side_effects" unless policy["execution"] == "not_executed" && policy["provider_mutations"] == false
      end

      errors << "operation_must_be_read" unless request["operation"] == "read"
      errors << "production_environment_not_admitted" if request["environment"] == "production"
      errors << "paid_or_unknown_cost_not_admitted" unless %w[free existing_quota].include?(request["cost_tier"])
      errors << "side_effects_not_empty" unless request["side_effects"] == ["none"]
      errors << "restricted_data_not_admitted" unless %w[public internal confidential].include?(request["data_classification"])

      status = if quarantine.any?
        "quarantine"
      elsif policy && policy["status"] == "deny"
        "deny"
      elsif errors.empty?
        "candidate_for_human_review"
      else
        "hold"
      end
      report(status, errors, quarantine, {
        "provider" => request["provider"],
        "target_resource" => request["target_resource"],
        "capability" => request["capability"],
        "environment" => request["environment"],
        "operation" => request["operation"],
        "evidence_digest" => evidence && evidence["evidence_digest"],
        "adapter_manifest_digest" => adapter["manifest_digest"],
        "trust_report_digest" => trust && trust["report_digest"],
        "cryptographic_attestation_digest" => attestation && attestation["report_digest"],
        "cryptographic_attestation_decision" => attestation && attestation["decision"],
        "task_ledger_valid" => ledger && ledger["valid"],
        "event_plan_decision" => event_plan && event_plan.dig("plan", "decision"),
        "policy_status" => policy && policy["status"]
      })
    end

    def safe_flags?(flags, keys)
      flags.is_a?(Hash) && keys.all? { |key| flags[key] == false }
    end

    def subset?(requested, allowed)
      requested.is_a?(Array) && allowed.is_a?(Array) && (requested - allowed).empty?
    end

    def classification_allowed?(requested, ceiling)
      CLASSIFICATION.index(requested).is_a?(Integer) && CLASSIFICATION.index(ceiling).is_a?(Integer) &&
        CLASSIFICATION.index(requested) <= CLASSIFICATION.index(ceiling)
    end

    def parse_time(value)
      Time.iso8601(value.to_s).utc
    rescue ArgumentError, TypeError
      nil
    end

    def report(status, errors, quarantine, bindings = nil)
      payload = {
        "schema_version" => "1.0",
        "status" => status,
        "errors" => errors.uniq.sort,
        "quarantine_reasons" => quarantine.uniq.sort,
        "authority_granted" => false,
        "execution" => "not_executed",
        "provider_mutations" => false,
        "production_approved" => false
      }
      payload["bindings"] = bindings if bindings
      payload["report_digest"] = Digest::SHA256.hexdigest(JSON.generate(canonical(payload)))
      payload
    end

    def canonical(value)
      case value
      when Hash then value.keys.sort.to_h { |key| [key, canonical(value[key])] }
      when Array then value.map { |item| canonical(item) }
      else value
      end
    end
  end
end

if $PROGRAM_NAME == __FILE__
  begin
    input = JSON.parse(STDIN.read)
    result = ACAT::FederatedReadinessGate.evaluate(input)
    puts JSON.pretty_generate(result)
    exit(%w[candidate_for_human_review deny].include?(result["status"]) ? 0 : 1)
  rescue StandardError => e
    warn "invalid input: #{e.class}"
    exit 2
  end
end

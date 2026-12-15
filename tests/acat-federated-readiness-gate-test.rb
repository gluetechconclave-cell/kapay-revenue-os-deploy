# frozen_string_literal: true
require "minitest/autorun"
require "json"
require "base64"
require "openssl"
require "time"
require_relative "../scripts/acat-federated-readiness-gate"

class ACATFederatedReadinessGateTest < Minitest::Test
  NOW = "2026-12-15T04:00:00Z"

  def setup
    @root_key = OpenSSL::PKey.generate_key("ED25519")
    @provider_key = OpenSSL::PKey.generate_key("ED25519")
  end

  def base_input
    target = "repo:gluetechconclave-cell/kapay-revenue-os-deploy"
    evidence = {
      "provider" => "github", "resource_type" => "repository", "resource_id" => target,
      "request_id" => "request-0001", "observed_at" => NOW,
      "expires_at" => "2026-12-15T05:00:00Z", "status" => "observed",
      "facts" => {"branch" => "feature/test", "visibility" => "private"}
    }
    normalized = Acat::RuntimeEvidence.normalize(evidence, now: Time.iso8601(NOW))
    evidence["evidence_digest"] = normalized["evidence_digest"]

    manifest = {
      "schema_version" => "1.0", "adapter_id" => "github-read-adapter", "contract_version" => "1.0.0",
      "provider" => "github", "resources" => [target], "capabilities" => ["repository.read"],
      "scopes" => ["repo:read"], "read_only" => true, "side_effects" => ["none"],
      "data_classification_max" => "internal", "cost_tier" => "existing_quota",
      "timeout_ms" => 5000, "max_retries" => 1, "idempotency" => "provider_supported",
      "evidence_max_age_seconds" => 3600, "credential_refs" => ["github-app-installation"],
      "environments" => ["preview"], "enabled" => false
    }

    request = {
      "task_id" => "task-0000001", "task_digest" => "b" * 64, "provider" => "github",
      "capability" => "repository.read", "operation" => "read", "target_resource" => target,
      "environment" => "preview", "data_classification" => "internal",
      "requested_scopes" => ["repo:read"], "cost_tier" => "existing_quota", "side_effects" => ["none"]
    }

    ledger = ledger_events(request)
    event = {
      "schema_version" => "1.0", "event_id" => "event-0000001", "task_id" => request["task_id"],
      "correlation_id" => ledger.last["correlation_id"], "partition_key" => target, "sequence" => 1,
      "event_type" => "repository.read.requested", "occurred_at" => NOW,
      "expires_at" => "2026-12-15T04:59:00Z", "idempotency_key" => ledger.last["idempotency_key"],
      "payload_digest" => "c" * 64, "operation" => "read", "idempotency" => "provider_supported",
      "delivery" => {"semantics" => "at_least_once", "max_attempts" => 3,
                     "base_delay_ms" => 1000, "max_delay_ms" => 8000, "jitter_percent" => 20},
      "attempts" => []
    }

    {
      "schema_version" => "1.0", "evaluation_time" => NOW, "request" => request,
      "adapter_manifest" => manifest, "runtime_evidence" => evidence,
      "trust_input" => trust_input, "attestation_input" => attestation_input(evidence, ledger.last["correlation_id"]),
      "task_ledger_events" => ledger,
      "event_input" => {"event" => event, "previous_sequences" => {}}
    }
  end

  def ledger_events(request)
    state = nil
    previous = nil
    %w[received validated planned].each_with_index.map do |event_type, index|
      event = {
        "task_id" => request["task_id"], "correlation_id" => "corr-0000001",
        "idempotency_key" => "idem-0000001", "task_digest" => request["task_digest"],
        "event_id" => "ledger-event-#{index + 1}", "sequence" => index + 1,
        "event_type" => event_type, "occurred_at" => NOW,
        "actor_class" => %w[requester validator planner][index],
        "previous_event_digest" => previous, "evidence_ref" => "evidence://#{index + 1}"
      }
      event["event_digest"] = ACAT::FederatedTaskLedger.digest(event)
      previous = event["event_digest"]
      state = event_type
      event
    end
  end

  def signed_document(payload)
    signature = @root_key.sign(nil, ACAT::TrustContinuity.canonical_json(payload))
    {"payload" => payload, "signature" => {
      "key_id" => "root-1", "algorithm" => "Ed25519",
      "value" => Base64.strict_encode64(signature)
    }}
  end

  def provider_key_entry
    {
      "key_id" => "provider-key-1", "provider" => "github", "issuer" => "github-observer",
      "algorithm" => "Ed25519", "public_key_pem" => @provider_key.public_to_pem,
      "valid_from" => "2026-01-01T00:00:00Z", "valid_until" => "2027-01-01T00:00:00Z"
    }
  end

  def attestation_input(runtime_evidence, correlation_id)
    registry = {
      "issued_at" => NOW, "expires_at" => "2026-12-16T04:00:00Z",
      "keys" => [provider_key_entry]
    }
    revocations = {
      "observed_at" => NOW, "expires_at" => "2026-12-15T05:00:00Z",
      "revoked_key_ids" => []
    }
    payload = {
      "resource_id" => runtime_evidence["resource_id"],
      "request_id" => runtime_evidence["request_id"],
      "evidence_digest" => runtime_evidence["evidence_digest"]
    }
    signed = {
      "evidence_id" => "signed-evidence-0001", "provider" => "github",
      "issuer" => "github-observer", "correlation_id" => correlation_id,
      "observed_at" => NOW, "expires_at" => "2026-12-15T05:00:00Z",
      "payload" => payload,
      "payload_digest" => ACAT::CryptographicAttestation.sha256(ACAT::CryptographicAttestation.canonical_json(payload))
    }
    signature = @provider_key.sign(nil, ACAT::CryptographicAttestation.canonical_json(signed))
    signed["signature"] = {
      "key_id" => "provider-key-1", "algorithm" => "Ed25519",
      "value" => Base64.strict_encode64(signature)
    }
    {
      "trust_registry" => registry,
      "expected_trust_registry_digest" => ACAT::CryptographicAttestation.sha256(ACAT::CryptographicAttestation.canonical_json(registry)),
      "revocation_snapshot" => revocations,
      "policy" => {
        "max_revocation_age_seconds" => 3600, "max_evidence_age_seconds" => 86_400,
        "minimum_independent_providers" => 1, "allowed_providers" => ["github"]
      },
      "evidence" => [signed]
    }
  end

  def trust_input
    registry = {
      "schema" => "acat.trust-registry", "version" => 1, "issuer" => "acat-root",
      "epoch" => 1, "issued_at" => NOW, "expires_at" => "2026-12-16T04:00:00Z",
      "keys" => [provider_key_entry]
    }
    revocations = {
      "schema" => "acat.revocation-snapshot", "version" => 1, "issuer" => "acat-root",
      "epoch" => 1, "issued_at" => NOW, "expires_at" => "2026-12-16T04:00:00Z",
      "revoked_key_ids" => []
    }
    {
      "evaluation_time" => NOW,
      "trusted_root_keys" => [{
        "key_id" => "root-1", "algorithm" => "Ed25519", "public_key_pem" => @root_key.public_to_pem,
        "valid_from" => "2026-01-01T00:00:00Z", "valid_until" => "2027-01-01T00:00:00Z"
      }],
      "minimum_epochs" => {"trust_registry" => 1, "revocation_snapshot" => 1},
      "policy" => {"max_age_seconds" => 86_400},
      "trust_registry" => signed_document(registry),
      "revocation_snapshot" => signed_document(revocations)
    }
  end

  def evaluate(input = base_input)
    ACAT::FederatedReadinessGate.evaluate(input)
  end

  def test_valid_composition_is_only_human_review_candidate
    result = evaluate
    assert_equal "candidate_for_human_review", result["status"], result["errors"].inspect
    assert_equal false, result["authority_granted"]
    assert_equal "not_executed", result["execution"]
    assert_equal false, result["production_approved"]
  end

  def test_runtime_evidence_digest_tampering_is_held
    input = base_input
    input["runtime_evidence"]["evidence_digest"] = "0" * 64
    assert_equal "hold", evaluate(input)["status"]
  end

  def test_expired_runtime_evidence_is_held
    input = base_input
    input["runtime_evidence"]["expires_at"] = "2026-12-15T03:59:00Z"
    assert_equal "hold", evaluate(input)["status"]
  end

  def test_provider_mismatch_is_held
    input = base_input
    input["request"]["provider"] = "cloudflare"
    assert_equal "hold", evaluate(input)["status"]
  end

  def test_tampered_trust_signature_is_quarantined
    input = base_input
    input["trust_input"]["trust_registry"]["payload"]["issuer"] = "attacker"
    assert_equal "quarantine", evaluate(input)["status"]
  end

  def test_tampered_provider_signature_is_quarantined
    input = base_input
    input["attestation_input"]["evidence"][0]["signature"]["value"] = Base64.strict_encode64("invalid")
    assert_equal "quarantine", evaluate(input)["status"]
  end

  def test_trust_keyset_mismatch_is_held
    input = base_input
    payload = input["trust_input"]["trust_registry"]["payload"].dup
    payload["keys"] = [provider_key_entry.merge("provider" => "cloudflare")]
    input["trust_input"]["trust_registry"] = signed_document(payload)
    assert_equal "hold", evaluate(input)["status"]
  end

  def test_stale_trust_documents_are_held
    input = base_input
    payload = input["trust_input"]["trust_registry"]["payload"].merge("issued_at" => "2026-12-01T00:00:00Z")
    input["trust_input"]["trust_registry"] = signed_document(payload)
    assert_equal "hold", evaluate(input)["status"]
  end

  def test_task_ledger_digest_tampering_is_quarantined
    input = base_input
    input["task_ledger_events"][1]["event_digest"] = "0" * 64
    assert_equal "quarantine", evaluate(input)["status"]
  end

  def test_event_retry_candidate_is_not_admitted
    input = base_input
    input["event_input"]["event"]["attempts"] = [{
      "attempt" => 1, "outcome" => "transient_failure", "occurred_at" => NOW
    }]
    assert_equal "hold", evaluate(input)["status"]
  end

  def test_production_environment_is_not_admitted
    input = base_input
    input["request"]["environment"] = "production"
    assert_equal "hold", evaluate(input)["status"]
  end

  def test_write_operation_is_not_admitted
    input = base_input
    input["request"]["operation"] = "write"
    input["event_input"]["event"]["operation"] = "write"
    assert_equal "hold", evaluate(input)["status"]
  end

  def test_scope_escalation_is_held
    input = base_input
    input["request"]["requested_scopes"] = ["repo:admin"]
    assert_equal "hold", evaluate(input)["status"]
  end

  def test_paid_cost_is_not_admitted
    input = base_input
    input["request"]["cost_tier"] = "paid"
    input["adapter_manifest"]["cost_tier"] = "paid"
    assert_equal "deny", evaluate(input)["status"]
  end

  def test_enabled_adapter_is_not_admitted
    input = base_input
    input["adapter_manifest"]["enabled"] = true
    assert_equal "hold", evaluate(input)["status"]
  end

  def test_invalid_ledger_chain_is_held
    input = base_input
    input["task_ledger_events"].pop
    assert_equal "hold", evaluate(input)["status"]
  end

  def test_event_task_identity_mismatch_is_held
    input = base_input
    input["event_input"]["event"]["task_id"] = "task-other-0001"
    assert_equal "hold", evaluate(input)["status"]
  end
end

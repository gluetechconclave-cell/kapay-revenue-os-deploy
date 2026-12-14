# frozen_string_literal: true
require "minitest/autorun"
require "digest"
require_relative "../scripts/acat-build-attestation"

class ACATBuildAttestationTest < Minitest::Test
  def input
    {
      "source" => {"repository" => "gluetechconclave-cell/kapay-revenue-os-deploy", "commit" => "a" * 40},
      "workflow" => {"path" => ".github/workflows/build.yml", "run_id" => 123, "run_attempt" => 1},
      "build" => {"runner_image" => "ubuntu-24.04", "command_sha256" => Digest::SHA256.hexdigest("npm ci && npm run build"), "dependency_lock_sha256" => Digest::SHA256.hexdigest("lock"), "output_directory" => "react-app/dist"},
      "artifact" => {"source_commit" => "a" * 40, "manifest_sha256" => Digest::SHA256.hexdigest("artifact")}
    }
  end

  def test_attestation_is_deterministic_and_valid
    a = ACAT::BuildAttestation.attest(input)
    b = ACAT::BuildAttestation.attest(input)
    assert_equal a, b
    assert ACAT::BuildAttestation.validate(a)
  end

  def test_rejects_short_source_sha
    data = input
    data["source"]["commit"] = "main"
    assert_raises(ArgumentError) { ACAT::BuildAttestation.attest(data) }
  end

  def test_rejects_unsafe_workflow_path
    data = input
    data["workflow"]["path"] = "../secrets.yml"
    assert_raises(ArgumentError) { ACAT::BuildAttestation.attest(data) }
  end

  def test_rejects_unsafe_output_path
    data = input
    data["build"]["output_directory"] = "/tmp/dist"
    assert_raises(ArgumentError) { ACAT::BuildAttestation.attest(data) }
  end

  def test_rejects_source_artifact_commit_mismatch
    data = input
    data["artifact"]["source_commit"] = "b" * 40
    assert_raises(ArgumentError) { ACAT::BuildAttestation.attest(data) }
  end

  def test_rejects_invalid_digest
    data = input
    data["artifact"]["manifest_sha256"] = "not-a-digest"
    assert_raises(ArgumentError) { ACAT::BuildAttestation.attest(data) }
  end

  def test_tampered_attestation_is_rejected
    a = ACAT::BuildAttestation.attest(input)
    a["build"]["runner_image"] = "untrusted"
    assert_raises(ArgumentError) { ACAT::BuildAttestation.validate(a) }
  end

  def test_matching_preview_evidence_reconciles_without_release_authority
    a = ACAT::BuildAttestation.attest(input)
    d = {"source_commit" => "a" * 40, "artifact_manifest_sha256" => Digest::SHA256.hexdigest("artifact"), "environment" => "preview", "status" => "success"}
    result = ACAT::BuildAttestation.reconcile(attestation: a, deployment: d)
    assert_equal "reconciled_preview", result["status"]
    refute result["release_eligible"]
    refute result["production_authorized"]
  end

  def test_commit_or_digest_drift_blocks_reconciliation
    a = ACAT::BuildAttestation.attest(input)
    d = {"source_commit" => "b" * 40, "artifact_manifest_sha256" => "0" * 64, "environment" => "preview", "status" => "success"}
    result = ACAT::BuildAttestation.reconcile(attestation: a, deployment: d)
    assert_equal "evidence_mismatch", result["status"]
    refute result["release_eligible"]
  end

  def test_production_evidence_never_auto_authorizes_release
    a = ACAT::BuildAttestation.attest(input)
    d = {"source_commit" => "a" * 40, "artifact_manifest_sha256" => Digest::SHA256.hexdigest("artifact"), "environment" => "production", "status" => "success"}
    result = ACAT::BuildAttestation.reconcile(attestation: a, deployment: d)
    assert_equal "evidence_mismatch", result["status"]
    refute result["production_authorized"]
  end
end

# frozen_string_literal: true

require "minitest/autorun"
require "json"
require_relative "../scripts/acat-evidence-drift"

class ACATEvidenceDriftTest < Minitest::Test
  def snapshot(id, observed, integrations)
    { "snapshot_id" => id, "observed_at" => observed, "integrations" => integrations }
  end

  def integration(id, overrides = {})
    { "id" => id, "provider" => "GitHub", "status" => "connected",
      "contract_version" => "v1", "scopes" => ["repo:read"],
      "capabilities" => ["repository.read"], "read_only" => true,
      "cost_class" => "free", "evidence_at" => "2026-12-14T00:00:00Z",
      "fingerprint" => "abc123" }.merge(overrides)
  end

  def input(previous, current, dependencies = [])
    { "freshness_hours" => 24, "previous" => previous, "current" => current,
      "dependencies" => dependencies }
  end

  def test_detects_contract_and_scope_drift_with_blast_radius
    old = snapshot("s1", "2026-12-14T01:00:00Z", [integration("github"), integration("cloudflare")])
    newer = snapshot("s2", "2026-12-14T02:00:00Z",
                     [integration("github", "contract_version" => "v2", "scopes" => ["repo:read", "workflow:write"], "fingerprint" => "def456"), integration("cloudflare")])
    report = ACATEvidenceDrift.analyze(input(old, newer, [{ "from" => "github", "to" => "cloudflare" }]))
    codes = report["findings"].map { |f| f["code"] }
    assert_includes codes, "contract_drift"
    assert_includes codes, "scope_added"
    assert_equal ["cloudflare"], report["findings"].find { |f| f["code"] == "contract_drift" }["blast_radius"]
  end

  def test_flags_stale_evidence
    old = snapshot("s1", "2026-12-14T00:00:00Z", [integration("github")])
    newer = snapshot("s2", "2026-12-16T00:00:00Z", [integration("github", "evidence_at" => "2026-12-14T00:00:00Z")])
    report = ACATEvidenceDrift.analyze(input(old, newer))
    assert_includes report["findings"].map { |f| f["code"] }, "stale_evidence"
  end

  def test_flags_paid_transition_and_loss_of_read_only
    old = snapshot("s1", "2026-12-14T01:00:00Z", [integration("x")])
    newer = snapshot("s2", "2026-12-14T02:00:00Z", [integration("x", "cost_class" => "paid", "read_only" => false)])
    report = ACATEvidenceDrift.analyze(input(old, newer))
    critical = report["findings"].select { |f| f["severity"] == "critical" }.map { |f| f["code"] }
    assert_includes critical, "cost_class_changed"
    assert_includes critical, "read_only_boundary_changed"
  end

  def test_detects_removed_and_added_integrations
    old = snapshot("s1", "2026-12-14T01:00:00Z", [integration("gone")])
    newer = snapshot("s2", "2026-12-14T02:00:00Z", [integration("new")])
    codes = ACATEvidenceDrift.analyze(input(old, newer))["findings"].map { |f| f["code"] }
    assert_includes codes, "integration_removed"
    assert_includes codes, "integration_added"
  end

  def test_rejects_unknown_fields_that_could_carry_secrets
    old = snapshot("s1", "2026-12-14T01:00:00Z", [integration("x", "api_key" => "secret")])
    newer = snapshot("s2", "2026-12-14T02:00:00Z", [integration("x")])
    assert_raises(ArgumentError) { ACATEvidenceDrift.analyze(input(old, newer)) }
  end

  def test_rejects_duplicate_ids
    dup = [integration("x"), integration("x")]
    old = snapshot("s1", "2026-12-14T01:00:00Z", dup)
    newer = snapshot("s2", "2026-12-14T02:00:00Z", [integration("x")])
    assert_raises(ArgumentError) { ACATEvidenceDrift.analyze(input(old, newer)) }
  end

  def test_rejects_future_evidence
    old = snapshot("s1", "2026-12-14T01:00:00Z", [integration("x")])
    newer = snapshot("s2", "2026-12-14T02:00:00Z", [integration("x", "evidence_at" => "2026-12-14T03:00:00Z")])
    assert_raises(ArgumentError) { ACATEvidenceDrift.analyze(input(old, newer)) }
  end

  def test_rejects_unknown_dependency_nodes
    old = snapshot("s1", "2026-12-14T01:00:00Z", [integration("x")])
    newer = snapshot("s2", "2026-12-14T02:00:00Z", [integration("x")])
    assert_raises(ArgumentError) { ACATEvidenceDrift.analyze(input(old, newer, [{ "from" => "x", "to" => "missing" }])) }
  end

  def test_digest_is_deterministic
    old = snapshot("s1", "2026-12-14T01:00:00Z", [integration("x")])
    newer = snapshot("s2", "2026-12-14T02:00:00Z", [integration("x")])
    one = ACATEvidenceDrift.analyze(input(old, newer))
    two = ACATEvidenceDrift.analyze(input(old, newer))
    assert_equal one["input_digest"], two["input_digest"]
  end

  def test_report_never_claims_execution
    old = snapshot("s1", "2026-12-14T01:00:00Z", [integration("x")])
    newer = snapshot("s2", "2026-12-14T02:00:00Z", [integration("x")])
    execution = ACATEvidenceDrift.analyze(input(old, newer))["execution"]
    assert_equal false, execution["network_access"]
    assert_equal false, execution["credential_access"]
    assert_equal false, execution["provider_actions"]
    assert_equal false, execution["production_mutations"]
  end
end

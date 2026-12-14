# frozen_string_literal: true
require "minitest/autorun"
require_relative "../scripts/acat-federation-evidence-reconciliation"

class ACATFederationEvidenceReconciliationTest < Minitest::Test
  SOURCES = %w[task_ledger transactional_outbox runtime_recovery cross_satellite_evaluation].freeze

  def observation(source, overrides = {})
    {"source"=>source,"task_id"=>"task-1","correlation_id"=>"corr-1","revision"=>7,
     "state"=>"succeeded","evidence_digest"=>"a"*64,"verified"=>true}.merge(overrides)
  end

  def input
    {"reconciliation_id"=>"recon-1","required_sources"=>SOURCES,
     "observations"=>SOURCES.map { |s| observation(s) }}
  end

  def test_coherent_evidence_is_derived_not_authoritative
    result = ACAT::FederationEvidenceReconciliation.reconcile(input)
    assert_equal "coherent", result["decision"]
    assert_equal true, result.dig("authority","derived_view_only")
    assert_equal false, result.dig("authority","automatic_repair")
  end

  def test_missing_source_holds
    data = input
    data["observations"].pop
    result = ACAT::FederationEvidenceReconciliation.reconcile(data)
    assert_equal "hold", result["decision"]
    assert_equal ["cross_satellite_evaluation"], result["missing_sources"]
  end

  def test_unverified_evidence_holds
    data = input
    data["observations"][0]["verified"] = false
    assert_equal "hold", ACAT::FederationEvidenceReconciliation.reconcile(data)["decision"]
  end

  def test_duplicate_source_is_rejected
    data = input
    data["observations"] << observation("task_ledger")
    assert_raises(ArgumentError) { ACAT::FederationEvidenceReconciliation.reconcile(data) }
  end

  def test_task_identity_conflict_quarantines
    data = input
    data["observations"][1]["task_id"] = "task-other"
    assert_equal "quarantine", ACAT::FederationEvidenceReconciliation.reconcile(data)["decision"]
  end

  def test_revision_conflict_quarantines
    data = input
    data["observations"][1]["revision"] = 8
    assert_equal "quarantine", ACAT::FederationEvidenceReconciliation.reconcile(data)["decision"]
  end

  def test_state_conflict_quarantines
    data = input
    data["observations"][1]["state"] = "failed"
    assert_equal "quarantine", ACAT::FederationEvidenceReconciliation.reconcile(data)["decision"]
  end

  def test_invalid_digest_is_rejected
    data = input
    data["observations"][0]["evidence_digest"] = "not-a-digest"
    assert_raises(ArgumentError) { ACAT::FederationEvidenceReconciliation.reconcile(data) }
  end

  def test_digest_is_deterministic
    a = ACAT::FederationEvidenceReconciliation.reconcile(input)
    b = ACAT::FederationEvidenceReconciliation.reconcile(input)
    assert_equal a["report_digest"], b["report_digest"]
  end

  def test_no_external_side_effects
    result = ACAT::FederationEvidenceReconciliation.reconcile(input)
    assert_equal false, result.dig("execution_boundary","network")
    assert_equal false, result.dig("execution_boundary","provider_calls")
    assert_equal false, result.dig("execution_boundary","database_writes")
    assert_equal false, result.dig("execution_boundary","production_mutations")
  end
end

# frozen_string_literal: true
require "minitest/autorun"
require "json"
require_relative "../scripts/acat-federated-runtime-coordination"

class ACATFederatedRuntimeCoordinationTest < Minitest::Test
  E=ACATFederatedRuntimeCoordination
  def fixture
    JSON.parse(File.read(File.expand_path("fixtures/acat-federated-runtime-coordination-valid.json",__dir__)))
  end
  def test_valid_contract_is_review_eligible
    r=E.evaluate(fixture)
    assert_equal "runtime_coordination_contract_coherent_for_human_review",r["decision"]
    assert_equal 5,r["declared_ready_count"]
    assert_match(/\Asha256:[0-9a-f]{64}\z/,r["report_digest"])
  end
  def test_missing_adapter_holds
    x=fixture; x["adapters"].pop
    assert_equal "hold",E.evaluate(x)["decision"]
  end
  def test_unavailable_adapter_holds
    x=fixture; x["adapters"][0]["state"]="unavailable"
    assert_equal "hold",E.evaluate(x)["decision"]
  end
  def test_stale_evidence_holds
    x=fixture; x["adapters"][0]["evidence_age_seconds"]=4000
    assert_equal "hold",E.evaluate(x)["decision"]
  end
  def test_unknown_safety_property_holds
    x=fixture; x["adapters"][0].delete("independent_kill_switch")
    assert_equal "hold",E.evaluate(x)["decision"]
  end
  def test_missing_ttl_holds_without_crashing
    x=fixture; x["adapters"][0].delete("evidence_ttl_seconds")
    assert_equal "hold",E.evaluate(x)["decision"]
  end
  def test_missing_evidence_age_holds
    x=fixture; x["adapters"][0].delete("evidence_age_seconds")
    assert_equal "hold",E.evaluate(x)["decision"]
  end
  def test_negative_evidence_age_quarantines
    x=fixture; x["adapters"][0]["evidence_age_seconds"]=-1
    assert_equal "quarantine",E.evaluate(x)["decision"]
  end
  def test_wildcard_scope_quarantines
    x=fixture; x["adapters"][0]["scopes"]=["*"]
    assert_equal "quarantine",E.evaluate(x)["decision"]
  end
  def test_duplicate_adapter_quarantines
    x=fixture; x["adapters"][1]["adapter_id"]=x["adapters"][0]["adapter_id"]
    assert_equal "quarantine",E.evaluate(x)["decision"]
  end
  def test_bad_digest_quarantines
    x=fixture; x["adapters"][0]["schema_digest"]="sha256:bad"
    assert_equal "quarantine",E.evaluate(x)["decision"]
  end
  def test_classification_escalation_quarantines
    x=fixture; x["adapters"][0]["classification_ceiling"]="top-secret"
    assert_equal "quarantine",E.evaluate(x)["decision"]
  end
  def test_authority_never_granted
    E.evaluate(fixture)["authority"].each { |k,v| assert_equal(k=="human_review_required",v) }
  end
  def test_deterministic_report
    assert_equal E.evaluate(fixture)["report_digest"],E.evaluate(fixture)["report_digest"]
  end
end

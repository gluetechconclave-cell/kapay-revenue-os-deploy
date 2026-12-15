# frozen_string_literal: true
require "minitest/autorun"
require "json"
require_relative "../scripts/acat-federated-intelligence-observatory"

class ACATFederatedIntelligenceObservatoryTest < Minitest::Test
  E = ACATFederatedIntelligenceObservatory
  def fixture
    JSON.parse(File.read(File.expand_path("fixtures/acat-federated-intelligence-observatory-valid.json", __dir__)))
  end
  def test_valid_snapshot_is_coherent
    r=E.evaluate(fixture)
    assert_equal "observatory_snapshot_coherent_for_human_review",r["decision"]
    assert_equal 8,r["healthy_satellite_count"]
    assert_match(/\Asha256:[0-9a-f]{64}\z/,r["report_digest"])
  end
  def test_missing_satellite_holds
    x=fixture; x["satellites"].pop
    assert_equal "hold",E.evaluate(x)["decision"]
  end
  def test_degraded_satellite_holds
    x=fixture; x["satellites"][0]["status"]="degraded"
    assert_equal "hold",E.evaluate(x)["decision"]
  end
  def test_stale_evidence_holds
    x=fixture; x["satellites"][0]["evidence_freshness_seconds"]=99999
    assert_equal "hold",E.evaluate(x)["decision"]
  end
  def test_alignment_drift_holds
    x=fixture; x["satellites"][0]["alignment_status"]="drift"
    assert_equal "hold",E.evaluate(x)["decision"]
  end
  def test_missing_metric_is_unknown_and_holds
    x=fixture; x["satellites"][0]["metrics"].delete("task_success_rate")
    r=E.evaluate(x)
    assert_equal "hold",r["decision"]
    assert_includes r["holds"],"unknown_metric:Cognitive:task_success_rate"
  end
  def test_missing_freshness_is_unknown_and_holds
    x=fixture; x["satellites"][0].delete("evidence_freshness_seconds")
    assert_equal "hold",E.evaluate(x)["decision"]
  end
  def test_missing_evidence_is_unknown_and_holds
    x=fixture; x["satellites"][0]["evidence_digests"]=[]
    assert_equal "hold",E.evaluate(x)["decision"]
  end
  def test_duplicate_identity_quarantines
    x=fixture; x["satellites"][1]["satellite_id"]=x["satellites"][0]["satellite_id"]
    assert_equal "quarantine",E.evaluate(x)["decision"]
  end
  def test_bad_digest_quarantines
    x=fixture; x["satellites"][0]["evidence_digests"]=["not-a-digest"]
    assert_equal "quarantine",E.evaluate(x)["decision"]
  end
  def test_invalid_metric_quarantines
    x=fixture; x["satellites"][0]["metrics"]["task_success_rate"]=1.5
    assert_equal "quarantine",E.evaluate(x)["decision"]
  end
  def test_authority_is_never_granted
    a=E.evaluate(fixture)["authority"]
    a.each { |k,v| assert_equal(k=="human_review_required",v) }
  end
  def test_deterministic_digest
    assert_equal E.evaluate(fixture)["report_digest"],E.evaluate(fixture)["report_digest"]
  end
end

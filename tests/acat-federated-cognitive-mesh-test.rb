# frozen_string_literal: true
require "minitest/autorun"
require "json"
require_relative "../scripts/acat-federated-cognitive-mesh"
class ACATFederatedCognitiveMeshTest < Minitest::Test
  E=ACATFederatedCognitiveMesh
  def fixture; JSON.parse(File.read(File.expand_path("fixtures/acat-federated-cognitive-mesh-valid.json",__dir__))); end
  def test_valid_is_human_review_only
    r=E.evaluate(fixture);assert_equal "decision_proposal_ready_for_human_review",r["decision"];assert_equal true,r.dig("authority","human_review_required")
  end
  def test_digest_deterministic;assert_equal E.evaluate(fixture)["report_digest"],E.evaluate(fixture)["report_digest"];end
  def test_duplicate_proposal_quarantines;x=fixture;x["proposals"][1]["proposal_id"]=x["proposals"][0]["proposal_id"];assert_equal "quarantine",E.evaluate(x)["decision"];end
  def test_bad_digest_quarantines;x=fixture;x["proposals"][0]["evidence"][0]["provenance_digest"]="sha256:bad";assert_equal "quarantine",E.evaluate(x)["decision"];end
  def test_missing_evidence_holds;x=fixture;x["proposals"][0]["claims"][0]["evidence_ids"]=[];assert_equal "hold",E.evaluate(x)["decision"];end
  def test_stale_evidence_holds;x=fixture;x["proposals"][0]["evidence"][0]["age_seconds"]=4000;assert_equal "hold",E.evaluate(x)["decision"];end
  def test_author_cannot_review_own_proposal;x=fixture;x["reviews"][0]["reviewer_satellite_id"]="research-satellite";assert_equal "quarantine",E.evaluate(x)["decision"];end
  def test_correlated_reviewers_hold;x=fixture;x["reviews"][1]["independence_group"]="lab-1";assert_equal "hold",E.evaluate(x)["decision"];end
  def test_unresolved_conflict_holds;x=fixture;x["conflicts"]=[{"conflict_id"=>"c1","resolved"=>false}];assert_equal "hold",E.evaluate(x)["decision"];end
  def test_bad_confidence_quarantines;x=fixture;x["proposals"][0]["claims"][0]["confidence"]=1.2;assert_equal "quarantine",E.evaluate(x)["decision"];end
  def test_classification_escalation_quarantines;x=fixture;x["proposals"][0]["evidence"][0]["classification"]="restricted";assert_equal "quarantine",E.evaluate(x)["decision"];end
  def test_human_review_cannot_be_disabled;x=fixture;x["human_review_required"]=false;assert_equal "hold",E.evaluate(x)["decision"];end
end

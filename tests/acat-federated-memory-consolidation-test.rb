# frozen_string_literal: true
require "minitest/autorun"
require "json"
require "time"
require_relative "../scripts/acat-federated-memory-consolidation"
class ACATFederatedMemoryConsolidationTest < Minitest::Test
  E=ACATFederatedMemoryConsolidation
  NOW="2026-12-15T08:00:00Z"
  def fixture;JSON.parse(File.read(File.expand_path("fixtures/acat-federated-memory-consolidation-valid.json",__dir__)));end
  def test_valid_graph_is_review_only;r=E.evaluate(fixture,now:NOW);assert_equal "memory_consolidation_proposal_ready_for_human_review",r["decision"];assert_equal false,r.dig("authority","memory_written");end
  def test_deterministic_digest;assert_equal E.evaluate(fixture,now:NOW)["report_digest"],E.evaluate(fixture,now:NOW)["report_digest"];end
  def test_duplicate_ids_quarantine;x=fixture;x["records"]<<x["records"][0].dup;assert_equal "quarantine",E.evaluate(x,now:NOW)["decision"];end
  def test_bad_provenance_quarantines;x=fixture;x["records"][0]["provenance_digest"]="sha256:no";assert_equal "quarantine",E.evaluate(x,now:NOW)["decision"];end
  def test_invalid_type_quarantines;x=fixture;x["records"][0]["record_type"]="fact";assert_equal "quarantine",E.evaluate(x,now:NOW)["decision"];end
  def test_missing_evidence_holds;x=fixture;x["records"][0]["evidence_ids"]=[];assert_equal "hold",E.evaluate(x,now:NOW)["decision"];end
  def test_unknown_confidence_holds;x=fixture;x["records"][0].delete("confidence");assert_equal "hold",E.evaluate(x,now:NOW)["decision"];end
  def test_confidence_out_of_range_quarantines;x=fixture;x["records"][0]["confidence"]=1.5;assert_equal "quarantine",E.evaluate(x,now:NOW)["decision"];end
  def test_broken_supersession_reference_holds;x=fixture;x["records"][0]["supersedes"]=["missing-record"];assert_equal "hold",E.evaluate(x,now:NOW)["decision"];end
  def test_conflict_is_preserved_and_holds;x=fixture;x["records"][0]["conflicts_with"]=["claim-b"];assert_equal "hold",E.evaluate(x,now:NOW)["decision"];end
  def test_expired_record_holds_not_deletes;x=fixture;x["records"][0]["valid_until"]="2026-12-14T00:00:00Z";r=E.evaluate(x,now:NOW);assert_equal "hold",r["decision"];assert_equal 1,r.dig("statistics","stale_record_count");end
  def test_missing_privacy_review_holds;x=fixture;x["records"][0]["privacy_reviewed"]=false;assert_equal "hold",E.evaluate(x,now:NOW)["decision"];end
  def test_impossible_timestamp_quarantines;x=fixture;x["records"][0]["event_time"]="not-a-time";assert_equal "quarantine",E.evaluate(x,now:NOW)["decision"];end
  def test_future_capture_quarantines;x=fixture;x["records"][0]["captured_at"]="2027-01-01T00:00:00Z";assert_equal "quarantine",E.evaluate(x,now:NOW)["decision"];end
  def test_unknown_conflict_target_holds;x=fixture;x["records"][0]["conflicts_with"]=["ghost"];assert_equal "hold",E.evaluate(x,now:NOW)["decision"];end
end

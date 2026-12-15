# frozen_string_literal: true
require "minitest/autorun"
require "json"
require_relative "../scripts/acat-market-event-stream"
class ACATMarketEventStreamTest < Minitest::Test
  E=ACATMarketEventStream
  def fixture;JSON.parse(File.read(File.expand_path("fixtures/acat-market-event-stream-valid.json",__dir__)));end
  def test_valid_stream_is_deterministic
    a=E.evaluate(fixture);b=E.evaluate(fixture)
    assert_equal "stream_ready_for_paper_shadow_review",a["decision"]
    assert_equal a["report_digest"],b["report_digest"]
    assert_equal 3,a["accepted_event_count"]
  end
  def test_sequence_gap_holds; x=fixture;x["events"][1]["sequence"]=4;x["events"][2]["sequence"]=5;assert_equal "hold",E.evaluate(x)["decision"];end
  def test_duplicate_event_id_quarantines; x=fixture;x["events"][1]["event_id"]=x["events"][0]["event_id"];assert_equal "quarantine",E.evaluate(x)["decision"];end
  def test_duplicate_sequence_quarantines; x=fixture;x["events"][1]["sequence"]=x["events"][0]["sequence"];assert_equal "quarantine",E.evaluate(x)["decision"];end
  def test_out_of_order_quarantines; x=fixture;x["events"][1]["sequence"]=1;assert_equal "quarantine",E.evaluate(x)["decision"];end
  def test_stale_event_holds; x=fixture;x["events"][0]["captured_at_ms"]=x["events"][0]["event_time_ms"]+15000;assert_equal "hold",E.evaluate(x)["decision"];end
  def test_bad_digest_quarantines; x=fixture;x["events"][0]["payload_digest"]="sha256:no";assert_equal "quarantine",E.evaluate(x)["decision"];end
  def test_capture_before_event_quarantines; x=fixture;x["events"][0]["captured_at_ms"]=1;assert_equal "quarantine",E.evaluate(x)["decision"];end
  def test_buffer_is_bounded; x=fixture;x["max_events"]=2;assert_equal "quarantine",E.evaluate(x)["decision"];end
  def test_window_bounds_enforced; x=fixture;x["window"]["to_ms"]=1000;assert_equal "quarantine",E.evaluate(x)["decision"];end
  def test_unsupported_source_quarantines; x=fixture;x["venue"]="other";assert_equal "quarantine",E.evaluate(x)["decision"];end
  def test_authority_is_read_only
    a=E.evaluate(fixture)["authority"];assert_equal false,a["order_api_connected"];assert_equal false,a["account_stream_connected"];assert_equal false,a["live_mode_enabled"]
  end
end

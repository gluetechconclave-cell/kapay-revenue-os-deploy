# frozen_string_literal: true
require "minitest/autorun"
require "json"
require_relative "../scripts/acat-paper-shadow-runtime"
class ACATPaperShadowRuntimeTest < Minitest::Test
  E=ACATPaperShadowRuntime
  def fixture;JSON.parse(File.read(File.expand_path("fixtures/acat-paper-shadow-request-valid.json",__dir__)));end
  def test_competing_branches_are_deterministic
    a=E.evaluate(fixture);b=E.evaluate(fixture)
    assert_equal "paper_shadow_report_ready_for_human_review",a["decision"]
    assert_equal a["report_digest"],b["report_digest"]
    assert_equal 2,a["branches"].length
  end
  def test_momentum_long_and_mean_reversion_short
    b=E.evaluate(fixture)["branches"]
    assert_equal "long",b[0]["signal"];assert_equal "short",b[1]["signal"]
  end
  def test_no_lookahead_signal_uses_second_event
    b=E.evaluate(fixture)["branches"][0]
    assert_equal "evt-2",b["trade"]["signal_event_id"]
    assert_equal "evt-3",b["trade"]["entry_event_id"]
  end
  def test_sequence_gap_holds
    x=fixture;x["events"][2]["sequence"]=4;x["events"][3]["sequence"]=5
    assert_equal "hold",E.evaluate(x)["decision"]
  end
  def test_duplicate_event_quarantines
    x=fixture;x["events"][1]["event_id"]=x["events"][0]["event_id"]
    assert_equal "quarantine",E.evaluate(x)["decision"]
  end
  def test_crossed_book_quarantines
    x=fixture;x["events"][2]["bid"]=x["events"][2]["ask"]+1
    assert_equal "quarantine",E.evaluate(x)["decision"]
  end
  def test_stale_quote_holds
    x=fixture;x["events"][0]["captured_at_ms"]+=x["max_quote_age_ms"]+1
    assert_equal "hold",E.evaluate(x)["decision"]
  end
  def test_out_of_order_quarantines
    x=fixture;x["events"][1]["sequence"]=1
    assert_equal "quarantine",E.evaluate(x)["decision"]
  end
  def test_unknown_algorithm_quarantines
    x=fixture;x["strategies"][0]["algorithm"]="arbitrary_code"
    assert_equal "quarantine",E.evaluate(x)["decision"]
  end
  def test_authority_is_non_executable
    a=E.evaluate(fixture)["authority"]
    assert_equal false,a["order_api_connected"];assert_equal false,a["real_order_created"];assert_equal false,a["live_mode_enabled"]
  end
end

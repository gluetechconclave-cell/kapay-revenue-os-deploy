# frozen_string_literal: true
require "minitest/autorun"
require "json"
require_relative "../scripts/acat-continuous-paper-shadow-runtime"
class ACATContinuousPaperShadowRuntimeTest < Minitest::Test
  E=ACATContinuousPaperShadowRuntime
  def fixture;JSON.parse(File.read(File.expand_path("fixtures/acat-continuous-paper-shadow-valid.json",__dir__)));end
  def test_valid_window_composes_stream_and_strategy_evidence
    r=E.evaluate(fixture)
    assert_equal "continuous_paper_shadow_review_ready",r["decision"]
    assert_equal 2,r["branches"].length
    assert_equal 4,r["event_count"]
    assert E.valid_report?(r)
  end
  def test_incomplete_stream_holds
    x=fixture;x["market_stream"]["events"][2]["sequence"]=13
    assert_equal "hold",E.evaluate(x)["decision"]
  end
  def test_identity_mismatch_quarantines
    x=fixture;x["paper_shadow"]["symbol"]="ETHUSDT"
    assert_equal "quarantine",E.evaluate(x)["decision"]
  end
  def test_event_window_mismatch_quarantines
    x=fixture;x["paper_shadow"]["events"][0]["event_id"]="other"
    assert_equal "quarantine",E.evaluate(x)["decision"]
  end
  def test_wide_spread_holds
    x=fixture;x["paper_shadow"]["events"][2]["ask"]=x["paper_shadow"]["events"][2]["bid"]*1.02
    x["market_stream"]["events"][2]["payload_digest"]="sha256:"+"d"*64
    x["paper_shadow"]["events"][2]["payload_digest"]="sha256:"+"d"*64
    assert_equal "hold",E.evaluate(x)["decision"]
  end
  def test_branch_loss_limit_holds
    x=fixture;x["risk_limits"]["max_loss_per_branch"]=0.00000001
    assert_equal "hold",E.evaluate(x)["decision"]
  end
  def test_corrupt_stream_report_is_not_accepted
    x=fixture
    r=ACATPersistentMarketDataRuntime.evaluate(x["market_stream"])
    r["decision"]="stream_ready_for_paper_shadow_review"
    refute E.valid_report?(r)
  end
  def test_live_authority_never_granted
    a=E.evaluate(fixture)["authority"]
    assert_equal false,a["order_api_connected"]
    assert_equal false,a["real_order_created"]
    assert_equal false,a["live_mode_enabled"]
  end
end

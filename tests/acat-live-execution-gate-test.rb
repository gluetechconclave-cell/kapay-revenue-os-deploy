# frozen_string_literal: true
require "minitest/autorun"
require "json"
require_relative "../scripts/acat-live-execution-gate"
class ACATLiveExecutionGateTest < Minitest::Test
  E=ACATLiveExecutionGate
  def fixture
    x=JSON.parse(File.read(File.expand_path("fixtures/acat-live-execution-gate-valid.json",__dir__)))
    d=E.digest(x["intent"])
    %w[owner risk security].each{|k|x["approvals"][k]["intent_digest"]=d}
    x
  end
  def test_valid_testnet_proposal_is_review_only
    r=E.evaluate(fixture)
    assert_equal "testnet_execution_proposal_eligible_for_manual_review",r["decision"]
    assert_equal false,r["authority"]["order_submission_attempted"]
  end
  def test_production_is_held
    x=fixture;x["environment"]="production"
    assert_equal "hold",E.evaluate(x)["decision"]
  end
  def test_missing_risk_approval_holds
    x=fixture;x["approvals"]["risk"]["approved"]=false
    assert_equal "hold",E.evaluate(x)["decision"]
  end
  def test_approval_digest_mismatch_holds
    x=fixture;x["approvals"]["owner"]["intent_digest"]="sha256:"+"0"*64
    assert_equal "hold",E.evaluate(x)["decision"]
  end
  def test_kill_switch_blocks
    x=fixture;x["policy"]["kill_switch_state"]="engaged"
    assert_equal "hold",E.evaluate(x)["decision"]
  end
  def test_unverified_kill_switch_blocks
    x=fixture;x["policy"]["kill_switch_state"]="unavailable"
    assert_equal "hold",E.evaluate(x)["decision"]
  end
  def test_withdrawal_scope_quarantines
    x=fixture;x["policy"]["withdrawals_enabled"]=true
    assert_equal "quarantine",E.evaluate(x)["decision"]
  end
  def test_order_notional_limit_holds
    x=fixture;x["intent"]["notional_quote"]=1000
    d=E.digest(x["intent"]);%w[owner risk security].each{|k|x["approvals"][k]["intent_digest"]=d}
    assert_equal "hold",E.evaluate(x)["decision"]
  end
  def test_expired_approval_holds
    x=fixture;x["evaluation_time_ms"]+=x["policy"]["approval_ttl_ms"]+1
    assert_equal "hold",E.evaluate(x)["decision"]
  end
  def test_authority_never_dispatches
    a=E.evaluate(fixture)["authority"]
    assert_equal false,a["exchange_contacted"];assert_equal false,a["credentials_received"]
    assert_equal false,a["order_signed"];assert_equal false,a["order_submission_attempted"]
    assert_equal false,a["live_execution_enabled"]
  end
end

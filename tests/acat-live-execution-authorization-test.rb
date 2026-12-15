# frozen_string_literal: true
require "minitest/autorun"
require "json"
require_relative "../scripts/acat-live-execution-authorization"
class ACATLiveExecutionAuthorizationTest < Minitest::Test
  E=ACATLiveExecutionAuthorization
  def fixture
    x=JSON.parse(File.read(File.expand_path("fixtures/acat-live-authorization-valid.json",__dir__)))
    rd=E.digest(x.reject{|k,_|%w[approvals risk kill_switch seen_request_ids seen_idempotency_keys evaluation_time_ms].include?(k)})
    x["approvals"].each{|a|a["request_digest"]=rd};x["risk"]["report_digest"]=x["risk_report_digest"];x
  end
  def test_dual_approval_is_review_only
    r=E.evaluate(fixture);assert_equal "authorization_review_ready",r["decision"]
    assert_equal false,r["authority"]["execution_token_issued"];assert_equal false,r["authority"]["order_api_invoked"]
  end
  def test_live_is_blocked;x=fixture;x["environment"]="live";assert_equal "blocked",E.evaluate(x)["decision"];end
  def test_kill_switch_holds;x=fixture;x["kill_switch"]["engaged"]=true;assert_equal "hold",E.evaluate(x)["decision"];end
  def test_one_approver_holds;x=fixture;x["approvals"].pop;assert_equal "hold",E.evaluate(x)["decision"];end
  def test_same_approver_holds;x=fixture;x["approvals"][1]["approver_id"]=x["approvals"][0]["approver_id"];assert_equal "hold",E.evaluate(x)["decision"];end
  def test_wrong_request_digest_holds;x=fixture;x["approvals"][0]["request_digest"]="sha256:"+"f"*64;assert_equal "hold",E.evaluate(x)["decision"];end
  def test_risk_must_be_independent;x=fixture;x["risk"]["independent"]=false;assert_equal "hold",E.evaluate(x)["decision"];end
  def test_risk_limit_holds;x=fixture;x["risk"]["within_limits"]=false;assert_equal "hold",E.evaluate(x)["decision"];end
  def test_duplicate_id_quarantines;x=fixture;x["seen_request_ids"]=["req-1"];assert_equal "quarantine",E.evaluate(x)["decision"];end
  def test_expired_request_holds;x=fixture;x["evaluation_time_ms"]=x["request_expires_at_ms"];assert_equal "hold",E.evaluate(x)["decision"];end
  def test_no_credentials_or_order_authority
    a=E.evaluate(fixture)["authority"];assert_equal false,a["credentials_accessed"];assert_equal false,a["exchange_connected"];assert_equal false,a["real_order_created"]
  end
end

# frozen_string_literal: true
require "minitest/autorun"
require "json"
require_relative "../scripts/acat-trading-safety-plane"
class ACATTradingSafetyPlaneTest < Minitest::Test
  E=ACATTradingSafetyPlane
  def fixture;JSON.parse(File.read(File.expand_path("fixtures/acat-trading-safety-request-valid.json",__dir__)));end
  def test_paper_is_simulation_only
    x=fixture;x["mode"]="paper";x["execution_requested"]=false
    r=E.evaluate(x);assert_equal "paper_simulation_eligible",r["decision"];assert_equal false,r.dig("authority","order_created")
  end
  def test_live_ready_still_does_not_dispatch
    r=E.evaluate(fixture);assert_equal "live_order_gate_ready_for_explicit_dispatch_confirmation",r["decision"]
    assert_equal false,r.dig("authority","order_created");assert_equal false,r.dig("authority","exchange_contacted")
  end
  def test_kill_switch_holds;x=fixture;x["kill_switch_enabled"]=true;assert_equal "hold",E.evaluate(x)["decision"];end
  def test_live_disabled_holds;x=fixture;x["live_trading_enabled"]=false;assert_equal "hold",E.evaluate(x)["decision"];end
  def test_missing_human_approval_holds;x=fixture;x["human_approval_present"]=false;assert_equal "hold",E.evaluate(x)["decision"];end
  def test_unverified_account_holds;x=fixture;x["account_state_verified"]=false;assert_equal "hold",E.evaluate(x)["decision"];end
  def test_stale_data_holds;x=fixture;x["market_data_age_seconds"]=999;assert_equal "hold",E.evaluate(x)["decision"];end
  def test_notional_limit_holds;x=fixture;x["order_notional_usd"]=999999;assert_equal "hold",E.evaluate(x)["decision"];end
  def test_daily_loss_limit_holds;x=fixture;x["daily_loss_usd"]=x["daily_loss_limit_usd"];assert_equal "hold",E.evaluate(x)["decision"];end
  def test_leverage_limit_holds;x=fixture;x["leverage"]=99;assert_equal "hold",E.evaluate(x)["decision"];end
  def test_unknown_symbol_holds;x=fixture;x["symbol"]="SCAM";assert_equal "hold",E.evaluate(x)["decision"];end
  def test_bad_schema_quarantines;x=fixture;x["schema"]="other";assert_equal "quarantine",E.evaluate(x)["decision"];end
  def test_invalid_numeric_quarantines;x=fixture;x["order_notional_usd"]=-1;assert_equal "quarantine",E.evaluate(x)["decision"];end
  def test_missing_idempotency_quarantines;x=fixture;x["idempotency_key"]="";assert_equal "quarantine",E.evaluate(x)["decision"];end
  def test_deterministic_digest;assert_equal E.evaluate(fixture)["report_digest"],E.evaluate(fixture)["report_digest"];end
end

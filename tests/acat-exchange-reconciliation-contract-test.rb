# frozen_string_literal: true
require "minitest/autorun"
require "json"
require_relative "../scripts/acat-exchange-reconciliation-contract"
class ACATExchangeReconciliationContractTest < Minitest::Test
  E=ACATExchangeReconciliation
  def fixture; JSON.parse(File.read(File.expand_path("fixtures/acat-exchange-reconciliation-valid.json",__dir__))); end
  def test_valid_fills_reconcile
    r=E.evaluate(fixture); assert_equal "reconciliation_consistent_for_human_review",r["decision"]
    assert_equal "filled",r["reconciled_state"]; assert_in_delta 0.02,r.dig("metrics","filled_quantity"),1e-9
    assert_in_delta 0.0,r.dig("metrics","remaining_quantity"),1e-9
  end
  def test_stale_snapshot_holds; x=fixture;x["market_snapshot"]["age_seconds"]=99;assert_equal "hold",E.evaluate(x)["decision"];end
  def test_wrong_mode_quarantines; x=fixture;x["mode"]="live";assert_equal "quarantine",E.evaluate(x)["decision"];end
  def test_duplicate_event_ids_quarantine; x=fixture;x["events"][1]["event_id"]=x["events"][0]["event_id"];assert_equal "quarantine",E.evaluate(x)["decision"];end
  def test_out_of_order_sequence_quarantines; x=fixture;x["events"][1]["sequence"]=0;assert_includes E.evaluate(x)["reasons"],"out_of_order_event_sequence";end
  def test_overfill_quarantines; x=fixture;x["events"][1]["quantity"]=0.03;assert_equal "quarantine",E.evaluate(x)["decision"];end
  def test_fill_before_acceptance_quarantines; x=fixture;x["events"].shift;assert_includes E.evaluate(x)["reasons"],"fill_before_acceptance";end
  def test_buy_fill_above_limit_quarantines; x=fixture;x["events"][1]["price"]=50_001;assert_includes E.evaluate(x)["reasons"],"fill_price_breaches_limit";end
  def test_invalid_step_precision_holds; x=fixture;x["order"]["quantity"]=0.0205;assert_includes E.evaluate(x)["reasons"],"quantity_step_mismatch";end
  def test_minimum_notional_holds; x=fixture;x["market_snapshot"]["min_notional"]=2_000;assert_equal "hold",E.evaluate(x)["decision"];end
  def test_cancelled_order_reconciles
    x=fixture;x["events"]=[{"event_id"=>"e1","sequence"=>1,"type"=>"accepted"},{"event_id"=>"e2","sequence"=>2,"type"=>"cancelled"}]
    r=E.evaluate(x);assert_equal "reconciliation_consistent_for_human_review",r["decision"];assert_equal "cancelled",r["reconciled_state"]
  end
  def test_no_execution_authority
    a=E.evaluate(fixture)["authority"]
    %w[market_data_accessed exchange_contacted account_accessed credentials_accessed order_created order_cancelled order_replaced funds_transferred portfolio_written memory_written database_written live_mode_enabled].each{|k|assert_equal false,a[k]}
  end
  def test_deterministic_digest;assert_equal E.evaluate(fixture)["report_digest"],E.evaluate(fixture)["report_digest"];end
end

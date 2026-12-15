# frozen_string_literal: true
require "minitest/autorun"
require "json"
require_relative "../scripts/acat-live-pilot-readiness"
class ACATLivePilotReadinessTest < Minitest::Test
  E=ACATLivePilotReadiness
  def fixture;JSON.parse(File.read(File.expand_path("fixtures/acat-live-pilot-readiness-valid.json",__dir__)));end
  def test_complete_controls_are_reviewable;r=E.evaluate(fixture);assert_equal "bounded_pilot_proposal_ready_for_human_review",r["decision"];assert_equal E::CONTROL_KEYS.length,r["controls_present"].length;end
  def test_missing_kill_switch_holds;x=fixture;x["controls"]["independent_kill_switch_tested"]=false;assert_equal "hold",E.evaluate(x)["decision"];end
  def test_missing_testnet_holds;x=fixture;x["controls"]["testnet_passed"]=false;assert_equal "hold",E.evaluate(x)["decision"];end
  def test_missing_withdrawal_lock_holds;x=fixture;x["controls"]["withdrawals_disabled"]=false;assert_equal "hold",E.evaluate(x)["decision"];end
  def test_live_mode_quarantines;x=fixture;x["authority"]["live_mode_enabled"]=true;assert_equal "quarantine",E.evaluate(x)["decision"];end
  def test_order_submission_quarantines;x=fixture;x["authority"]["order_submission_enabled"]=true;assert_equal "quarantine",E.evaluate(x)["decision"];end
  def test_withdrawals_enabled_quarantines;x=fixture;x["authority"]["withdrawals_enabled"]=true;assert_equal "quarantine",E.evaluate(x)["decision"];end
  def test_credentials_in_model_context_quarantines;x=fixture;x["authority"]["credentials_in_model_context"]=true;assert_equal "quarantine",E.evaluate(x)["decision"];end
  def test_duplicate_symbols_quarantine;x=fixture;x["symbols"]<<x["symbols"][0];assert_equal "quarantine",E.evaluate(x)["decision"];end
  def test_invalid_limit_quarantines;x=fixture;x["limits"]["max_order_notional"]=0;assert_equal "quarantine",E.evaluate(x)["decision"];end
  def test_bad_evidence_digest_quarantines;x=fixture;x["evidence"][0]["digest"]="sha256:bad";assert_equal "quarantine",E.evaluate(x)["decision"];end
  def test_duplicate_evidence_ids_quarantine;x=fixture;x["evidence"][1]["id"]=x["evidence"][0]["id"];assert_equal "quarantine",E.evaluate(x)["decision"];end
  def test_insufficient_evidence_holds;x=fixture;x["evidence"]=x["evidence"].take(2);assert_equal "hold",E.evaluate(x)["decision"];end
  def test_human_approval_remains_required;a=E.evaluate(fixture)["authority"];assert_equal true,a["human_owner_approval_required"];assert_equal false,a["execution_authority_granted"];end
  def test_deterministic_digest;assert_equal E.evaluate(fixture)["report_digest"],E.evaluate(fixture)["report_digest"];end
end

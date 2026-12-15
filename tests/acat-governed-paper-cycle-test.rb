# frozen_string_literal: true
require "json"
require "minitest/autorun"
require_relative "../scripts/acat-governed-paper-cycle"

class GovernedPaperCycleTest < Minitest::Test
  def test_risk_denial_prevents_paper_engine_invocation
    input = { "mode" => "paper", "risk_policy" => { "status" => "disabled" } }
    report = ACAT::GovernedPaperCycle.run(input)
    assert_equal "risk_denied", report["decision"]
    assert_nil report["paper_cycle"]
  end

  def test_live_mode_is_denied
    report = ACAT::GovernedPaperCycle.run({ "mode" => "live" })
    assert_equal "deny", report["decision"]
  end
end

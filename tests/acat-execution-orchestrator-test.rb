# frozen_string_literal: true
require "minitest/autorun"
require_relative "../scripts/acat-execution-orchestrator"

class ExecutionOrchestratorTest < Minitest::Test
  def test_rejects_unknown_mode
    report = ACAT::ExecutionOrchestrator.run({ "mode" => "production", "correlation_id" => "acat-test-0001" })
    assert_equal "deny", report["decision"]
    assert_match(/mode must be one of/, report["reason"])
  end

  def test_requires_correlation_id
    report = ACAT::ExecutionOrchestrator.run({ "mode" => "live" })
    assert_equal "deny", report["decision"]
    assert_match(/correlation_id/, report["reason"])
  end

  def test_live_mode_is_always_fail_closed
    report = ACAT::ExecutionOrchestrator.run({
      "mode" => "live",
      "correlation_id" => "acat-test-0002",
      "order_digest" => "a" * 64,
      "owner_approval" => true,
      "independent_risk_approval" => true,
      "kill_switch_clear" => true,
      "execution_adapter_attested" => true
    })
    assert_equal "blocked", report["decision"]
    assert_equal false, report.dig("authority", "live_execution_performed")
    assert_equal false, report.dig("result", "authority", "order_created")
    assert_equal false, report.dig("result", "authority", "funds_transferred")
  end

  def test_testnet_mode_routes_only_to_simulator
    report = ACAT::ExecutionOrchestrator.run({
      "mode" => "testnet_simulation",
      "correlation_id" => "acat-test-0003"
    })
    assert_equal "quarantine", report["decision"]
    assert_equal true, report.dig("authority", "testnet_simulation_only")
    assert_equal false, report.dig("authority", "live_execution_performed")
  end

  def test_report_digest_is_deterministic
    input = { "mode" => "live", "correlation_id" => "acat-test-0004" }
    first = ACAT::ExecutionOrchestrator.run(input)
    second = ACAT::ExecutionOrchestrator.run(input)
    assert_equal first["report_digest"], second["report_digest"]
  end

  def test_non_object_input_is_denied
    report = ACAT::ExecutionOrchestrator.run([])
    assert_equal "deny", report["decision"]
  end
end

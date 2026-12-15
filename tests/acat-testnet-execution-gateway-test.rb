# frozen_string_literal: true
require "minitest/autorun"
require "json"
require_relative "../scripts/acat-testnet-execution-gateway"
class ACATTestnetExecutionGatewayTest < Minitest::Test
  def fixture
    JSON.parse(File.read(File.join(__dir__,"fixtures/acat-testnet-execution-valid.json")))
  end
  def test_valid_partial_fill_reconciles
    r=ACATTestnetExecutionGateway.evaluate(fixture)
    assert_equal "testnet_simulation_review_ready",r["decision"]
    assert_equal "partially_filled",r["orders"][0]["state"]
    assert_equal 0.4,r["orders"][0]["remaining_quantity"]
    assert_equal false,r["authority"]["live_mode_enabled"]
  end
  def test_live_environment_is_blocked
    x=fixture;x["environment"]="live"
    assert_equal "quarantine",ACATTestnetExecutionGateway.evaluate(x)["decision"]
  end
  def test_duplicate_client_id_is_blocked
    x=fixture;x["orders"]<<x["orders"][0].dup
    assert_includes ACATTestnetExecutionGateway.evaluate(x)["reasons"],"duplicate_order_id"
  end
  def test_step_size_violation_is_blocked
    x=fixture;x["orders"][0]["quantity"]=1.01
    assert_includes ACATTestnetExecutionGateway.evaluate(x)["reasons"],"invalid_quantity_or_step"
  end
  def test_kill_switch_holds
    x=fixture;x["risk"]["kill_switch"]=true
    assert_equal "hold",ACATTestnetExecutionGateway.evaluate(x)["decision"]
  end
  def test_overfill_is_quarantined
    x=fixture;x["orders"][0]["simulated_fills"][0]["quantity"]=2
    assert_includes ACATTestnetExecutionGateway.evaluate(x)["reasons"],"fill_exceeds_order_quantity"
  end
  def test_loss_cap_holds
    x=fixture;x["orders"][0]["simulated_loss"]=101
    assert_includes ACATTestnetExecutionGateway.evaluate(x)["reasons"],"session_loss_cap_exceeded"
  end
  def test_report_digest_is_deterministic
    a=ACATTestnetExecutionGateway.evaluate(fixture)
    b=ACATTestnetExecutionGateway.evaluate(fixture)
    assert_equal a["report_digest"],b["report_digest"]
  end
end

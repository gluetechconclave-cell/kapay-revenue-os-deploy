# frozen_string_literal: true
require "minitest/autorun"
require "json"
require_relative "../scripts/acat-testnet-adapter-contract"
class ACATTestnetAdapterContractTest < Minitest::Test
  def fixture
    JSON.parse(File.read(File.join(__dir__,"fixtures/acat-testnet-adapter-valid.json")))
  end
  def test_valid_synthetic_lifecycle
    r=ACATTestnetAdapterContract.evaluate(fixture)
    assert_equal "conformance_review_ready",r["decision"]
    assert_equal 2,r["unique_event_count"]
    assert_equal false,r["authority"]["network_io_performed"]
  end
  def test_live_manifest_rejected
    x=fixture;x["manifest"]["environment"]="live"
    assert_includes ACATTestnetAdapterContract.evaluate(x)["reasons"],"environment_must_be_testnet"
  end
  def test_production_host_rejected
    x=fixture;x["manifest"]["endpoint"]["host"]="api.binance.com"
    assert_includes ACATTestnetAdapterContract.evaluate(x)["reasons"],"endpoint_host_not_allowlisted"
  end
  def test_withdrawal_scope_rejected
    x=fixture;x["manifest"]["scopes"]<< "withdraw"
    assert_includes ACATTestnetAdapterContract.evaluate(x)["reasons"],"withdrawal_scope_forbidden"
  end
  def test_actual_secret_value_rejected
    x=fixture;x["manifest"]["credential_env_refs"][0]="super-secret-value"
    assert_includes ACATTestnetAdapterContract.evaluate(x)["reasons"],"credential_refs_must_be_names_only"
  end
  def test_conflicting_replay_rejected
    x=fixture;x["synthetic_events"]<<x["synthetic_events"][0].merge("state"=>"filled")
    assert_includes ACATTestnetAdapterContract.evaluate(x)["reasons"],"idempotency_key_payload_conflict"
  end
  def test_exact_replay_is_ignored
    x=fixture;x["synthetic_events"]<<x["synthetic_events"][0].dup
    r=ACATTestnetAdapterContract.evaluate(x)
    assert_equal "conformance_review_ready",r["decision"]
    assert_equal 1,r["duplicate_replays_ignored"]
  end
  def test_live_event_rejected
    x=fixture;x["synthetic_events"][0]["live"]=true
    assert_includes ACATTestnetAdapterContract.evaluate(x)["reasons"],"live_event_forbidden"
  end
  def test_unknown_operation_rejected
    x=fixture;x["synthetic_events"][0]["operation"]="withdraw"
    assert_includes ACATTestnetAdapterContract.evaluate(x)["reasons"],"unsupported_operation"
  end
  def test_digest_is_deterministic
    a=ACATTestnetAdapterContract.evaluate(fixture)
    b=ACATTestnetAdapterContract.evaluate(fixture)
    assert_equal a["report_digest"],b["report_digest"]
  end
end

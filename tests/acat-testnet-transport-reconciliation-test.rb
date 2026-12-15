# frozen_string_literal: true
require "minitest/autorun"
require "json"
require_relative "../scripts/acat-testnet-transport-reconciliation"

class ACATTestnetTransportReconciliationTest < Minitest::Test
  def request
    { "environment"=>"testnet", "live"=>false, "client_order_id"=>"acat-001",
      "idempotency_key"=>"idem-001", "timestamp_ms"=>1_000_000,
      "recv_window_ms"=>5_000, "symbol"=>"BTCUSDT", "side"=>"BUY", "quantity"=>"0.001" }
  end

  def test_signing_uses_injected_signer_and_deterministic_payload
    signer = ->(payload) { OpenSSL::HMAC.hexdigest("SHA256", "fixture-only-key", payload) }
    a = ACATTestnetTransportReconciliation.sign_request(request, signer: signer, now_ms: 1_000_100)
    b = ACATTestnetTransportReconciliation.sign_request(request, signer: signer, now_ms: 1_000_100)
    assert_equal "signed_review_only", a["decision"]
    assert_equal a["payload_digest"], b["payload_digest"]
    assert_equal a["signature"], b["signature"]
    refute a["authority"]["network_io_performed"]
  end

  def test_clock_skew_rejected
    r = ACATTestnetTransportReconciliation.sign_request(request, signer: ->(x) { x }, now_ms: 1_010_000)
    assert_includes r["reasons"], "clock_skew_exceeded"
  end

  def test_recv_window_capped
    x = request.merge("recv_window_ms"=>60_001)
    r = ACATTestnetTransportReconciliation.sign_request(x, signer: ->(v) { v }, now_ms: 1_000_000)
    assert_includes r["reasons"], "recv_window_out_of_range"
  end

  def test_live_request_rejected
    x = request.merge("live"=>true)
    r = ACATTestnetTransportReconciliation.sign_request(x, signer: ->(v) { v }, now_ms: 1_000_000)
    assert_includes r["reasons"], "live_request_forbidden"
  end

  def test_ambiguous_submit_requires_query_before_retry
    r = ACATTestnetTransportReconciliation.retry_decision({"ambiguous"=>true}, attempt: 0, max_attempts: 3, idempotency_key: "i1")
    assert_equal "query_before_retry", r["decision"]
  end

  def test_rate_limit_retry_is_bounded
    r = ACATTestnetTransportReconciliation.retry_decision({"status"=>429,"retry_after_ms"=>61_000}, attempt: 0, max_attempts: 3, idempotency_key: "i1")
    assert_equal "hold", r["decision"]
  end

  def test_attempt_limit_stops
    r = ACATTestnetTransportReconciliation.retry_decision({"status"=>429,"retry_after_ms"=>100}, attempt: 3, max_attempts: 3, idempotency_key: "i1")
    assert_equal "stop", r["decision"]
  end

  def test_partial_fill_then_cancel_race_preserves_fill
    events = [
      {"client_order_id"=>"o1","sequence"=>1,"state"=>"accepted","cumulative_filled_qty"=>0,"environment"=>"testnet"},
      {"client_order_id"=>"o1","sequence"=>2,"state"=>"partially_filled","cumulative_filled_qty"=>0.4,"environment"=>"testnet"},
      {"client_order_id"=>"o1","sequence"=>3,"state"=>"pending_cancel","cumulative_filled_qty"=>0.4,"environment"=>"testnet"},
      {"client_order_id"=>"o1","sequence"=>4,"state"=>"cancelled","cumulative_filled_qty"=>0.4,"environment"=>"testnet"}
    ]
    r = ACATTestnetTransportReconciliation.reconcile(events)
    assert_equal "reconciliation_review_ready", r["decision"]
    assert_equal 0.4, r["orders"][0]["cumulative_filled_qty"]
  end

  def test_sequence_gap_quarantined
    events = [
      {"client_order_id"=>"o1","sequence"=>1,"state"=>"accepted","cumulative_filled_qty"=>0,"environment"=>"testnet"},
      {"client_order_id"=>"o1","sequence"=>3,"state"=>"filled","cumulative_filled_qty"=>1,"environment"=>"testnet"}
    ]
    assert_includes ACATTestnetTransportReconciliation.reconcile(events)["reasons"], "sequence_gap_or_reordering"
  end

  def test_terminal_regression_quarantined
    events = [
      {"client_order_id"=>"o1","sequence"=>1,"state"=>"filled","cumulative_filled_qty"=>1,"environment"=>"testnet"},
      {"client_order_id"=>"o1","sequence"=>2,"state"=>"partially_filled","cumulative_filled_qty"=>1,"environment"=>"testnet"}
    ]
    assert_includes ACATTestnetTransportReconciliation.reconcile(events)["reasons"], "terminal_state_regression"
  end

  def test_cumulative_fill_regression_quarantined
    events = [
      {"client_order_id"=>"o1","sequence"=>1,"state"=>"partially_filled","cumulative_filled_qty"=>0.5,"environment"=>"testnet"},
      {"client_order_id"=>"o1","sequence"=>2,"state"=>"partially_filled","cumulative_filled_qty"=>0.2,"environment"=>"testnet"}
    ]
    assert_includes ACATTestnetTransportReconciliation.reconcile(events)["reasons"], "cumulative_fill_regression"
  end

  def test_live_event_quarantined
    e = {"client_order_id"=>"o1","sequence"=>1,"state"=>"accepted","cumulative_filled_qty"=>0,"environment"=>"live"}
    assert_includes ACATTestnetTransportReconciliation.reconcile([e])["reasons"], "live_event_forbidden"
  end

  def test_secret_redaction
    r = ACATTestnetTransportReconciliation.redact({"api_key"=>"abc","nested"=>{"authorization"=>"Bearer xyz"}})
    assert_equal "[REDACTED]", r["api_key"]
    assert_equal "[REDACTED]", r["nested"]["authorization"]
  end
end

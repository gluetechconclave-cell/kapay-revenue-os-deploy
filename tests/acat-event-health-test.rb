# frozen_string_literal: true
require "minitest/autorun"
require_relative "../scripts/acat-event-health"

class ACATEventHealthTest < Minitest::Test
  def event(overrides = {})
    { "event_id" => "evt-1", "provider" => "github", "observed_at" => "2026-12-14T10:00:00Z",
      "source_status" => "ok", "latency_ms" => 120, "attempts" => 0, "transient" => false }.merge(overrides)
  end
  def input(events)
    { "evaluated_at" => "2026-12-14T10:01:00Z", "events" => events }
  end
  def test_healthy
    r = ACAT::EventHealth.evaluate(input([event]))
    assert_equal "healthy", r.dig("observations", 0, "status")
    assert_equal "none", r.dig("observations", 0, "retry_action")
    assert_equal false, r.dig("execution", "network_access")
  end
  def test_stale_requests_refresh
    r = ACAT::EventHealth.evaluate(input([event("observed_at" => "2026-12-14T09:00:00Z")]))
    assert_equal "stale", r.dig("observations", 0, "status")
    assert_equal "refresh_evidence", r.dig("observations", 0, "retry_action")
  end
  def test_transient_retry_is_bounded
    r = ACAT::EventHealth.evaluate(input([event("source_status" => "unavailable", "transient" => true)]))
    assert_equal "retry_bounded", r.dig("observations", 0, "retry_action")
  end
  def test_exhausted_retry_goes_to_review
    r = ACAT::EventHealth.evaluate(input([event("source_status" => "unavailable", "transient" => true, "attempts" => 3)]))
    assert_equal "dead_letter_review", r.dig("observations", 0, "retry_action")
  end
  def test_partial_and_unauthorized_are_not_healthy
    %w[partial unauthorized].each do |s|
      r = ACAT::EventHealth.evaluate(input([event("source_status" => s)]))
      assert_equal "degraded", r.dig("observations", 0, "status")
    end
  end
  def test_duplicate_ids_rejected
    assert_raises(ArgumentError) { ACAT::EventHealth.evaluate(input([event, event])) }
  end
  def test_future_timestamp_rejected
    assert_raises(ArgumentError) { ACAT::EventHealth.evaluate(input([event("observed_at" => "2026-12-14T11:00:00Z")])) }
  end
  def test_unknown_provider_rejected
    assert_raises(ArgumentError) { ACAT::EventHealth.evaluate(input([event("provider" => "unknown")])) }
  end
  def test_latency_threshold
    r = ACAT::EventHealth.evaluate(input([event("latency_ms" => 6_000)]))
    assert_equal "degraded", r.dig("observations", 0, "status")
  end
  def test_digest_deterministic
    assert_equal ACAT::EventHealth.evaluate(input([event]))["digest"], ACAT::EventHealth.evaluate(input([event]))["digest"]
  end
end

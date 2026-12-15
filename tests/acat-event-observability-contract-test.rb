# frozen_string_literal: true
require "minitest/autorun"
require_relative "../scripts/acat-event-observability-contract"

class AcatEventObservabilityContractTest < Minitest::Test
  C = ACAT::EventObservabilityContract
  NOW = "2026-12-15T04:00:00Z"

  def event
    {"schema"=>"acat.event_envelope","version"=>1,"event_id"=>"evt-1","correlation_id"=>"corr-1","provider"=>"github","resource"=>"repo/main","capability"=>"source.commit.observed","schema_version"=>"1","occurred_at"=>"2026-12-15T03:50:00Z","expires_at"=>"2026-12-15T04:10:00Z","idempotency_key"=>"github:repo:sha","classification"=>"public","provenance_ref"=>"evidence:github:1","payload_ref"=>"opaque:payload:1","payload_digest"=>"sha256:"+"a"*64}
  end

  def measurement
    {"schema"=>"acat.observability_measurement","version"=>1,"provider"=>"cloudflare","resource"=>"worker:preview","environment"=>"preview","metric"=>"availability","unit"=>"ratio","value"=>0.99,"window_start"=>"2026-12-15T03:30:00Z","window_end"=>"2026-12-15T03:55:00Z","sample_count"=>25,"measured_at"=>"2026-12-15T03:56:00Z","expires_at"=>"2026-12-15T04:10:00Z","provenance_ref"=>"evidence:cf:1"}
  end

  def test_valid_event_is_reviewable_not_executable
    r=C.event(event,now:NOW)
    assert_equal "valid_for_routing_review",r["status"]
    assert_equal "not_executed",r["execution"]
    refute r["provider_mutations"]
  end

  def test_expired_event_is_quarantined
    e=event; e["expires_at"]="2026-12-15T03:59:00Z"
    assert_includes C.event(e,now:NOW)["errors"],"event_expired"
  end

  def test_future_event_is_quarantined
    e=event; e["occurred_at"]="2026-12-15T04:01:00Z"
    assert_includes C.event(e,now:NOW)["errors"],"event_future_dated"
  end

  def test_invalid_classification_is_quarantined
    e=event; e["classification"]="secret"
    assert_includes C.event(e,now:NOW)["errors"],"classification_invalid"
  end

  def test_invalid_digest_is_quarantined
    e=event; e["payload_digest"]="sha256:invalid"
    assert_includes C.event(e,now:NOW)["errors"],"payload_digest_invalid"
  end

  def test_missing_identity_is_quarantined
    e=event; e.delete("event_id")
    assert_includes C.event(e,now:NOW)["errors"],"event_id_missing"
  end

  def test_valid_metric_is_observed
    assert_equal "observed",C.measurement(measurement,now:NOW)["status"]
  end

  def test_stale_metric_becomes_unknown
    m=measurement; m["expires_at"]="2026-12-15T03:59:00Z"
    assert_includes C.measurement(m,now:NOW)["errors"],"measurement_stale"
  end

  def test_future_metric_becomes_unknown
    m=measurement; m["measured_at"]="2026-12-15T04:01:00Z"
    assert_includes C.measurement(m,now:NOW)["errors"],"measurement_future_dated"
  end

  def test_ratio_out_of_range_becomes_unknown
    m=measurement; m["value"]=1.2
    assert_includes C.measurement(m,now:NOW)["errors"],"measurement_range_invalid"
  end

  def test_zero_samples_becomes_unknown
    m=measurement; m["sample_count"]=0
    assert_includes C.measurement(m,now:NOW)["errors"],"sample_count_invalid"
  end

  def test_unit_mismatch_becomes_unknown
    m=measurement; m["unit"]="milliseconds"
    assert_includes C.measurement(m,now:NOW)["errors"],"measurement_unit_mismatch"
  end

  def test_digests_are_deterministic
    assert_equal C.event(event,now:NOW)["digest"],C.event(event,now:NOW)["digest"]
  end
end

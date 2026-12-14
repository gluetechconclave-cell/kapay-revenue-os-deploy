# frozen_string_literal: true
require "minitest/autorun"
require_relative "../scripts/acat-adapter-sdk"

class ACATAdapterSDKTest < Minitest::Test
  NOW = "2026-12-14T12:00:00Z"
  def adapter(overrides={})
    {
      "contract"=>"acat.provider_adapter","adapter_id"=>"github.read.v1","provider"=>"github",
      "version"=>"1.0.0","capabilities"=>["repository.read"],"scopes"=>["repo:metadata:read"],
      "access_mode"=>"read","read_only"=>true,"cost_class"=>"free",
      "evidence_max_age_seconds"=>3600,"health_state"=>"healthy"
    }.merge(overrides)
  end
  def observation(overrides={})
    {
      "provider"=>"github","resource"=>"repository","source_request_id"=>"req-123",
      "observed_at"=>"2026-12-14T11:45:00Z","http_status"=>200,
      "payload"=>{"full_name"=>"example/repo","default_branch"=>"main","commit_sha"=>"a"*40,
                  "access_token"=>"must-not-leak"}
    }.merge(overrides)
  end

  def test_accepts_valid_read_only_adapter
    assert ACAT::AdapterSDK.validate_adapter(adapter)
  end
  def test_rejects_write_capable_adapter
    assert_raises(ACAT::AdapterSDK::ContractError){ACAT::AdapterSDK.validate_adapter(adapter("access_mode"=>"write","read_only"=>false))}
  end
  def test_rejects_paid_cost_class
    assert_raises(ACAT::AdapterSDK::ContractError){ACAT::AdapterSDK.validate_adapter(adapter("cost_class"=>"paid"))}
  end
  def test_rejects_duplicate_scopes
    assert_raises(ACAT::AdapterSDK::ContractError){ACAT::AdapterSDK.validate_adapter(adapter("scopes"=>["read","read"]))}
  end
  def test_rejects_unapproved_provider
    assert_raises(ACAT::AdapterSDK::ContractError){ACAT::AdapterSDK.validate_adapter(adapter("provider"=>"random"))}
  end
  def test_ingests_fresh_evidence_and_keeps_status_observed
    result=ACAT::AdapterSDK.ingest_evidence(adapter:adapter,observation:observation,now:NOW)
    assert_equal "observed",result["status"]
    assert_equal "fresh",result["freshness"]
    assert_equal 900,result["age_seconds"]
    assert_match(/\Asha256:[0-9a-f]{64}\z/,result["evidence_digest"])
    refute result.to_json.include?("access_token")
    assert ACAT::AdapterSDK.validate_evidence(result,now:NOW)
  end
  def test_rejects_provider_mismatch
    assert_raises(ACAT::AdapterSDK::ContractError){ACAT::AdapterSDK.ingest_evidence(adapter:adapter,observation:observation("provider"=>"cloudflare"),now:NOW)}
  end
  def test_rejects_non_success_http_status
    assert_raises(ACAT::AdapterSDK::ContractError){ACAT::AdapterSDK.ingest_evidence(adapter:adapter,observation:observation("http_status"=>401),now:NOW)}
  end
  def test_rejects_stale_evidence
    old=observation("observed_at"=>"2026-12-14T09:00:00Z")
    assert_raises(ACAT::AdapterSDK::ContractError){ACAT::AdapterSDK.ingest_evidence(adapter:adapter,observation:old,now:NOW)}
  end
  def test_rejects_future_evidence
    future=observation("observed_at"=>"2026-12-14T12:01:00Z")
    assert_raises(ACAT::AdapterSDK::ContractError){ACAT::AdapterSDK.ingest_evidence(adapter:adapter,observation:future,now:NOW)}
  end
  def test_rejects_unknown_resource
    bad=observation("resource"=>"secrets")
    assert_raises(ACAT::CapabilityAdapter::ContractError){ACAT::AdapterSDK.ingest_evidence(adapter:adapter,observation:bad,now:NOW)}
  end
  def test_tampered_evidence_is_rejected
    result=ACAT::AdapterSDK.ingest_evidence(adapter:adapter,observation:observation,now:NOW)
    result["source_request_id"]="tampered"
    assert_raises(ACAT::AdapterSDK::ContractError){ACAT::AdapterSDK.validate_evidence(result,now:NOW)}
  end
  def test_error_normalization_never_exports_raw_message
    error=RuntimeError.new("Authorization: Bearer super-secret")
    result=ACAT::AdapterSDK.normalize_error(error,http_status:429)
    assert_equal "rate_limited",result["category"]
    assert_equal true,result["retryable"]
    assert_equal false,result["raw_message_included"]
    refute result.to_json.include?("super-secret")
  end
  def test_unauthorized_is_not_retryable
    result=ACAT::AdapterSDK.normalize_error(RuntimeError.new("no"),http_status:401)
    assert_equal "unauthorized",result["category"]
    assert_equal false,result["retryable"]
  end
  def test_unknown_error_halts_without_retry
    result=ACAT::AdapterSDK.normalize_error(RuntimeError.new("sensitive body"))
    assert_equal "unknown",result["category"]
    assert_equal false,result["retryable"]
    refute result.to_json.include?("sensitive body")
  end
end

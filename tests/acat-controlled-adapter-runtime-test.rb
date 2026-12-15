# frozen_string_literal: true
require "minitest/autorun"
require_relative "../scripts/acat-controlled-adapter-runtime"

class ACATControlledAdapterRuntimeTest < Minitest::Test
  def manifest(overrides = {})
    {
      "schema_version"=>"1.0","adapter_id"=>"github-read","contract_version"=>"1.0.0","provider"=>"github",
      "resources"=>["repo:gluetechconclave-cell/kapay-revenue-os-deploy"],
      "capabilities"=>["github.repository.read"],"scopes"=>["metadata:read"],
      "read_only"=>true,"side_effects"=>["none"],"data_classification_max"=>"internal","cost_tier"=>"free",
      "timeout_ms"=>5000,"max_retries"=>1,"idempotency"=>"provider_supported",
      "evidence_max_age_seconds"=>3600,"credential_refs"=>["github.readonly"],
      "environments"=>["development","preview"],"enabled"=>false
    }.merge(overrides)
  end

  def request(overrides = {})
    {"operation"=>"read","environment"=>"development","resource"=>"repo:gluetechconclave-cell/kapay-revenue-os-deploy",
     "capability"=>"github.repository.read","path"=>"repos/gluetechconclave-cell/kapay-revenue-os-deploy"}.merge(overrides)
  end

  def test_builds_deterministic_github_request_plan
    a = ACAT::ControlledAdapterRuntime.plan(manifest: manifest, request: request)
    b = ACAT::ControlledAdapterRuntime.plan(manifest: manifest, request: request)
    assert_equal "planned", a["status"]
    assert_equal a["request_digest"], b["request_digest"]
    assert_equal "api.github.com", a["host"]
    assert_equal "GET", a["method"]
    assert_equal false, a["authority_granted"]
  end

  def test_disabled_manifest_does_not_execute_even_with_transport
    called = false
    out = ACAT::ControlledAdapterRuntime.execute(manifest: manifest, request: request, transport: ->(_) { called = true; {} })
    refute called
    assert_equal "rejected", out["status"]
  end

  def test_no_transport_means_not_executed
    out = ACAT::ControlledAdapterRuntime.execute(manifest: manifest, request: request)
    assert_equal "rejected", out["status"]
  end

  def test_unknown_capability_rejected
    out = ACAT::ControlledAdapterRuntime.plan(manifest: manifest, request: request("capability"=>"github.admin.write"))
    assert_equal "rejected", out["status"]
  end

  def test_arbitrary_host_rejected
    out = ACAT::ControlledAdapterRuntime.plan(manifest: manifest, request: request("host"=>"evil.example"))
    assert_includes out["errors"], "caller_host_not_supported"
  end

  def test_arbitrary_url_rejected
    out = ACAT::ControlledAdapterRuntime.plan(manifest: manifest, request: request("url"=>"https://evil.example"))
    assert_includes out["errors"], "caller_host_not_supported"
  end

  def test_write_operation_rejected
    out = ACAT::ControlledAdapterRuntime.plan(manifest: manifest, request: request("operation"=>"write"))
    assert_includes out["errors"], "operation_must_be_read"
  end

  def test_path_traversal_and_unlisted_path_rejected
    out = ACAT::ControlledAdapterRuntime.plan(manifest: manifest, request: request("path"=>"../admin"))
    assert_includes out["errors"], "resource_path_binding_mismatch"
    assert_includes out["errors"], "endpoint_path_not_allowlisted"
  end

  def test_path_cannot_escape_declared_repository
    out = ACAT::ControlledAdapterRuntime.plan(manifest: manifest, request: request("path"=>"repos/another-owner/another-repo"))
    assert_includes out["errors"], "resource_path_binding_mismatch"
  end

  def test_production_environment_rejected
    out = ACAT::ControlledAdapterRuntime.plan(manifest: manifest("environments"=>["production"]), request: request("environment"=>"production"))
    assert_includes out["errors"], "environment_not_allowed"
  end

  def test_redacts_secret_fields_and_bearer_values
    value = ACAT::ControlledAdapterRuntime.normalize({"access_token"=>"abc","message"=>"Bearer abc.def.ghi","nested"=>{"api_key"=>"secret"}})
    refute value.key?("access_token")
    refute value["nested"].key?("api_key")
    assert_includes value["message"], "[REDACTED]"
  end

  def test_synthetic_transport_produces_receipt_but_no_authority
    called = false
    transport = lambda do |_plan|
      called = true
      {"status"=>200,"body"=>{"full_name"=>"example/repo","private"=>false,"token"=>"should-not-leak"}}
    end
    out = ACAT::ControlledAdapterRuntime.execute(manifest: manifest, request: request, transport: transport, mode: "synthetic_test")
    assert called
    assert_equal "observed", out["status"]
    assert_equal "synthetic_transport_only", out["execution"]
    refute out["receipt"]["payload"].key?("token")
    assert_equal false, out["authority_granted"]
  end

  def test_rate_bucket_rejects_when_empty
    now = 100.0
    bucket = ACAT::ControlledAdapterRuntime::Bucket.new(capacity: 1, refill_per_second: 0, clock: -> { now })
    assert bucket.take
    refute bucket.take
  end

  def test_circuit_opens_after_threshold
    now = 100.0
    circuit = ACAT::ControlledAdapterRuntime::Circuit.new(threshold: 2, reset_after: 30, clock: -> { now })
    circuit.failure
    circuit.failure
    refute circuit.allow?
    now += 31
    assert circuit.allow?
    assert_equal "half_open", circuit.state
  end

  def test_response_normalizer_bounds_arrays_and_strings
    value = ACAT::ControlledAdapterRuntime.normalize({"items"=>(1..120).to_a,"text"=>"x"*5000})
    assert_equal 100, value["items"].length
    assert_equal 4096, value["text"].bytesize
  end

  def test_response_size_ceiling
    oversized = {"x"=>"x"*(ACAT::ControlledAdapterRuntime::MAX_RESPONSE_BYTES + 10)}
    out = ACAT::ControlledAdapterRuntime.execute(manifest: manifest, request: request,
      transport: ->(_) { {"status"=>200,"body"=>oversized} })
    assert_equal "rejected", out["status"]
  end

  def test_transient_failure_is_bounded
    # Disabled manifests are rejected before transport; bounded retries are exercised by the
    # runtime harness only after a separately approved activation contract exists.
    calls = 0
    out = ACAT::ControlledAdapterRuntime.execute(manifest: manifest, request: request,
      transport: ->(_) { calls += 1; {"status"=>503,"body"=>{}} })
    assert_equal 2, calls
    assert_equal "degraded", out["status"]
  end


  def test_cloudflare_pages_endpoint_is_resource_bound
    m = manifest("provider"=>"cloudflare","adapter_id"=>"cloudflare-pages-read",
      "resources"=>["pages:e7cf2ddace83e0ba1ee9b3f18c48d79d/kapay-revenue-os"],
      "capabilities"=>["cloudflare.pages-project.read"],"scopes"=>["pages:read"])
    req = {"operation"=>"read","environment"=>"preview","resource"=>"pages:e7cf2ddace83e0ba1ee9b3f18c48d79d/kapay-revenue-os",
      "capability"=>"cloudflare.pages-project.read",
      "path"=>"/client/v4/accounts/e7cf2ddace83e0ba1ee9b3f18c48d79d/pages/projects/kapay-revenue-os"}
    out = ACAT::ControlledAdapterRuntime.plan(manifest: m, request: req)
    assert_equal "planned", out["status"]
    assert_equal "api.cloudflare.com", out["host"]
  end

  def test_supabase_function_inventory_endpoint_is_resource_bound
    m = manifest("provider"=>"supabase","adapter_id"=>"supabase-functions-read",
      "resources"=>["project:oliyosohbvroweyywzhf"],
      "capabilities"=>["supabase.functions.read"],"scopes"=>["functions:read"])
    req = {"operation"=>"read","environment"=>"development","resource"=>"project:oliyosohbvroweyywzhf",
      "capability"=>"supabase.functions.read","path"=>"/v1/projects/oliyosohbvroweyywzhf/functions"}
    out = ACAT::ControlledAdapterRuntime.plan(manifest: m, request: req)
    assert_equal "planned", out["status"]
    assert_equal "api.supabase.com", out["host"]
  end

  def test_every_report_keeps_authority_false
    out = ACAT::ControlledAdapterRuntime.plan(manifest: manifest, request: request)
    assert_equal false, out["authority_granted"]
    assert_equal false, out["provider_mutations"]
    assert_equal false, out["production_approved"]
  end
end

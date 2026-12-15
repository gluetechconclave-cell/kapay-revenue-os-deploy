# frozen_string_literal: true
require "json"
require "digest"

module ACATTestnetAdapterContract
  ALLOWED_HOSTS = %w[testnet.binance.vision testnet.binancefuture.com].freeze
  ALLOWED_OPERATIONS = %w[place_order cancel_order query_order].freeze
  ALLOWED_STATES = %w[accepted partially_filled filled cancelled rejected].freeze
  module_function

  def canonical(v)
    case v
    when Hash then v.keys.sort.each_with_object({}) { |k,h| h[k]=canonical(v[k]) }
    when Array then v.map { |x| canonical(x) }
    else v end
  end
  def digest(v)
    "sha256:" + Digest::SHA256.hexdigest(JSON.generate(canonical(v)))
  end
  def report(decision,reasons,body={})
    r={"schema"=>"acat.testnet-adapter-conformance-report","version"=>1,
       "decision"=>decision,"reasons"=>reasons.uniq.sort,
       "authority"=>{"network_io_performed"=>false,"credentials_read"=>false,
       "exchange_order_submitted"=>false,"live_execution_enabled"=>false,
       "withdrawal_capability"=>false,"human_review_required"=>true}}.merge(body)
    r["report_digest"]=digest(r);r
  end

  def validate_manifest(m)
    return ["invalid_manifest"] unless m.is_a?(Hash) && m["schema"]=="acat.testnet-adapter-manifest" && m["version"]==1
    errors=[]
    errors << "environment_must_be_testnet" unless m["environment"]=="testnet"
    errors << "live_capability_forbidden" if m["live"]==true || m["real_execution"]==true
    errors << "network_transport_not_enabled_in_contract_stage" unless m["transport"]=="injected_mock"
    host=m.dig("endpoint","host")
    errors << "endpoint_host_not_allowlisted" unless ALLOWED_HOSTS.include?(host)
    errors << "endpoint_scheme_must_be_https" unless m.dig("endpoint","scheme")=="https"
    errors << "withdrawal_scope_forbidden" if Array(m["scopes"]).any?{|s|s.to_s.downcase.include?("withdraw")}
    errors << "unsupported_operations" unless Array(m["operations"]).all?{|o|ALLOWED_OPERATIONS.include?(o)}
    errors << "missing_idempotency" unless m["idempotency"]==true
    errors << "missing_reconciliation" unless m["reconciliation"]==true
    refs=m["credential_env_refs"]
    errors << "credential_refs_must_be_names_only" unless refs.is_a?(Array)&&refs.all?{|x|x.is_a?(String)&&x.match?(/\AACAT_TESTNET_[A-Z0-9_]+\z/)}
    errors
  end

  def evaluate(x)
    return report("quarantine",["invalid_request"]) unless x.is_a?(Hash)&&x["schema"]=="acat.testnet-adapter-conformance"&&x["version"]==1
    errors=validate_manifest(x["manifest"])
    return report("quarantine",errors) unless errors.empty?
    events=x["synthetic_events"]
    return report("quarantine",["synthetic_events_required"]) unless events.is_a?(Array)&&!events.empty?
    ids={}
    normalized=[]
    events.each do |e|
      return report("quarantine",["malformed_event"]) unless e.is_a?(Hash)
      id=e["client_order_id"];op=e["operation"];state=e["state"]
      return report("quarantine",["invalid_event_identity"]) unless id.is_a?(String)&&!id.empty?
      return report("quarantine",["unsupported_operation"]) unless ALLOWED_OPERATIONS.include?(op)
      return report("quarantine",["unsupported_order_state"]) unless ALLOWED_STATES.include?(state)
      key=e["idempotency_key"]
      return report("quarantine",["missing_idempotency_key"]) unless key.is_a?(String)&&!key.empty?
      fingerprint=digest(e.reject{|k,_|k=="observed_at_ms"})
      if ids.key?(key)
        return report("quarantine",["idempotency_key_payload_conflict"]) unless ids[key]==fingerprint
        next
      end
      ids[key]=fingerprint
      return report("quarantine",["event_environment_mismatch"]) unless e["environment"]=="testnet"
      return report("quarantine",["live_event_forbidden"]) if e["live"]==true
      normalized << {"client_order_id"=>id,"operation"=>op,"state"=>state,
        "idempotency_key"=>key,"event_digest"=>fingerprint}
    end
    report("conformance_review_ready",[],{"venue"=>x["manifest"]["venue"],
      "environment"=>"testnet","unique_event_count"=>normalized.length,
      "duplicate_replays_ignored"=>events.length-normalized.length,
      "normalized_events"=>normalized,"review_only"=>true})
  end
end

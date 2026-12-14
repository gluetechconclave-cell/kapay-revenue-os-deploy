#!/usr/bin/env ruby
# frozen_string_literal: true
require "json"
require "digest"
require "time"
module ACAT
  module FederatedRuntimeMesh
    VERSION=1
    FORBIDDEN=%w[credential_access secret_access identity_transfer trust_promotion production_mutation deployment_write financial_execution wallet_access fund_transfer route_execution permission_escalation].freeze
    CLASSIFICATIONS=%w[public internal restricted].freeze
    module_function
    def canonical(v)
      case v
      when Hash then v.keys.sort.each_with_object({}){|k,h|h[k]=canonical(v[k])}
      when Array then v.map{|x|canonical(x)}
      else v end
    end
    def hash(s); "sha256:#{Digest::SHA256.hexdigest(s)}"; end
    def time(s); Time.iso8601(s) if s.is_a?(String); rescue ArgumentError; nil; end
    def evaluate(input)
      e=input.fetch("event",{}); a=input.fetch("adapter",{}); p=input.fetch("policy",{}); r=[]; w=[]
      required=%w[event_id correlation_id idempotency_key source_satellite target_satellite capability payload payload_sha256 issued_at expires_at classification requested_scopes signature_attestation estimated_cost_units]
      missing=required.reject{|k|e.key?(k)}; r<<"missing_event_fields:#{missing.join(',')}" unless missing.empty?
      %w[adapter_id provider status].each{|k|r<<"adapter_#{k}_missing" if a[k].to_s.empty?}
      r<<"adapter_not_verified" unless a["status"]=="verified"
      r<<"adapter_target_mismatch" unless a["adapter_id"]==e["target_satellite"]
      payload=e["payload"]
      if payload.is_a?(String)
        r<<"payload_digest_mismatch" unless e["payload_sha256"]==hash(payload)
        r<<"payload_too_large" if payload.bytesize>(p["max_payload_bytes"].is_a?(Integer) ? p["max_payload_bytes"] : 65_536)
      else
        r<<"payload_must_be_canonical_string"
      end
      att=e["signature_attestation"].is_a?(Hash) ? e["signature_attestation"] : {}
      unless att["status"]=="verified" && !att["verifier_id"].to_s.empty? && att["verified_payload_sha256"]==e["payload_sha256"]
        r<<"signature_attestation_missing_or_invalid"
      end
      w<<"signature_verification_is_external_attestation_not_performed_by_offline_evaluator"
      now=time(input["evaluation_time"]); issued=time(e["issued_at"]); expires=time(e["expires_at"])
      r<<"invalid_or_missing_evaluation_time" unless now
      r<<"invalid_event_timestamps" unless issued && expires
      if now && issued && expires
        r<<"event_not_yet_valid" if issued>now
        r<<"event_expired" if expires<=now
        r<<"event_ttl_exceeds_policy" if expires-issued>(p["max_ttl_seconds"].is_a?(Integer) ? p["max_ttl_seconds"] : 300)
      end
      r<<"classification_unknown" unless CLASSIFICATIONS.include?(e["classification"])
      caps=a["capabilities"].is_a?(Array) ? a["capabilities"] : []
      r<<"capability_not_declared" unless caps.include?(e["capability"])
      scopes=e["requested_scopes"].is_a?(Array) ? e["requested_scopes"] : []
      forbidden=scopes&FORBIDDEN; r<<"forbidden_scope_requested:#{forbidden.join(',')}" unless forbidden.empty?
      allowed=a["allowed_scopes"].is_a?(Array) ? a["allowed_scopes"] : []
      extra=scopes-allowed; r<<"scope_not_authorized:#{extra.join(',')}" unless extra.empty?
      cost=e["estimated_cost_units"]; budget=p["max_cost_units"]
      if !budget.is_a?(Numeric) || !cost.is_a?(Numeric) || !cost.finite? || cost<0
        r<<"cost_unknown_or_invalid"
      elsif cost>budget
        r<<"cost_budget_exceeded"
      end
      %w[event_id correlation_id idempotency_key].each{|k|r<<"invalid_#{k}" if e[k].to_s.empty? || e[k].to_s.length>128}
      r<<"source_or_target_missing" if e["source_satellite"].to_s.empty? || e["target_satellite"].to_s.empty?
      decision= if forbidden.any? || r.include?("payload_digest_mismatch") || r.include?("signature_attestation_missing_or_invalid")
        "quarantine"
      elsif r.empty? then "eligible_for_shadow" else "hold" end
      report={"schema"=>"acat.federated_runtime_mesh","version"=>VERSION,"evaluation_time"=>input["evaluation_time"],"decision"=>decision,
        "event"=>{"event_id"=>e["event_id"],"correlation_id"=>e["correlation_id"],"idempotency_key"=>e["idempotency_key"],"source_satellite"=>e["source_satellite"],"target_satellite"=>e["target_satellite"],"capability"=>e["capability"],"payload_sha256"=>e["payload_sha256"]},
        "adapter"=>{"adapter_id"=>a["adapter_id"],"provider"=>a["provider"],"status"=>a["status"]},"cost"=>{"estimated_cost_units"=>cost,"max_cost_units"=>budget},
        "reasons"=>r,"warnings"=>w,"execution_boundary"=>{"network"=>false,"provider_calls"=>false,"credential_access"=>false,"database_writes"=>false,"production_mutations"=>false,"event_dispatch"=>false,"adapter_invocation"=>false},
        "authority"=>{"shadow_proposal_only"=>true,"human_review_required"=>true,"automatic_dispatch"=>false,"automatic_retry"=>false,"permission_escalation"=>false}}
      report["report_digest"]=Digest::SHA256.hexdigest(JSON.generate(canonical(report))).then{|h|"sha256:#{h}"}
      report
    end
  end
end
if $PROGRAM_NAME==__FILE__; puts JSON.pretty_generate(ACAT::FederatedRuntimeMesh.evaluate(JSON.parse(STDIN.read))); end

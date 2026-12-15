#!/usr/bin/env ruby
# frozen_string_literal: true
require "json"
require "digest"

module ACATFederatedRuntimeCoordination
  REQUIRED = %w[GitHub CloudflarePages CloudflareWorkers Supabase ExternalAI].freeze
  DIGEST = /\Asha256:[0-9a-f]{64}\z/i
  FORBIDDEN_SCOPES = ["*", "admin", "all", "root"].freeze
  SAFETY_FLAGS = %w[idempotency_supported cancellation_supported audit_supported independent_kill_switch].freeze
  module_function

  def canonical(v)
    case v
    when Hash then v.keys.sort.each_with_object({}) { |k,h| h[k]=canonical(v[k]) }
    when Array then v.map { |x| canonical(x) }
    else v
    end
  end

  def evaluate(input)
    holds=[]; quarantine=[]
    unless input.is_a?(Hash) && input["schema"]=="acat.federated-runtime-coordination" && input["version"]==1
      return report("quarantine",[],["invalid_contract_schema"],[])
    end
    adapters=input["adapters"]
    return report("quarantine",[],["adapters_must_be_array"],[]) unless adapters.is_a?(Array)
    ids=adapters.map { |a| a.is_a?(Hash) ? a["adapter_id"] : nil }
    quarantine << "duplicate_or_missing_adapter_identity" if ids.any? { |x| !x.is_a?(String) || x.empty? } || ids.uniq.length!=ids.length
    REQUIRED.each { |name| holds << "missing_required_adapter:#{name}" unless adapters.any? { |a| a.is_a?(Hash) && a["system"]==name } }
    adapters.each do |a|
      next unless a.is_a?(Hash)
      id=a["adapter_id"]
      quarantine << "invalid_system:#{id}" unless REQUIRED.include?(a["system"])
      quarantine << "invalid_adapter_state:#{id}" unless %w[declared ready degraded unavailable].include?(a["state"])
      holds << "adapter_not_operationally_verified:#{id}" unless a["state"]=="ready"
      %w[protocol_version schema_version].each do |k|
        quarantine << "invalid_#{k}:#{id}" unless a[k].is_a?(String) && !a[k].empty?
      end
      %w[schema_digest capability_digest trust_digest health_digest observatory_digest].each do |k|
        v=a[k]
        if v.nil? || v==""
          holds << "missing_#{k}:#{id}"
        elsif !v.is_a?(String) || !DIGEST.match?(v)
          quarantine << "invalid_#{k}:#{id}"
        end
      end
      ttl=a["evidence_ttl_seconds"]
      if ttl.nil?
        holds << "unknown_evidence_ttl:#{id}"
      elsif !ttl.is_a?(Integer) || ttl<1 || ttl>3600
        quarantine << "invalid_evidence_ttl:#{id}"
      end
      scopes=a["scopes"]
      if scopes.nil? || scopes==[]
        holds << "missing_scopes:#{id}"
      elsif !scopes.is_a?(Array) || scopes.any? { |s| !s.is_a?(String) || s.empty? || FORBIDDEN_SCOPES.include?(s) || s.include?("*") }
        quarantine << "invalid_or_escalated_scope:#{id}"
      end
      ceiling=a["classification_ceiling"]
      quarantine << "invalid_classification_ceiling:#{id}" unless %w[public internal confidential restricted].include?(ceiling)
      SAFETY_FLAGS.each do |flag|
        if a[flag].nil?
          holds << "unknown_safety_property:#{id}:#{flag}"
        elsif a[flag]!=true
          holds << "safety_property_not_confirmed:#{id}:#{flag}"
        end
      end
      holds << "human_review_required:#{id}" unless a["human_review_required"]==true
      age=a["evidence_age_seconds"]
      if !age.nil? && (!age.is_a?(Numeric) || age.negative?)
        quarantine << "invalid_evidence_age:#{id}"
      elsif age.nil?
        holds << "unknown_evidence_age:#{id}"
      elsif ttl.is_a?(Integer) && age>ttl
        holds << "stale_adapter_evidence:#{id}"
      end
    end
    decision=!quarantine.empty? ? "quarantine" : (!holds.empty? ? "hold" : "runtime_coordination_contract_coherent_for_human_review")
    report(decision,holds.uniq.sort,quarantine.uniq.sort,adapters)
  end

  def report(decision,holds,quarantine,adapters)
    body={
      "schema"=>"acat.federated-runtime-coordination-report","version"=>1,"decision"=>decision,
      "adapter_count"=>adapters.length,
      "declared_ready_count"=>adapters.count { |a| a.is_a?(Hash) && a["state"]=="ready" },
      "holds"=>holds,"quarantine_reasons"=>quarantine,
      "authority"=> {
        "network_accessed"=>false,"handshake_executed"=>false,"credentials_issued"=>false,
        "credentials_accessed"=>false,"provider_invoked"=>false,"task_dispatched"=>false,
        "event_dispatched"=>false,"memory_written"=>false,"database_written"=>false,
        "route_changed"=>false,"policy_changed"=>false,"trust_changed"=>false,
        "permissions_changed"=>false,"budget_changed"=>false,"remediation_executed"=>false,
        "merge_authorized"=>false,"deployment_authorized"=>false,"human_review_required"=>true
      }
    }
    body["report_digest"]="sha256:"+Digest::SHA256.hexdigest(JSON.generate(canonical(body)))
    body
  end
end

if $PROGRAM_NAME==__FILE__
  puts JSON.pretty_generate(ACATFederatedRuntimeCoordination.evaluate(JSON.parse(File.read(ARGV.fetch(0)))))
end

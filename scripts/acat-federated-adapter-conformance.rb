# frozen_string_literal: true
require "json"
require "digest"

module ACAT
  module FederatedAdapterConformance
    PLANES = %w[assistant_control_plane project_runtime_plane governance_plane].freeze
    CLASSIFICATIONS = %w[public internal confidential restricted].freeze
    COSTS = %w[free free_tier paid].freeze
    MUTATING = %w[write deploy message financial].freeze
    SECRET_KEYS = %w[api_key apikey token access_token refresh_token secret password private_key authorization credential credentials].freeze
    module_function

    def canonical(v)
      case v
      when Hash then v.keys.sort.each_with_object({}) { |k,o| o[k]=canonical(v[k]) }
      when Array then v.map { |x| canonical(x) }
      else v end
    end
    def digest(v); "sha256:#{Digest::SHA256.hexdigest(JSON.generate(canonical(v)))}"; end
    def valid_digest?(v); v.is_a?(String) && v.match?(/\Asha256:[0-9a-f]{64}\z/); end

    def secret_paths(value, path="$", found=[])
      case value
      when Hash
        value.each do |k,v|
          key=k.to_s.downcase.gsub(/[-\s]/,"_")
          found << "#{path}.#{k}" if SECRET_KEYS.include?(key)
          secret_paths(v,"#{path}.#{k}",found)
        end
      when Array
        value.each_with_index { |v,i| secret_paths(v,"#{path}[#{i}]",found) }
      end
      found
    end

    def report(id, decision, results, holds, quarantine)
      r={"schema"=>"acat.federated-adapter-conformance-report","version"=>1,"inventory_id"=>id,
        "decision"=>decision,"adapters"=>results.sort_by{|x|x["adapter_id"].to_s},
        "holds"=>holds.uniq.sort,"quarantine_reasons"=>quarantine.uniq.sort,
        "authority"=>{"provider_invoked"=>false,"credentials_accessed"=>false,"token_minted"=>false,
          "scopes_granted"=>false,"webhook_activated"=>false,"event_dispatched"=>false,
          "database_written"=>false,"route_changed"=>false,"production_mutation"=>false,
          "execution_authorized"=>false,"human_approval_required"=>true},
        "limitations"=>["offline contract comparison only; provider state is not independently probed",
          "digest references do not prove business truth or cryptographic provenance",
          "no runtime enforcement, credential isolation or durable idempotency is implemented"]}
      r["report_digest"]=digest(r);r
    end

    def evaluate(input)
      return report(nil,"quarantine",[],[],["input_not_object"]) unless input.is_a?(Hash)
      m=input["manifest"].is_a?(Hash) ? input["manifest"] : {}
      adapters=input["adapters"].is_a?(Array) ? input["adapters"] : []
      q=[];h=[];results=[]
      secrets=secret_paths(input)
      q << "secret_bearing_fields:#{secrets.sort.join(',')}" unless secrets.empty?
      id=m["inventory_id"]
      q << "inventory_id_invalid" unless id.is_a?(String)&&id.match?(/\A[a-zA-Z0-9:_-]{3,120}\z/)
      q << "policy_digest_invalid" unless valid_digest?(m["policy_digest"])
      q << "observation_timestamp_invalid" unless m["observed_at"].is_a?(Integer)&&m["observed_at"]>0
      q << "freshness_limit_invalid" unless m["max_age_seconds"].is_a?(Integer)&&m["max_age_seconds"].between?(1,604800)
      q << "environment_invalid" unless %w[development preview production].include?(m["environment"])
      q << "paid_approval_flag_invalid" unless [true,false].include?(m["paid_actions_approved"])
      q << "adapters_missing" if adapters.empty?
      ids=adapters.map{|a|a.is_a?(Hash) ? a["adapter_id"] : nil}
      q << "adapter_ids_invalid_or_duplicate" if ids.any?{|x|!x.is_a?(String)||x.empty?}||ids.uniq.length!=ids.length
      adapters.each do |a|
        next unless a.is_a?(Hash)
        aid=a["adapter_id"]
        q << "provider_identity_invalid:#{aid}" unless a["provider"].is_a?(String)&&!a["provider"].empty?
        q << "adapter_version_invalid:#{aid}" unless a["contract_version"].is_a?(String)&&!a["contract_version"].empty?
        q << "runtime_plane_invalid:#{aid}" unless PLANES.include?(a["runtime_plane"])
        q << "classification_invalid:#{aid}" unless CLASSIFICATIONS.include?(a["data_classification"])
        q << "cost_class_invalid:#{aid}" unless COSTS.include?(a["cost_class"])
        q << "scope_contract_invalid:#{aid}" unless a["declared_scopes"].is_a?(Array)&&a["observed_scopes"].is_a?(Array)
        q << "capability_contract_invalid:#{aid}" unless a["declared_capabilities"].is_a?(Array)&&a["observed_capabilities"].is_a?(Array)
        q << "operation_classes_invalid:#{aid}" unless a["operation_classes"].is_a?(Array)&&a["operation_classes"].all?{|x|MUTATING.include?(x)||x=="read"}
        q << "evidence_digest_invalid:#{aid}" unless valid_digest?(a["evidence_digest"])
        q << "evidence_age_invalid:#{aid}" unless a["evidence_age_seconds"].is_a?(Integer)&&a["evidence_age_seconds"]>=0
        q << "idempotency_contract_invalid:#{aid}" unless [true,false].include?(a["idempotency_supported"])
        q << "audit_contract_invalid:#{aid}" unless [true,false].include?(a["audit_supported"])
        q << "approval_contract_invalid:#{aid}" unless [true,false].include?(a["human_approval_required"])
      end
      return report(id,"quarantine",[],[],q) unless q.empty?

      adapters.each do |a|
        aid=a["adapter_id"];findings=[]
        declared=a["declared_scopes"];observed=a["observed_scopes"]
        caps=a["declared_capabilities"];observed_caps=a["observed_capabilities"]
        findings << "wildcard_scope_denied" if (declared+observed).any?{|s|s=="*"||s.to_s.include?("*")}
        findings << "undeclared_scope_observed" unless (observed-declared).empty?
        findings << "undeclared_capability_observed" unless (observed_caps-caps).empty?
        findings << "classification_escalation" if CLASSIFICATIONS.index(a["data_classification"]) > CLASSIFICATIONS.index(a["max_classification"])
        findings << "runtime_plane_mismatch" if a["runtime_plane"]!=a["observed_runtime_plane"]
        findings << "environment_mismatch" if a["environment"]!=m["environment"]
        findings << "evidence_stale" if a["evidence_age_seconds"]>m["max_age_seconds"]
        findings << "provider_not_active" unless a["status"]=="active"
        findings << "paid_capability_not_approved" if a["cost_class"]=="paid"&&!m["paid_actions_approved"]
        mutating=!(a["operation_classes"]&MUTATING).empty?
        findings << "human_approval_missing_for_mutation" if mutating&&!a["human_approval_required"]
        findings << "audit_missing_for_mutation" if mutating&&!a["audit_supported"]
        findings << "idempotency_missing_for_financial" if a["operation_classes"].include?("financial")&&!a["idempotency_supported"]
        findings << "idempotency_missing_for_write" if a["operation_classes"].include?("write")&&!a["idempotency_supported"]
        findings << "timeout_invalid" unless a["timeout_ms"].is_a?(Integer)&&a["timeout_ms"].between?(1,300000)
        if findings.any?{|x|%w[wildcard_scope_denied undeclared_scope_observed undeclared_capability_observed classification_escalation].include?(x)}
          q.concat(findings.map{|x|"#{aid}:#{x}"})
        elsif !findings.empty?
          h.concat(findings.map{|x|"#{aid}:#{x}"})
        end
        results << {"adapter_id"=>aid,"provider"=>a["provider"],"runtime_plane"=>a["runtime_plane"],
          "status"=>findings.empty? ? "contract_conformant_for_human_review" : "hold",
          "findings"=>findings.sort,"evidence_digest"=>a["evidence_digest"]}
      end
      decision=!q.empty? ? "quarantine" : (!h.empty? ? "hold" : "adapter_conformance_ready_for_human_review")
      report(id,decision,results,h,q)
    end
  end
end

if $PROGRAM_NAME==__FILE__
  puts JSON.pretty_generate(ACAT::FederatedAdapterConformance.evaluate(JSON.parse(File.read(ARGV.fetch(0)))))
end

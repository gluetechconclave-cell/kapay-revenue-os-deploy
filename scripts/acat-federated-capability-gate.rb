# frozen_string_literal: true
require "json"
require "digest"
require "time"
module ACAT
  module CapabilityRequestGate
    module_function
    DIGEST=/\Asha256:[0-9a-f]{64}\z/
    ID=/\A[a-zA-Z0-9][a-zA-Z0-9._:-]{0,127}\z/
    SCOPES=%w[
      github:contents:read github:pull_requests:read github:pull_requests:create_draft
      cloudflare:pages:read cloudflare:workers:read
      supabase:metadata:read supabase:database:read
      external_ai:inference:invoke
    ].freeze
    WRITE_SCOPES=%w[github:pull_requests:create_draft].freeze
    DENIED_ACTIONS=%w[merge deploy production_write delete rotate_secret issue_credential expand_authority financial_transaction].freeze
    def canonical(v)
      v.is_a?(Hash) ? v.keys.sort.each_with_object({}){|k,o|o[k]=canonical(v[k])} : (v.is_a?(Array) ? v.map{|x|canonical(x)} : v)
    end
    def digest(v); "sha256:#{Digest::SHA256.hexdigest(JSON.generate(canonical(v)))}"; end
    def valid_id?(v); v.is_a?(String)&&v.match?(ID); end
    def valid_digest?(v); v.is_a?(String)&&v.match?(DIGEST); end
    def report(decision,id,holds,denials,checks)
      r={"schema"=>"acat.federated-capability-review","version"=>1,"request_id"=>id,"decision"=>decision,
        "checks"=>checks,"holds"=>holds.uniq.sort,"denials"=>denials.uniq.sort,
        "capability_contract"=>{"least_privilege"=>true,"credential_issued"=>false,"token_minted"=>false,"provider_invoked"=>false,"request_executed"=>false,"human_approval_required_for_write"=>true},
        "authority"=>{"credential_access"=>false,"scope_granted"=>false,"provider_invoked"=>false,"task_dispatched"=>false,"memory_written"=>false,"database_written"=>false,"runtime_route_changed"=>false,"trust_changed"=>false,"permissions_changed"=>false,"budget_changed"=>false,"production_mutation"=>false},
        "audit"=>{"correlation_id"=>id,"secret_material_recorded"=>false,"decision_digest_excludes_secrets"=>true},
        "limitations"=>["Offline policy review only; no credential, token or capability is issued.","Adapter identity, policy pins, revocation evidence and human approval are supplied claims unless independently verified.","A review-eligible request is not authorization to invoke a provider.","Enforcement requires a separate runtime broker, short-lived scoped credentials, atomic revocation and tamper-evident audit."]}
      r["report_digest"]=digest(r);r
    end
    def evaluate(x)
      x=x.is_a?(Hash) ? x : {};req=x["request"].is_a?(Hash) ? x["request"] : {};pol=x["policy"].is_a?(Hash) ? x["policy"] : {};ap=req["approval"].is_a?(Hash) ? req["approval"] : {}
      holds=[];denials=[];checks={}
      id=req["request_id"];denials<<"request_identity_invalid" unless valid_id?(id)
      %w[subject_id adapter_id resource action purpose audience].each{|k|holds<<"#{k}_missing" unless valid_id?(req[k])}
      denials<<"action_forbidden" if DENIED_ACTIONS.include?(req["action"])
      requested=req["requested_scopes"].is_a?(Array) ? req["requested_scopes"] : []
      allowed=pol["allowed_scopes"].is_a?(Array) ? pol["allowed_scopes"] : []
      holds<<"requested_scopes_missing" if requested.empty?
      denials<<"unknown_or_wildcard_scope" if requested.any?{|s|!SCOPES.include?(s)||s.to_s.include?("*")}
      denials<<"scope_outside_policy" unless (requested-allowed).empty?
      denials<<"duplicate_scope" if requested.uniq.length!=requested.length
      checks["scope_subset_of_policy"]=(requested-allowed).empty? && requested.uniq.length==requested.length
      %w[policy_digest revocation_snapshot_digest].each{|k|holds<<"#{k}_invalid" unless valid_digest?(pol[k])}
      begin
        issued=Time.iso8601(req["issued_at"]);expires=Time.iso8601(req["expires_at"])
        ttl=expires-issued
        holds<<"capability_ttl_invalid" unless ttl.positive? && ttl<=3600 && issued<=expires
      rescue StandardError
        holds<<"capability_time_invalid"
      end
      checks["short_lived_request"]=!holds.any?{|h|h.start_with?("capability_")}
      budget=req["budget"].is_a?(Hash) ? req["budget"] : {}
      %w[max_calls max_cost_microunits].each{|k|holds<<"budget_#{k}_invalid" unless budget[k].is_a?(Integer)&&budget[k]>=0}
      holds<<"policy_budget_missing" unless pol["budget_ceiling"].is_a?(Hash)
      if pol["budget_ceiling"].is_a?(Hash)
        %w[max_calls max_cost_microunits].each{|k|denials<<"budget_exceeds_policy" unless budget[k].is_a?(Integer)&&pol["budget_ceiling"][k].is_a?(Integer)&&budget[k]<=pol["budget_ceiling"][k]}
      end
      checks["budget_within_ceiling"]=!denials.include?("budget_exceeds_policy")
      holds<<"adapter_audience_mismatch" unless req["audience"]==pol["adapter_audience"]
      if (requested&WRITE_SCOPES).any?
        holds<<"human_approval_missing" unless ap["approved"]==true && valid_id?(ap["reviewer_id"]) && valid_id?(ap["decision_id"]) && valid_digest?(ap["evidence_digest"])
      end
      denials<<"approval_explicitly_rejected" if ap["approved"]==false
      holds<<"purpose_not_allowlisted" unless pol["allowed_purposes"].is_a?(Array)&&pol["allowed_purposes"].include?(req["purpose"])
      decision=denials.any? ? "deny" : (holds.any? ? "hold" : "capability_request_eligible_for_human_review")
      report(decision,id,holds,denials,checks)
    rescue StandardError=>e
      report("deny",nil,["evaluation_error:#{e.class.name}"],["malformed_request"],{})
    end
  end
end
if $PROGRAM_NAME==__FILE__
  puts JSON.pretty_generate(ACAT::CapabilityRequestGate.evaluate(JSON.parse(File.read(ARGV.fetch(0)))))
end

# frozen_string_literal: true
require "json"; require "digest"; require "time"
module ACAT
 module FederatedCognitiveInteroperability
  VERSION=1
  CLASSIFICATIONS=%w[public internal confidential restricted].freeze
  FORBIDDEN_KEYS=%w[credential access_token refresh_token secret password private_key executable_code shell_command sql command].freeze
  module_function
  def canonical(v);case v;when Hash then v.keys.sort.each_with_object({}){|k,o|o[k]=canonical(v[k])};when Array then v.map{|x|canonical(x)};else v end;end
  def json(v);JSON.generate(canonical(v));end
  def digest(v); "sha256:#{Digest::SHA256.hexdigest(v.is_a?(String) ? v : json(v))}";end
  def valid_digest?(v);v.is_a?(String)&&v.match?(/\Asha256:[0-9a-f]{64}\z/);end
  def rank(v);CLASSIFICATIONS.index(v);end
  def forbidden?(v);case v;when Hash then v.any?{|k,x|FORBIDDEN_KEYS.include?(k.to_s.downcase)||forbidden?(x)};when Array then v.any?{|x|forbidden?(x)};else false end;end
  def report(decision,count,holds,bad,corr)
   r={"schema"=>"acat.federated-cognitive-interoperability-report","version"=>1,"decision"=>decision,"correlation_id"=>corr,"evidence_reference_count"=>count,"holds"=>holds,"quarantine_reasons"=>bad,"authority"=>{"provider_invocation"=>false,"task_execution"=>false,"event_dispatch"=>false,"memory_write"=>false,"skill_promotion"=>false,"trust_change"=>false,"permission_change"=>false,"production_mutation"=>false,"human_approval_required"=>true},"limitations"=>["offline_contract_validation_only","signature_verified_is_an_external_assertion_not_cryptographic_verification","evidence_expiry_is_not_compared_to_a_live_clock","no_provider_or_runtime_connectivity_is_established","coherent_exchange_grants_no_execution_authority"]}
   r["report_digest"]=digest(r);r
  end
  def evaluate(i)
   return report("quarantine",0,[],["input_not_object"],nil) unless i.is_a?(Hash)
   h=[];b=[]
   b << "unsupported_protocol_version" unless i["protocol"]=="acat.federated_cognitive_interoperability"&&i["protocol_version"]==1
   %w[exchange_id correlation_id idempotency_key].each{|f|b << "#{f}_missing" unless i[f].is_a?(String)&&!i[f].strip.empty?}
   t=i["task"].is_a?(Hash) ? i["task"] : {};rq=i["requester"].is_a?(Hash) ? i["requester"] : {};p=i["provider"].is_a?(Hash) ? i["provider"] : {};q=i["request"].is_a?(Hash) ? i["request"] : {};c=i["capability"].is_a?(Hash) ? i["capability"] : {};s=i["response"].is_a?(Hash) ? i["response"] : {}
   %w[task_id capability].each{|f|b << "task_#{f}_missing" unless t[f].is_a?(String)&&!t[f].empty?}
   b << "task_revision_invalid" unless t["revision"].is_a?(Integer)&&t["revision"]>=0
   scopes=t["required_scopes"];b << "task_scopes_invalid" unless scopes.is_a?(Array)&&scopes.all?{|x|x.is_a?(String)&&!x.empty?}&&scopes.uniq==scopes
   tc=t["data_classification"];b << "task_classification_invalid" unless rank(tc)
   b << "requester_satellite_id_invalid" unless rq["satellite_id"].is_a?(String)&&!rq["satellite_id"].empty?
   b << "requester_contract_digest_invalid" unless valid_digest?(rq["contract_digest"])
   %w[satellite_id adapter_version].each{|f|b << "provider_#{f}_invalid" unless p[f].is_a?(String)&&!p[f].empty?}
   b << "provider_contract_digest_invalid" unless valid_digest?(p["contract_digest"])
   b << "request_digest_invalid" unless valid_digest?(q["digest"])
   b << "request_digest_mismatch" if valid_digest?(q["digest"])&&q["digest"]!=digest(q.reject{|k,_|k=="digest"})
   b << "request_correlation_mismatch" unless q["correlation_id"]==i["correlation_id"]
   b << "request_task_mismatch" unless q["task_id"]==t["task_id"]&&q["task_revision"]==t["revision"]
   b << "capability_plan_digest_invalid" unless valid_digest?(c["plan_digest"])
   b << "capability_plan_digest_mismatch" if valid_digest?(c["plan_digest"])&&c["plan_digest"]!=digest(c.reject{|k,_|k=="plan_digest"})
   b << "capability_mismatch" unless c["capability"]==t["capability"]
   b << "capability_scopes_mismatch" unless c["scopes"]==scopes
   b << "capability_provider_mismatch" unless c["provider_id"]==p["satellite_id"]
   b << "capability_execution_not_disabled" unless c["execution_status"]=="not_executed"
   b << "capability_provider_invocation_detected" unless c["provider_invoked"]==false
   b << "response_state_invalid" unless %w[proposed completed_for_review rejected].include?(s["state"])
   b << "response_task_mismatch" unless s["task_id"]==t["task_id"]&&s["task_revision"]==t["revision"]
   b << "response_correlation_mismatch" unless s["correlation_id"]==i["correlation_id"]
   b << "response_request_digest_mismatch" unless s["request_digest"]==q["digest"]
   b << "response_provider_mismatch" unless s["provider_id"]==p["satellite_id"]
   b << "response_digest_invalid" unless valid_digest?(s["digest"])
   b << "response_digest_mismatch" if valid_digest?(s["digest"])&&s["digest"]!=digest(s.reject{|k,_|k=="digest"})
   ev=s["evidence_refs"].is_a?(Array) ? s["evidence_refs"] : [];h << "evidence_references_missing" if ev.empty?;ids=[]
   ev.each_with_index do |e,n|
    unless e.is_a?(Hash);b << "evidence_reference_invalid:#{n}";next;end
    id=e["evidence_id"];b << "evidence_id_invalid:#{n}" unless id.is_a?(String)&&!id.empty?
    b << "duplicate_evidence_id:#{id}" if id.is_a?(String)&&ids.include?(id);ids << id if id.is_a?(String)
    b << "evidence_digest_invalid:#{n}" unless valid_digest?(e["digest"])
    b << "evidence_source_missing:#{n}" unless e["source"].is_a?(String)&&!e["source"].empty?
    b << "evidence_provider_mismatch:#{n}" unless e["provider_id"]==p["satellite_id"]
    begin;Time.iso8601(e["observed_at"].to_s);rescue ArgumentError,TypeError;b << "evidence_timestamp_invalid:#{n}";end
    b << "evidence_signature_not_verified:#{n}" unless e["signature_verified"]==true
    er=rank(e["classification"]);b << "evidence_classification_invalid:#{n}" unless er
    b << "evidence_classification_exceeds_task:#{n}" if er&&rank(tc)&&er>rank(tc)
    h << "evidence_expiry_missing:#{n}" unless e["expires_at"].is_a?(String)
    begin;Time.iso8601(e["expires_at"].to_s);rescue ArgumentError,TypeError;h << "evidence_expiry_invalid:#{n}";end
   end
   h << "human_review_required" unless s["state"]=="rejected"
   h << "approval_record_missing" unless valid_digest?(s["review_record_digest"])
   b << "forbidden_sensitive_or_executable_field" if forbidden?(i)
   report(b.any? ? "quarantine" : h.any? ? "hold" : "exchange_coherent_for_human_review",ev.length,h.uniq.sort,b.uniq.sort,i["correlation_id"])
  end
 end
end
if $PROGRAM_NAME==__FILE__;puts JSON.pretty_generate(ACAT::FederatedCognitiveInteroperability.evaluate(JSON.parse(File.read(ARGV.fetch(0)))));end

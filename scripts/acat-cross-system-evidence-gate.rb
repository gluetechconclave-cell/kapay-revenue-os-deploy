# frozen_string_literal: true
require "json"
require "digest"
require "time"
module ACAT
  module EvidenceExchangeGate
    module_function
    DIGEST=/\Asha256:[0-9a-f]{64}\z/
    ID=/\A[a-zA-Z0-9][a-zA-Z0-9._:-]{0,127}\z/
    TYPES=%w[evidence.claim.updated task.review.completed skill.review.proposed capability.review.completed runtime.attestation.observed knowledge.admission.reviewed].freeze
    CLASSIFICATIONS=%w[public internal restricted].freeze
    FORBIDDEN=%w[credentials secrets api_key api_keys tokens passwords private_keys access_token refresh_token raw_payload raw_evidence personal_data email phone address].freeze
    def canon(v);v.is_a?(Hash) ? v.keys.sort.each_with_object({}){|k,o|o[k]=canon(v[k])} : (v.is_a?(Array) ? v.map{|x|canon(x)} : v);end
    def digest(v);"sha256:#{Digest::SHA256.hexdigest(JSON.generate(canon(v)))}";end
    def id?(v);v.is_a?(String)&&v.match?(ID);end
    def dg?(v);v.is_a?(String)&&v.match?(DIGEST);end
    def forbidden(v,path="event",out=[]);case v;when Hash;v.each{|k,x|out<<"#{path}.#{k}" if FORBIDDEN.include?(k.to_s.downcase.gsub(/[^a-z0-9_]/,""));forbidden(x,"#{path}.#{k}",out)};when Array;v.each_with_index{|x,i|forbidden(x,"#{path}[#{i}]",out)};end;out;end
    def report(dec,id,h,q,c)
      r={"schema"=>"acat.cross-system-evidence-review","version"=>1,"event_id"=>id,"decision"=>dec,"checks"=>c,"holds"=>h.uniq.sort,"quarantine_reasons"=>q.uniq.sort,
       "transport_contract"=>{"event_dispatched"=>false,"event_persisted"=>false,"provider_invoked"=>false,"memory_written"=>false,"database_written"=>false,"replay_guard_atomic"=>false,"offline_review_only"=>true},
       "authority"=>{"task_dispatched"=>false,"provider_invoked"=>false,"memory_written"=>false,"database_written"=>false,"runtime_route_changed"=>false,"trust_changed"=>false,"permissions_changed"=>false,"budget_changed"=>false,"production_mutation"=>false},
       "limitations"=>["Offline envelope validation only; no message bus, delivery, persistence or atomic replay consumption.","Sequence floors and seen identifiers are supplied snapshots, not globally consistent state.","Digests bind supplied fields but do not prove source identity, truth or organizational independence.","Payload content is intentionally excluded; downstream services must independently enforce data minimization and access controls."]}
      r["report_digest"]=digest(r);r
    end
    def evaluate(x)
      x=x.is_a?(Hash) ? x : {};e=x["event"].is_a?(Hash) ? x["event"] : {};p=x["policy"].is_a?(Hash) ? x["policy"] : {}
      h=[];q=[];c={};id=e["event_id"]
      q<<"event_identity_invalid" unless id?(id)
      %w[event_type source target correlation_id idempotency_key schema_version].each{|k|h<<"#{k}_missing" unless id?(e[k])}
      q<<"event_type_not_allowlisted" unless TYPES.include?(e["event_type"])&&Array(p["allowed_event_types"]).include?(e["event_type"])
      q<<"source_not_allowlisted" unless Array(p["allowed_sources"]).include?(e["source"])
      q<<"target_not_allowlisted" unless Array(p["allowed_targets"]).include?(e["target"])
      q<<"forbidden_payload_field" unless forbidden(e).empty?
      q<<"duplicate_event_id" if Array(p["seen_event_ids"]).include?(id)
      q<<"duplicate_idempotency_key" if Array(p["seen_idempotency_keys"]).include?(e["idempotency_key"])
      seq=e["sequence"];floor=p["sequence_floor"].is_a?(Hash) ? p["sequence_floor"][e["source"]] : nil
      h<<"sequence_or_floor_missing" unless seq.is_a?(Integer)&&seq>0&&floor.is_a?(Integer)
      q<<"sequence_rollback_or_replay" if seq.is_a?(Integer)&&floor.is_a?(Integer)&&seq<=floor
      %w[payload_digest provenance_digest capability_review_digest].each{|k|h<<"#{k}_invalid" unless dg?(e[k])}
      cls=e["classification"];h<<"classification_invalid" unless CLASSIFICATIONS.include?(cls)
      rank={"public"=>0,"internal"=>1,"restricted"=>2};max=p["max_classification"];q<<"classification_exceeds_policy" if rank[cls]&&rank[max]&&rank[cls]>rank[max]
      begin
        emitted=Time.iso8601(e["emitted_at"]);expires=Time.iso8601(e["expires_at"]);ttl=expires-emitted
        h<<"event_ttl_invalid" unless ttl.positive?&&ttl<=86_400
      rescue StandardError
        h<<"event_time_invalid"
      end
      h<<"schema_version_unsupported" unless e["schema_version"]=="1.0"
      c["source_target_allowlisted"]=q.none?{|v|v.start_with?("source_")||v.start_with?("target_")}
      c["digest_references_valid"]=h.none?{|v|v.end_with?("_invalid")&&v.include?("digest")}
      decision=q.any? ? "quarantine" : (h.any? ? "hold" : "evidence_event_eligible_for_human_review")
      report(decision,id,h,q,c)
    rescue StandardError=>err
      report("quarantine",nil,["evaluation_error:#{err.class.name}"],["malformed_event"],{})
    end
  end
end
if $PROGRAM_NAME==__FILE__;puts JSON.pretty_generate(ACAT::EvidenceExchangeGate.evaluate(JSON.parse(File.read(ARGV.fetch(0)))));end

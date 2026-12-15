#!/usr/bin/env ruby
# frozen_string_literal: true
require "json"
require "digest"
module ACATFederatedMemoryConsolidation
  TYPES=%w[observation claim hypothesis decision strategy outcome correction].freeze
  CLASSES=%w[public internal confidential restricted].freeze
  DIGEST=/\Asha256:[0-9a-f]{64}\z/i
  module_function
  def canonical(v)
    case v
    when Hash then v.keys.sort.each_with_object({}){|k,h|h[k]=canonical(v[k])}
    when Array then v.map{|x|canonical(x)}
    else v end
  end
  def report(decision,holds,quarantine,stats)
    body={"schema"=>"acat.federated-memory-consolidation-report","version"=>1,"decision"=>decision,"holds"=>holds.uniq.sort,"quarantine_reasons"=>quarantine.uniq.sort,"statistics"=>stats,
      "authority"=>{"network_accessed"=>false,"provider_invoked"=>false,"task_dispatched"=>false,"memory_written"=>false,"database_written"=>false,"vector_store_written"=>false,"automatic_deletion"=>false,"automatic_fact_promotion"=>false,"human_review_required"=>true}}
    body["report_digest"]="sha256:"+Digest::SHA256.hexdigest(JSON.generate(canonical(body)));body
  end
  def evaluate(x,now: Time.now.utc.iso8601)
    h=[];q=[]
    return report("quarantine",[],["invalid_contract_schema"],{}) unless x.is_a?(Hash)&&x["schema"]=="acat.federated-memory-consolidation"&&x["version"]==1
    records=x["records"]
    return report("quarantine",[],["records_must_be_nonempty_array"],{}) unless records.is_a?(Array)&&!records.empty?
    ids=records.filter_map{|r|r.is_a?(Hash) ? r["record_id"] : nil}
    q<<"duplicate_record_ids" unless ids.uniq.length==ids.length
    known=ids.to_h{|id|[id,true]}
    stale=0;conflicts=0
    records.each_with_index do |r,i|
      unless r.is_a?(Hash);q<<"record_#{i}_not_object";next;end
      id=r["record_id"]
      q<<"record_#{i}_invalid_id" unless id.is_a?(String)&&!id.empty?
      q<<"record_#{i}_unsupported_type" unless TYPES.include?(r["record_type"])
      q<<"record_#{i}_invalid_classification" unless CLASSES.include?(r["classification"])
      q<<"record_#{i}_invalid_source" unless r["source_satellite"].is_a?(String)&&!r["source_satellite"].empty?
      q<<"record_#{i}_invalid_provenance_digest" unless r["provenance_digest"].is_a?(String)&&DIGEST.match?(r["provenance_digest"])
      ev=r["evidence_ids"]
      h<<"record_#{i}_missing_evidence" unless ev.is_a?(Array)&&!ev.empty?
      q<<"record_#{i}_duplicate_evidence_ids" if ev.is_a?(Array)&&ev.uniq.length!=ev.length
      conf=r["confidence"]
      if !conf.is_a?(Numeric)||!conf.finite?
        h<<"record_#{i}_confidence_unknown"
      elsif conf<0||conf>1
        q<<"record_#{i}_confidence_out_of_range"
      end
      begin
        event=Time.iso8601(r.fetch("event_time"));captured=Time.iso8601(r.fetch("captured_at"))
        q<<"record_#{i}_event_after_capture" if event>captured
        q<<"record_#{i}_capture_in_future" if captured>Time.iso8601(now)+300
      rescue KeyError,ArgumentError
        q<<"record_#{i}_invalid_timestamp"
      end
      if r["valid_until"]
        begin
          if Time.iso8601(r["valid_until"])<Time.iso8601(now);stale+=1;h<<"record_#{i}_stale_requires_review";end
        rescue ArgumentError
          q<<"record_#{i}_invalid_valid_until"
        end
      end
      %w[supersedes conflicts_with].each do |k|
        refs=r[k]||[]
        unless refs.is_a?(Array)
          q<<"record_#{i}_invalid_#{k}_references";next
        end
        refs.each do |ref|
          q<<"record_#{i}_self_reference_#{k}" if ref==id
          h<<"record_#{i}_unresolved_#{k}" unless known[ref]
          if k=="conflicts_with"&&known[ref]
            conflicts+=1
            h<<"record_#{i}_declared_conflict_requires_review"
          end
        end
      end
      h<<"record_#{i}_retention_review_missing" unless r["retention_reviewed"]==true
      h<<"record_#{i}_privacy_review_missing" unless r["privacy_reviewed"]==true
    end
    stats={"record_count"=>records.length,"stale_record_count"=>stale,"declared_conflict_edges"=>conflicts}
    decision=q.any? ? "quarantine" : (h.any? ? "hold" : "memory_consolidation_proposal_ready_for_human_review")
    report(decision,h,q,stats)
  end
end
if $PROGRAM_NAME==__FILE__
  require "time"
  puts JSON.pretty_generate(ACATFederatedMemoryConsolidation.evaluate(JSON.parse(File.read(ARGV.fetch(0)))))
end

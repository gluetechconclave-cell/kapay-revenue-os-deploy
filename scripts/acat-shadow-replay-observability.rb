#!/usr/bin/env ruby
# frozen_string_literal: true
require "json"; require "digest"; require "time"
module ACAT
 module ShadowReplayObservability
  module_function
  def canonical(v); case v; when Hash then v.keys.sort.each_with_object({}){|k,h|h[k]=canonical(v[k])}; when Array then v.map{|x|canonical(x)}; else v end; end
  def sha(s); "sha256:#{Digest::SHA256.hexdigest(s)}"; end
  def tm(s); Time.iso8601(s) if s.is_a?(String); rescue ArgumentError; nil; end
  def evaluate(input)
   now=tm(input["evaluation_time"]); reasons=[]; warnings=[]
   reasons<<"invalid_evaluation_time" unless now
   ledger=input["ledger"].is_a?(Array) ? input["ledger"] : []; events=input["events"].is_a?(Array) ? input["events"] : []; traces=input["traces"].is_a?(Array) ? input["traces"] : []; seen={}
   ledger.each{|x|k=x["idempotency_key"].to_s; if k.empty?||x["payload_sha256"].to_s.empty?;reasons<<"invalid_ledger_entry";elsif seen.key?(k)&&seen[k]!=x["payload_sha256"];reasons<<"ledger_conflict:#{k}";else;seen[k]=x["payload_sha256"];end}
   results=events.map do |e|
    er=[];%w[event_id correlation_id idempotency_key payload_sha256].each{|k|er<<"missing_#{k}" if e[k].to_s.empty?}
    issued=tm(e["issued_at"]);expires=tm(e["expires_at"]);er<<"invalid_event_timestamps" unless issued&&expires
    if now&&issued&&expires;er<<"event_not_yet_valid" if issued>now;er<<"event_expired" if expires<=now;end
    er<<"payload_digest_mismatch" unless e["payload"].is_a?(String)&&e["payload_sha256"]==sha(e["payload"])
    key=e["idempotency_key"].to_s;prior=seen[key]
    if !prior.nil?&&prior!=e["payload_sha256"];er<<"idempotency_key_payload_conflict";disp="quarantine"
    elsif !er.empty?;disp="hold"
    elsif !prior.nil?;disp="duplicate_suppressed"
    else;disp="replay_candidate";seen[key]=e["payload_sha256"];end
    {"event_id"=>e["event_id"],"correlation_id"=>e["correlation_id"],"idempotency_key"=>e["idempotency_key"],"payload_sha256"=>e["payload_sha256"],"disposition"=>disp,"reasons"=>er}
   end
   span_ids={};traces.each do |s|
    id=s["span_id"].to_s;reasons<<"trace_span_id_missing" if id.empty?;reasons<<"duplicate_trace_span_id:#{id}" if !id.empty?&&span_ids[id];span_ids[id]=true unless id.empty?
    reasons<<"trace_correlation_id_missing" if s["correlation_id"].to_s.empty?;reasons<<"trace_satellite_missing" if s["satellite_id"].to_s.empty?
    d=s["duration_ms"];reasons<<"invalid_trace_duration" unless d.is_a?(Numeric)&&d.finite?&&d>=0
   end
   ec=events.map{|e|e["correlation_id"]}.compact.uniq;tc=traces.map{|s|s["correlation_id"]}.compact.uniq;missing=ec-tc;warnings<<"events_without_trace_spans:#{missing.join(',')}" unless missing.empty?
   m=input["metrics"].is_a?(Hash) ? input["metrics"] : {}; delta=->(a,b){a.is_a?(Numeric)&&b.is_a?(Numeric) ? a-b : nil}
   comparison={"cost_delta_units"=>delta.call(m["actual_cost_units"],m["estimated_cost_units"]),"latency_delta_ms"=>delta.call(m["actual_latency_ms"],m["estimated_latency_ms"]),"measurement_status"=>%w[actual_cost_units estimated_cost_units actual_latency_ms estimated_latency_ms].all?{|k|m[k].is_a?(Numeric)} ? "measured" : "incomplete"}
   dispositions=results.map{|x|x["disposition"]};decision=(reasons.any?||dispositions.include?("quarantine")||dispositions.include?("hold")) ? "hold" : "shadow_report_only"
   report={"schema"=>"acat.shadow_replay_observability","version"=>1,"evaluation_time"=>input["evaluation_time"],"decision"=>decision,"events"=>results,"trace_summary"=>{"span_count"=>traces.length,"correlation_ids"=>tc.sort,"missing_trace_correlations"=>missing.sort},"metrics_comparison"=>comparison,"ledger_summary"=>{"input_entries"=>ledger.length,"unique_keys"=>seen.length},"warnings"=>warnings,"reasons"=>reasons,"execution_boundary"=>{"event_replay"=>false,"event_dispatch"=>false,"provider_calls"=>false,"network"=>false,"database_writes"=>false,"side_effects"=>false,"production_mutations"=>false},"authority"=>{"report_only"=>true,"human_review_required"=>true,"automatic_retry"=>false,"automatic_ledger_commit"=>false,"automatic_isolation"=>false}}
   report["report_digest"]=sha(JSON.generate(canonical(report)));report
  end
 end
end
if $PROGRAM_NAME==__FILE__;puts JSON.pretty_generate(ACAT::ShadowReplayObservability.evaluate(JSON.parse(STDIN.read)));end

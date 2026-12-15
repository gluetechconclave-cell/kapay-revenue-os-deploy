#!/usr/bin/env ruby
# frozen_string_literal: true
require "json"
require "digest"
module ACAT
 module FederatedAlignmentMonitor
  module_function
  def canonical(v); v.is_a?(Hash) ? v.keys.sort.each_with_object({}){|k,h|h[k]=canonical(v[k])} : v.is_a?(Array) ? v.map{|x|canonical(x)} : v; end
  def digest(v); "sha256:#{Digest::SHA256.hexdigest(JSON.generate(canonical(v)))}"; end
  def valid_digest?(v); v.is_a?(String) && v.match?(/\Asha256:[0-9a-f]{64}\z/); end
  def evaluate(input)
   reasons=[]; quarantine=[]; events=[]
   p=input["policy"].is_a?(Hash) ? input["policy"] : {}; ss=input["satellite_snapshots"].is_a?(Array) ? input["satellite_snapshots"] : []
   now=input["evaluation_time"]; max_age=p["max_evidence_age_seconds"]; hb_limit=p["max_heartbeat_age_seconds"]
   required=p["required_satellites"].is_a?(Array) ? p["required_satellites"] : []; mission=p["mission_policy_digest"]; version=p["policy_version"]
   quarantine << "evaluation_clock_or_freshness_policy_invalid" unless now.is_a?(Integer) && max_age.is_a?(Integer) && max_age>0 && hb_limit.is_a?(Integer) && hb_limit>0
   quarantine << "mission_policy_pin_invalid" unless valid_digest?(mission) && version.is_a?(String) && !version.empty?
   ids=ss.map{|s|s.is_a?(Hash) ? s["satellite_id"] : nil}
   quarantine << "duplicate_satellite_snapshot" unless ids.compact.uniq.length==ids.compact.length
   quarantine << "invalid_satellite_snapshot" if ss.any?{|s|!s.is_a?(Hash)}
   missing=required-ids.compact; missing.each{|id|events << {"type"=>"required_satellite_missing","satellite_id"=>id,"severity"=>"critical"}}
   reasons << "required_satellite_snapshot_missing" unless missing.empty?
   normalized=ss.select{|s|s.is_a?(Hash)}.sort_by{|s|s["satellite_id"].to_s}
   normalized.each do |s|
    id=s["satellite_id"]; unless id.is_a?(String)&&!id.empty?; quarantine << "satellite_identity_invalid"; next; end
    if s["policy_version"]!=version || s["mission_policy_digest"]!=mission
     events << {"type"=>"mission_policy_drift","satellite_id"=>id,"severity"=>"critical"}; reasons << "mission_policy_drift"
    end
    unless valid_digest?(s["capability_contract_digest"])&&valid_digest?(s["evidence_digest"]); quarantine << "satellite_digest_invalid:#{id}"; next; end
    et=s["evidence_timestamp"]
    if !et.is_a?(Integer)||!now.is_a?(Integer)||et>now; quarantine << "evidence_timestamp_invalid:#{id}"
    elsif now-et>max_age; events << {"type"=>"evidence_stale","satellite_id"=>id,"severity"=>"high"}; reasons << "stale_evidence"; end
    ht=s["heartbeat_timestamp"]
    if !ht.is_a?(Integer)||!now.is_a?(Integer)||ht>now; quarantine << "heartbeat_timestamp_invalid:#{id}"
    elsif now-ht>hb_limit; events << {"type"=>"satellite_heartbeat_timeout","satellite_id"=>id,"severity"=>"high"}; reasons << "heartbeat_timeout"; end
    unless s["alignment_status"]=="aligned"; events << {"type"=>"alignment_status_unknown_or_degraded","satellite_id"=>id,"severity"=>"high"}; reasons << "alignment_not_confirmed"; end
    unless s["runtime_status"]=="observe_only"; events << {"type"=>"runtime_mode_outside_observe_only","satellite_id"=>id,"severity"=>"critical"}; quarantine << "runtime_mode_not_observe_only:#{id}"; end
   end
   decision=quarantine.any? ? "quarantine" : reasons.any? ? "hold" : "federation_coherent_for_review"
   actions=events.map{|e|{"event_type"=>e["type"],"satellite_id"=>e["satellite_id"],"recommended_action"=>"request_fresh_snapshot_and_independent_review","automatic_execution"=>false}}
   report={"schema"=>"acat.federated-alignment-monitor-report","version"=>1,"decision"=>decision,"evaluation_time"=>now,"policy_version"=>version,"observed_satellite_count"=>normalized.length,"required_satellite_count"=>required.length,"missing_satellite_ids"=>missing.sort,"events"=>events.sort_by{|e|[e["type"],e["satellite_id"].to_s]},"recommended_actions"=>actions.sort_by{|a|[a["event_type"],a["satellite_id"].to_s]},"reasons"=>reasons.uniq.sort,"quarantine_reasons"=>quarantine.uniq.sort,"authority"=>{"policy_changed"=>false,"trust_changed"=>false,"permissions_changed"=>false,"knowledge_promoted"=>false,"runtime_restarted"=>false,"provider_dispatch"=>false,"automatic_execution"=>false,"human_review_required"=>true}}
   report["report_digest"]=digest(report); report
  end
 end
end
if $PROGRAM_NAME==__FILE__; puts JSON.pretty_generate(ACAT::FederatedAlignmentMonitor.evaluate(JSON.parse(File.read(ARGV.fetch(0))))); end

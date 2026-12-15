#!/usr/bin/env ruby
# frozen_string_literal: true
require "json"
require "digest"
module ACATMarketEventStream
  module_function
  def canonical(v)
    case v
    when Hash then v.keys.sort.each_with_object({}){|k,h|h[k]=canonical(v[k])}
    when Array then v.map{|x|canonical(x)}
    else v end
  end
  def digest(v); "sha256:"+Digest::SHA256.hexdigest(JSON.generate(canonical(v))); end
  def result(decision,reasons,body=nil)
    r={"schema"=>"acat.market-event-stream-report","version"=>1,"decision"=>decision,"reasons"=>reasons.sort,
       "authority"=>{"public_market_data_only"=>true,"account_stream_connected"=>false,"order_api_connected"=>false,"real_order_created"=>false,"live_mode_enabled"=>false,"human_review_required"=>true}}
    if body
      r["accepted_event_count"]=body["events"].length;r["first_sequence"]=body["events"].first["sequence"];r["last_sequence"]=body["events"].last["sequence"]
      r["replay_digest"]=digest({"events"=>body["events"],"window"=>body["window"]})
    end
    r["report_digest"]=digest(r);r
  end
  def evaluate(x)
    return result("quarantine",["invalid_schema_or_version"]) unless x.is_a?(Hash)&&x["schema"]=="acat.market-event-stream"&&x["version"]==1
    req=%w[venue symbol source_id window max_events max_event_age_ms heartbeat_timeout_ms events]
    return result("quarantine",["missing_fields"]) unless (req-x.keys).empty?
    return result("quarantine",["unsupported_venue"]) unless x["venue"]=="binance"
    return result("quarantine",["invalid_symbol_or_source"]) unless [x["symbol"],x["source_id"]].all?{|v|v.is_a?(String)&&!v.strip.empty?}
    %w[max_events max_event_age_ms heartbeat_timeout_ms].each{|k|return result("quarantine",["invalid_#{k}"]) unless x[k].is_a?(Integer)&&x[k]>0}
    return result("quarantine",["invalid_window"]) unless x["window"].is_a?(Hash)&&x["window"]["from_ms"].is_a?(Integer)&&x["window"]["to_ms"].is_a?(Integer)&&x["window"]["from_ms"]<=x["window"]["to_ms"]
    return result("quarantine",["invalid_events"]) unless x["events"].is_a?(Array)&&!x["events"].empty?
    return result("quarantine",["buffer_limit_exceeded"]) if x["events"].length>x["max_events"]
    ids={};seqs={};last=nil;holds=[];errors=[]
    x["events"].each do |e|
      unless e.is_a?(Hash)&&%w[event_id sequence event_time_ms captured_at_ms event_type payload_digest].all?{|k|e.key?(k)}
        errors<<"malformed_event";next
      end
      errors<<"invalid_event_id" unless e["event_id"].is_a?(String)&&!e["event_id"].empty?
      errors<<"invalid_sequence" unless e["sequence"].is_a?(Integer)&&e["sequence"]>0
      errors<<"invalid_event_time" unless e["event_time_ms"].is_a?(Integer)&&e["event_time_ms"]>0
      errors<<"invalid_capture_time" unless e["captured_at_ms"].is_a?(Integer)&&e["captured_at_ms"]>0
      errors<<"invalid_event_type" unless %w[book_ticker depth_update trade heartbeat].include?(e["event_type"])
      errors<<"invalid_payload_digest" unless e["payload_digest"].is_a?(String)&&e["payload_digest"].match?(/\Asha256:[0-9a-f]{64}\z/)
      errors<<"duplicate_event_id" if ids[e["event_id"]]
      ids[e["event_id"]]=true
      errors<<"duplicate_sequence" if seqs[e["sequence"]]
      seqs[e["sequence"]]=true
      errors<<"capture_before_event" if e["captured_at_ms"].is_a?(Integer)&&e["event_time_ms"].is_a?(Integer)&&e["captured_at_ms"]<e["event_time_ms"]
      errors<<"event_outside_replay_window" if e["event_time_ms"].is_a?(Integer)&&(e["event_time_ms"]<x["window"]["from_ms"]||e["event_time_ms"]>x["window"]["to_ms"])
      holds<<"stale_event" if e["captured_at_ms"].is_a?(Integer)&&e["event_time_ms"].is_a?(Integer)&&e["captured_at_ms"]-e["event_time_ms"]>x["max_event_age_ms"]
      holds<<"heartbeat_timeout" if e["event_type"]=="heartbeat"&&e["captured_at_ms"].is_a?(Integer)&&e["event_time_ms"].is_a?(Integer)&&e["captured_at_ms"]-e["event_time_ms"]>x["heartbeat_timeout_ms"]
      if last&&e["sequence"].is_a?(Integer)
        errors<<"out_of_order_sequence" if e["sequence"]<=last
        holds<<"sequence_gap" if e["sequence"]>last+1
      end
      last=e["sequence"] if e["sequence"].is_a?(Integer)
    end
    return result("quarantine",errors) unless errors.empty?
    return result("hold",holds) unless holds.empty?
    result("stream_ready_for_paper_shadow_review",[],x)
  end
end

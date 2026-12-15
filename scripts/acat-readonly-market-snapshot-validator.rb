#!/usr/bin/env ruby
# frozen_string_literal: true
require "json"
require "digest"
module ACATReadOnlySnapshot
  module_function
  def canonical(v)
    case v
    when Hash then v.keys.sort.each_with_object({}){|k,h|h[k]=canonical(v[k])}
    when Array then v.map{|x|canonical(x)}
    else v end
  end
  def digest(v); "sha256:"+Digest::SHA256.hexdigest(JSON.generate(canonical(v))); end
  def evaluate(x)
    errors=[];holds=[]
    unless x.is_a?(Hash)&&x["schema"]=="acat.readonly-market-snapshot"&&x["version"]==1
      errors<<"invalid_schema_or_version"
      return result("quarantine",errors,nil)
    end
    required=%w[venue symbol source_id source_event_id update_id event_time_ms captured_at_ms status bid_price bid_quantity ask_price ask_quantity price_tick quantity_step raw_payload_digest max_age_ms]
    errors<<"missing_fields" unless (required-x.keys).empty?
    return result("quarantine",errors,nil) unless errors.empty?
    %w[venue symbol source_id source_event_id].each{|k|errors<<"invalid_#{k}" unless x[k].is_a?(String)&&!x[k].strip.empty?}
    errors<<"unsupported_venue" unless %w[binance].include?(x["venue"])
    errors<<"symbol_not_trading" unless x["status"]=="TRADING"
    errors<<"invalid_update_id" unless x["update_id"].is_a?(Integer)&&x["update_id"]>0
    %w[event_time_ms captured_at_ms max_age_ms].each{|k|errors<<"invalid_#{k}" unless x[k].is_a?(Integer)&&x[k]>0}
    %w[bid_price bid_quantity ask_price ask_quantity price_tick quantity_step].each{|k|v=x[k];errors<<"invalid_#{k}" unless v.is_a?(Numeric)&&v.finite?&&v>0}
    errors<<"crossed_or_locked_market" if x["bid_price"].is_a?(Numeric)&&x["ask_price"].is_a?(Numeric)&&x["bid_price"]>=x["ask_price"]
    errors<<"capture_before_event" if x["captured_at_ms"].is_a?(Integer)&&x["event_time_ms"].is_a?(Integer)&&x["captured_at_ms"]<x["event_time_ms"]
    errors<<"invalid_raw_payload_digest" unless x["raw_payload_digest"].is_a?(String)&&x["raw_payload_digest"].match?(/\Asha256:[0-9a-f]{64}\z/)
    %w[bid_price ask_price].each do |k|
      v=x[k];tick=x["price_tick"]
      errors<<"price_not_aligned_to_tick" if v.is_a?(Numeric)&&tick.is_a?(Numeric)&&tick>0&&((v/tick)-(v/tick).round).abs>1e-8
    end
    %w[bid_quantity ask_quantity].each do |k|
      v=x[k];step=x["quantity_step"]
      errors<<"quantity_not_aligned_to_step" if v.is_a?(Numeric)&&step.is_a?(Numeric)&&step>0&&((v/step)-(v/step).round).abs>1e-8
    end
    return result("quarantine",errors,nil) unless errors.empty?
    age=x["captured_at_ms"]-x["event_time_ms"]
    if age>x["max_age_ms"]
      holds<<"stale_snapshot"
      return result("hold",holds,nil)
    end
    body={"schema"=>"acat.readonly-market-snapshot-report","version"=>1,"decision"=>"snapshot_ready_for_paper_shadow_review",
      "venue"=>x["venue"],"symbol"=>x["symbol"],"source_id"=>x["source_id"],"source_event_id"=>x["source_event_id"],
      "update_id"=>x["update_id"],"event_time_ms"=>x["event_time_ms"],"captured_at_ms"=>x["captured_at_ms"],
      "snapshot_age_ms"=>age,"raw_payload_digest"=>x["raw_payload_digest"],
      "normalized_snapshot_digest"=>digest(x.reject{|k,_|k=="max_age_ms"}),
      "authority"=>authority}
    body["report_digest"]=digest(body);body
  end
  def authority
    {"exchange_order_api_connected"=>false,"account_accessed"=>false,"credentials_accessed"=>false,
      "real_order_created"=>false,"real_order_cancelled"=>false,"funds_transferred"=>false,
      "portfolio_written"=>false,"memory_written"=>false,"database_written"=>false,
      "live_mode_enabled"=>false,"human_review_required"=>true}
  end
  def result(decision,reasons,_)
    body={"schema"=>"acat.readonly-market-snapshot-report","version"=>1,"decision"=>decision,"reasons"=>reasons.uniq.sort,"authority"=>authority}
    body["report_digest"]=digest(body);body
  end
end
if $PROGRAM_NAME==__FILE__
  puts JSON.pretty_generate(ACATReadOnlySnapshot.evaluate(JSON.parse(File.read(ARGV.fetch(0)))))
end

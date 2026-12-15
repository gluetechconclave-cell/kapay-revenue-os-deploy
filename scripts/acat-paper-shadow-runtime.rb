#!/usr/bin/env ruby
# frozen_string_literal: true
require "json"
require "digest"
module ACATPaperShadowRuntime
  module_function
  def canonical(v)
    case v
    when Hash then v.keys.sort.each_with_object({}){|k,h|h[k]=canonical(v[k])}
    when Array then v.map{|x|canonical(x)}
    else v end
  end
  def digest(v); "sha256:"+Digest::SHA256.hexdigest(JSON.generate(canonical(v))); end
  def report(decision,reasons,branches=[],market_digest=nil)
    body={"schema"=>"acat.paper-shadow-report","version"=>1,"decision"=>decision,"reasons"=>reasons.uniq.sort,
      "market_data_digest"=>market_digest,"branches"=>branches,
      "authority"=>{"public_market_data_only"=>true,"account_stream_connected"=>false,"order_api_connected"=>false,
      "real_order_created"=>false,"real_order_cancelled"=>false,"funds_transferred"=>false,
      "portfolio_written"=>false,"memory_written"=>false,"database_written"=>false,
      "live_mode_enabled"=>false,"human_review_required"=>true}}
    body["report_digest"]=digest(body);body
  end
  def evaluate(x)
    return report("quarantine",["invalid_schema_version_or_mode"]) unless x.is_a?(Hash)&&x["schema"]=="acat.paper-shadow-request"&&x["version"]==1&&x["mode"]=="paper_shadow_only"
    errors=[];holds=[]
    errors<<"unsupported_venue" unless x["venue"]=="binance"
    %w[symbol source_id].each{|k|errors<<"invalid_#{k}" unless x[k].is_a?(String)&&!x[k].strip.empty?}
    events=x["events"];errors<<"invalid_events" unless events.is_a?(Array)
    return report("quarantine",errors) unless errors.empty?
    errors<<"insufficient_events" if events.length<4
    errors<<"event_window_too_large" if events.length>1000
    age=x["max_quote_age_ms"];errors<<"invalid_max_quote_age_ms" unless age.is_a?(Integer)&&age>0
    fee=x["fee_bps"];errors<<"invalid_fee_bps" unless fee.is_a?(Numeric)&&fee.finite?&&fee>=0
    qty=x["quantity"];errors<<"invalid_quantity" unless qty.is_a?(Numeric)&&qty.finite?&&qty>0
    strategies=x["strategies"];errors<<"invalid_strategies" unless strategies.is_a?(Array)&&!strategies.empty?&&strategies.length<=8
    return report("quarantine",errors) unless errors.empty?
    ids={};last_seq=nil;last_time=nil;normalized=[]
    events.each_with_index do |e,i|
      unless e.is_a?(Hash)&&%w[event_id sequence event_time_ms captured_at_ms bid ask payload_digest].all?{|k|e.key?(k)}
        errors<<"malformed_event_#{i}";next
      end
      errors<<"invalid_event_id_#{i}" unless e["event_id"].is_a?(String)&&!e["event_id"].empty?
      errors<<"duplicate_event_id" if ids[e["event_id"]];ids[e["event_id"]]=true
      errors<<"invalid_sequence_#{i}" unless e["sequence"].is_a?(Integer)&&e["sequence"]>0
      if e["sequence"].is_a?(Integer)&&last_seq
        errors<<"out_of_order_sequence" if e["sequence"]<=last_seq
        holds<<"sequence_gap" if e["sequence"]>last_seq+1
      end
      last_seq=e["sequence"] if e["sequence"].is_a?(Integer)
      %w[event_time_ms captured_at_ms].each{|k|errors<<"invalid_#{k}_#{i}" unless e[k].is_a?(Integer)&&e[k]>0}
      if e["event_time_ms"].is_a?(Integer)&&last_time
        errors<<"non_monotonic_event_time" if e["event_time_ms"]<=last_time
      end
      last_time=e["event_time_ms"] if e["event_time_ms"].is_a?(Integer)
      %w[bid ask].each{|k|v=e[k];errors<<"invalid_#{k}_#{i}" unless v.is_a?(Numeric)&&v.finite?&&v>0}
      errors<<"crossed_book_#{i}" if e["bid"].is_a?(Numeric)&&e["ask"].is_a?(Numeric)&&e["bid"]>e["ask"]
      errors<<"invalid_payload_digest_#{i}" unless e["payload_digest"].is_a?(String)&&e["payload_digest"].match?(/\Asha256:[0-9a-f]{64}\z/)
      if e["captured_at_ms"].is_a?(Integer)&&e["event_time_ms"].is_a?(Integer)
        errors<<"capture_before_event_#{i}" if e["captured_at_ms"]<e["event_time_ms"]
        holds<<"stale_quote_#{i}" if e["captured_at_ms"]-e["event_time_ms"]>age
      end
      normalized<<e
    end
    strategies.each_with_index do |s,i|
      unless s.is_a?(Hash)&&%w[id algorithm threshold_bps].all?{|k|s.key?(k)}
        errors<<"malformed_strategy_#{i}";next
      end
      errors<<"invalid_strategy_id_#{i}" unless s["id"].is_a?(String)&&!s["id"].empty?
      errors<<"unsupported_algorithm_#{i}" unless %w[momentum mean_reversion].include?(s["algorithm"])
      errors<<"invalid_threshold_#{i}" unless s["threshold_bps"].is_a?(Numeric)&&s["threshold_bps"].finite?&&s["threshold_bps"]>0
    end
    errors<<"duplicate_strategy_id" unless strategies.select{|s|s.is_a?(Hash)}.map{|s|s["id"]}.compact.uniq.length==strategies.select{|s|s.is_a?(Hash)}.map{|s|s["id"]}.compact.length
    return report("quarantine",errors) unless errors.empty?
    return report("hold",holds) unless holds.empty?
    market_digest=digest({"venue"=>x["venue"],"symbol"=>x["symbol"],"source_id"=>x["source_id"],"events"=>normalized})
    first_mid=(normalized[0]["bid"]+normalized[0]["ask"])/2.0
    signal_mid=(normalized[1]["bid"]+normalized[1]["ask"])/2.0
    change_bps=((signal_mid-first_mid)/first_mid)*10_000.0
    entry=normalized[2];exit=normalized[3]
    branches=strategies.map do |s|
      threshold=s["threshold_bps"].to_f
      direction=change_bps.abs<threshold ? "flat" : (change_bps>0 ? "long" : "short")
      direction="short" if s["algorithm"]=="mean_reversion"&&direction=="long"
      direction="long" if s["algorithm"]=="mean_reversion"&&direction=="short"
      trade=nil
      unless direction=="flat"
        entry_price=direction=="long" ? entry["ask"].to_f : entry["bid"].to_f
        exit_price=direction=="long" ? exit["bid"].to_f : exit["ask"].to_f
        signed=direction=="long" ? 1.0 : -1.0
        gross=(exit_price-entry_price)*qty*signed
        fees=(entry_price+exit_price)*qty*fee.to_f/10_000.0
        trade={"direction"=>direction,"signal_change_bps"=>change_bps.round(6),
          "signal_event_id"=>normalized[1]["event_id"],"entry_event_id"=>entry["event_id"],"exit_event_id"=>exit["event_id"],
          "entry_price"=>entry_price.round(12),"exit_price"=>exit_price.round(12),
          "quantity"=>qty.to_f,"gross_pnl"=>gross.round(12),"fees"=>fees.round(12),"net_pnl"=>(gross-fees).round(12)}
      end
      {"strategy_id"=>s["id"],"algorithm"=>s["algorithm"],"signal"=>direction,"trade"=>trade,
       "strategy_digest"=>digest(s)}
    end
    report("paper_shadow_report_ready_for_human_review",[],branches,market_digest)
  end
end

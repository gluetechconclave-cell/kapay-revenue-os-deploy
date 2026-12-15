#!/usr/bin/env ruby
# frozen_string_literal: true
require "json"
require "digest"
module ACATPaperExecution
  module_function
  def canonical(v)
    case v
    when Hash then v.keys.sort.each_with_object({}){|k,h|h[k]=canonical(v[k])}
    when Array then v.map{|x|canonical(x)}
    else v end
  end
  def digest(v);"sha256:"+Digest::SHA256.hexdigest(JSON.generate(canonical(v)));end
  def report(decision,reasons,market_digest,results,metrics)
    body={"schema"=>"acat.paper-execution-report","version"=>1,"decision"=>decision,
      "reasons"=>reasons.uniq.sort,"market_data_digest"=>market_digest,
      "orders"=>results,"metrics"=>metrics,
      "authority"=>{"exchange_contacted"=>false,"account_accessed"=>false,"credentials_accessed"=>false,
        "real_order_created"=>false,"real_order_cancelled"=>false,"funds_transferred"=>false,
        "portfolio_written"=>false,"memory_written"=>false,"database_written"=>false,
        "live_mode_enabled"=>false,"order_submission_enabled"=>false,"human_review_required"=>true}}
    body["report_digest"]=digest(body);body
  end
  def evaluate(x)
    unless x.is_a?(Hash)&&x["schema"]=="acat.paper-execution-request"&&x["version"]==1&&x["mode"]=="paper_simulation_only"
      return report("quarantine",["invalid_schema_version_or_mode"],nil,[],{})
    end
    errors=[];holds=[]
    %w[venue symbol].each{|k|errors<<"invalid_#{k}" unless x[k].is_a?(String)&&!x[k].strip.empty?}
    fee=x["fee_bps"];errors<<"invalid_fee_bps" unless fee.is_a?(Numeric)&&fee.finite?&&fee>=0
    latency=x["strategy_latency_ms"];errors<<"invalid_strategy_latency_ms" unless latency.is_a?(Integer)&&latency>=0
    age=x["max_quote_age_ms"];errors<<"invalid_max_quote_age_ms" unless age.is_a?(Integer)&&age>=0
    participation=x["max_participation_rate"];errors<<"invalid_max_participation_rate" unless participation.is_a?(Numeric)&&participation.finite?&&participation>0&&participation<=1
    quotes=x["quotes"];errors<<"invalid_quotes" unless quotes.is_a?(Array)&&!quotes.empty?
    orders=x["orders"];errors<<"invalid_orders" unless orders.is_a?(Array)&&!orders.empty?
    return report("quarantine",errors,nil,[],{}) unless errors.empty?

    quote_ids=[];quote_pairs={};last_seq={};normalized=[];stale=[]
    quotes.each_with_index do |q,i|
      unless q.is_a?(Hash);errors<<"malformed_quote_#{i}";next;end
      required=%w[event_id source_id venue symbol sequence event_time_ms captured_at_ms bid ask bid_qty ask_qty]
      unless (required-q.keys).empty?;errors<<"missing_quote_fields_#{i}";next;end
      local=[]
      local<<"invalid_quote_identity_#{i}" unless q["event_id"].is_a?(String)&&!q["event_id"].empty?&&q["source_id"].is_a?(String)&&!q["source_id"].empty?
      local<<"quote_venue_mismatch_#{i}" unless q["venue"]==x["venue"]
      local<<"quote_symbol_mismatch_#{i}" unless q["symbol"]==x["symbol"]
      local<<"invalid_quote_sequence_#{i}" unless q["sequence"].is_a?(Integer)&&q["sequence"].positive?
      %w[event_time_ms captured_at_ms].each{|k|local<<"invalid_#{k}_quote_#{i}" unless q[k].is_a?(Integer)&&q[k].positive?}
      %w[bid ask bid_qty ask_qty].each{|k|v=q[k];local<<"invalid_#{k}_quote_#{i}" unless v.is_a?(Numeric)&&v.finite?&&v.positive?}
      local<<"crossed_quote_#{i}" if q["bid"].is_a?(Numeric)&&q["ask"].is_a?(Numeric)&&q["bid"]>q["ask"]
      local<<"capture_before_event_#{i}" if q["captured_at_ms"].is_a?(Integer)&&q["event_time_ms"].is_a?(Integer)&&q["captured_at_ms"]<q["event_time_ms"]
      errors.concat(local);next unless local.empty?
      errors<<"duplicate_quote_event_id" if quote_ids.include?(q["event_id"]);quote_ids<<q["event_id"]
      pair=[q["source_id"],q["sequence"]];errors<<"duplicate_quote_source_sequence" if quote_pairs[pair];quote_pairs[pair]=true
      if last_seq.key?(q["source_id"])
        errors<<"non_monotonic_quote_sequence" if q["sequence"]<=last_seq[q["source_id"]]
      end
      last_seq[q["source_id"]]=q["sequence"] if !last_seq.key?(q["source_id"])||q["sequence"]>last_seq[q["source_id"]]
      stale<<q if q["captured_at_ms"]-q["event_time_ms"]>age
      normalized<<q
    end

    order_ids=[]
    orders.each_with_index do |o,i|
      unless o.is_a?(Hash);errors<<"malformed_order_#{i}";next;end
      required=%w[order_id symbol side type quantity created_at_ms expires_at_ms max_slippage_bps]
      required<< "limit_price" if o["type"]=="limit"
      errors<<"missing_order_fields_#{i}" unless (required-o.keys).empty?
      errors<<"invalid_order_id_#{i}" unless o["order_id"].is_a?(String)&&!o["order_id"].empty?
      errors<<"order_symbol_mismatch_#{i}" unless o["symbol"]==x["symbol"]
      errors<<"invalid_order_side_#{i}" unless %w[buy sell].include?(o["side"])
      errors<<"invalid_order_type_#{i}" unless %w[market limit].include?(o["type"])
      q=o["quantity"];errors<<"invalid_order_quantity_#{i}" unless q.is_a?(Numeric)&&q.finite?&&q.positive?
      created=o["created_at_ms"];expires=o["expires_at_ms"]
      errors<<"invalid_order_window_#{i}" unless created.is_a?(Integer)&&expires.is_a?(Integer)&&expires>created
      slip=o["max_slippage_bps"];errors<<"invalid_order_slippage_#{i}" unless slip.is_a?(Numeric)&&slip.finite?&&slip>=0
      if o["type"]=="limit"
        lp=o["limit_price"];errors<<"invalid_limit_price_#{i}" unless lp.is_a?(Numeric)&&lp.finite?&&lp.positive?
      end
      errors<<"duplicate_order_id" if order_ids.include?(o["order_id"]);order_ids<<o["order_id"]
    end
    return report("quarantine",errors,nil,[],{}) unless errors.empty?
    if stale.any?
      holds<<"stale_quote_evidence:#{stale.length}"
      return report("hold",holds,digest(normalized),[],{"quote_count"=>normalized.length,"stale_quote_count"=>stale.length})
    end

    ordered_quotes=normalized.sort_by{|q|[q["event_time_ms"],q["sequence"],q["source_id"],q["event_id"]]}
    liquidity={}
    ordered_quotes.each_with_index{|q,i|liquidity[i]={"buy"=>q["ask_qty"].to_f,"sell"=>q["bid_qty"].to_f}}
    results=[]
    orders.sort_by{|o|[o["created_at_ms"],o["order_id"]]}.each do |o|
      activation=o["created_at_ms"]+latency;remaining=o["quantity"].to_f;fills=[]
      ordered_quotes.each_with_index do |q,i|
        next if q["event_time_ms"]<activation||q["event_time_ms"]>o["expires_at_ms"]||remaining<=0
        side=o["side"];ref=side=="buy" ? q["ask"] : q["bid"]
        mid=(q["bid"]+q["ask"])/2.0
        spread_cost=((ref-mid).abs/mid)*10_000.0
        next if spread_cost>o["max_slippage_bps"].to_f
        if o["type"]=="limit"
          marketable=side=="buy" ? q["ask"]<=o["limit_price"] : q["bid"]>=o["limit_price"]
          next unless marketable
        end
        available=liquidity[i][side]*participation
        qty=[remaining,available].min
        next unless qty.positive?
        price=ref.to_f
        notional=qty*price;fee_amount=notional*fee.to_f/10_000.0
        fills<<{"event_id"=>q["event_id"],"event_time_ms"=>q["event_time_ms"],"quantity"=>qty.round(12),"price"=>price.round(12),"notional"=>notional.round(12),"fee"=>fee_amount.round(12),"spread_cost_bps"=>spread_cost.round(8)}
        liquidity[i][side]-=qty/participation
        remaining-=qty
      end
      filled=o["quantity"].to_f-remaining
      notional=fills.sum{|f|f["notional"]}
      fees=fills.sum{|f|f["fee"]}
      avg=filled.positive? ? notional/filled : nil
      status=remaining<=1e-12 ? "filled" : (filled.positive? ? "partially_filled" : (activation>o["expires_at_ms"] ? "expired" : "unfilled"))
      results<<{"order_id"=>o["order_id"],"side"=>o["side"],"type"=>o["type"],"status"=>status,
        "requested_quantity"=>o["quantity"],"filled_quantity"=>filled.round(12),"remaining_quantity"=>[remaining,0].max.round(12),
        "average_fill_price"=>avg&.round(12),"notional"=>notional.round(12),"fees"=>fees.round(12),"fills"=>fills}
    end
    market_digest=digest(ordered_quotes)
    metrics={"quote_count"=>ordered_quotes.length,"order_count"=>results.length,
      "filled_orders"=>results.count{|r|r["status"]=="filled"},"partial_orders"=>results.count{|r|r["status"]=="partially_filled"},
      "unfilled_orders"=>results.count{|r|r["status"]=="unfilled"},"expired_orders"=>results.count{|r|r["status"]=="expired"},
      "total_fees"=>results.sum{|r|r["fees"]}.round(12),"total_filled_quantity"=>results.sum{|r|r["filled_quantity"]}.round(12)}
    report("paper_simulation_ready_for_human_review",[],market_digest,results,metrics)
  end
end
if $PROGRAM_NAME==__FILE__
  puts JSON.pretty_generate(ACATPaperExecution.evaluate(JSON.parse(File.read(ARGV.fetch(0)))))
end

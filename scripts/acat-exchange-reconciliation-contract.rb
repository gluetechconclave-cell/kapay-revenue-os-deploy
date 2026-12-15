#!/usr/bin/env ruby
# frozen_string_literal: true
require "json"
require "digest"
module ACATExchangeReconciliation
  EVENT_TYPES = %w[accepted partial_fill fill rejected cancelled].freeze
  module_function
  def canonical(value)
    case value
    when Hash then value.keys.sort.each_with_object({}) { |key, out| out[key] = canonical(value[key]) }
    when Array then value.map { |item| canonical(item) }
    else value end
  end
  def build_report(decision, state, metrics, reasons, digest)
    body = {"schema"=>"acat.exchange-reconciliation-report","version"=>1,"decision"=>decision,
      "reconciled_state"=>state,"metrics"=>metrics,"reasons"=>reasons.uniq.sort,"input_digest"=>digest,
      "authority"=>{"market_data_accessed"=>false,"exchange_contacted"=>false,"account_accessed"=>false,
        "credentials_accessed"=>false,"order_created"=>false,"order_cancelled"=>false,"order_replaced"=>false,
        "funds_transferred"=>false,"portfolio_written"=>false,"memory_written"=>false,"database_written"=>false,
        "live_mode_enabled"=>false,"human_review_required"=>true}}
    body["report_digest"]="sha256:"+Digest::SHA256.hexdigest(JSON.generate(canonical(body)))
    body
  end
  def positive?(v); v.is_a?(Numeric) && v.finite? && v.positive?; end
  def aligned?(v, step); q=v.to_f/step.to_f; (q-q.round).abs < 1e-8; end
  def evaluate(input)
    unless input.is_a?(Hash) && input["schema"]=="acat.exchange-execution-contract" && input["version"]==1 && input["mode"]=="simulated_only"
      return build_report("quarantine","unknown",{},["invalid_schema_version_or_mode"],nil)
    end
    digest="sha256:"+Digest::SHA256.hexdigest(JSON.generate(canonical(input)))
    order=input["order"]; snap=input["market_snapshot"]; limits=input["constraints"]; events=input["events"]
    errors=[]; holds=[]
    unless order.is_a?(Hash)&&snap.is_a?(Hash)&&limits.is_a?(Hash)&&events.is_a?(Array)
      return build_report("quarantine","unknown",{},["missing_order_snapshot_constraints_or_events"],digest)
    end
    %w[client_order_id idempotency_key symbol].each{|k|errors<<"invalid_order_#{k}" unless order[k].is_a?(String)&&!order[k].strip.empty?}
    errors<<"invalid_order_side" unless %w[buy sell].include?(order["side"])
    errors<<"unsupported_order_type" unless order["type"]=="limit"
    %w[quantity limit_price].each{|k|errors<<"invalid_order_#{k}" unless positive?(order[k])}
    %w[bid ask tick_size step_size min_notional].each{|k|errors<<"invalid_market_snapshot_#{k}" unless positive?(snap[k])}
    age=snap["age_seconds"]; max_age=limits["max_snapshot_age_seconds"]; max_slip=limits["max_slippage_bps"]
    errors<<"invalid_market_snapshot_age" unless age.is_a?(Numeric)&&age.finite?&&age>=0
    errors<<"invalid_max_snapshot_age" unless max_age.is_a?(Numeric)&&max_age.finite?&&max_age>=0
    errors<<"invalid_max_slippage_bps" unless max_slip.is_a?(Numeric)&&max_slip.finite?&&max_slip>=0
    return build_report("quarantine","unknown",{},errors,digest) unless errors.empty?
    holds<<"market_snapshot_stale" if age>max_age
    holds<<"crossed_or_locked_market" if snap["bid"]>snap["ask"]
    holds<<"quantity_step_mismatch" unless aligned?(order["quantity"],snap["step_size"])
    holds<<"limit_price_tick_mismatch" unless aligned?(order["limit_price"],snap["tick_size"])
    holds<<"minimum_notional_violation" if order["quantity"]*order["limit_price"]<snap["min_notional"]
    ids=[]; seqs=[]; filled=0.0; fees=0.0; gross=0.0; state="requested"; terminal=false; previous=-1
    events.each_with_index do |event,i|
      unless event.is_a?(Hash)&&event["event_id"].is_a?(String)&&!event["event_id"].empty?&&event["sequence"].is_a?(Integer)&&event["sequence"]>=0&&EVENT_TYPES.include?(event["type"])
        errors<<"invalid_event_#{i}"; next
      end
      ids<<event["event_id"]; seqs<<event["sequence"]
      errors<<"event_after_terminal_state" if terminal
      errors<<"out_of_order_event_sequence" if event["sequence"]<=previous
      previous=event["sequence"]
      case event["type"]
      when "accepted"
        errors<<"duplicate_or_late_acceptance" unless state=="requested"
        state="accepted" if state=="requested"
      when "rejected"
        errors<<"rejection_after_fill" if filled.positive?
        state="rejected"; terminal=true
      when "cancelled"
        errors<<"cancel_without_open_order" unless %w[accepted partially_filled].include?(state)
        state="cancelled"; terminal=true
      when "partial_fill","fill"
        errors<<"fill_before_acceptance" unless %w[accepted partially_filled].include?(state)
        q=event["quantity"]; price=event["price"]; fee=event["fee"]
        errors<<"invalid_fill_quantity_#{i}" unless positive?(q)
        errors<<"invalid_fill_price_#{i}" unless positive?(price)
        errors<<"invalid_fill_fee_#{i}" unless fee.is_a?(Numeric)&&fee.finite?&&fee>=0
        next unless positive?(q)&&positive?(price)&&fee.is_a?(Numeric)&&fee.finite?&&fee>=0
        filled+=q; fees+=fee; gross+=q*price
        errors<<"overfill_exceeds_order_quantity" if filled>order["quantity"]+1e-9
        limit_ok=order["side"]=="buy" ? price<=order["limit_price"] : price>=order["limit_price"]
        errors<<"fill_price_breaches_limit" unless limit_ok
        state=event["type"]=="fill" ? "filled" : "partially_filled"
        terminal=true if state=="filled"
      end
    end
    errors<<"duplicate_event_ids" unless ids.uniq.length==ids.length
    errors<<"duplicate_event_sequences" unless seqs.uniq.length==seqs.length
    if filled.positive?
      average=gross/filled; reference=order["side"]=="buy" ? snap["ask"] : snap["bid"]
      slippage=((order["side"]=="buy" ? average-reference : reference-average)/reference)*10_000
      holds<<"slippage_limit_exceeded" if slippage>max_slip
    else
      average=nil; slippage=nil
    end
    return build_report("quarantine",state,{},errors,digest) unless errors.empty?
    remaining=[order["quantity"]-filled,0].max
    metrics={"requested_quantity"=>order["quantity"].round(10),"filled_quantity"=>filled.round(10),
      "remaining_quantity"=>remaining.round(10),"average_fill_price"=>average&.round(10),"total_fees"=>fees.round(10),
      "filled_notional"=>gross.round(10),"slippage_bps"=>slippage&.round(6),"event_count"=>events.length}
    holds<<"no_acceptance_or_execution_event" if events.empty?
    build_report(holds.empty? ? "reconciliation_consistent_for_human_review" : "hold",state,metrics,holds,digest)
  end
end
if $PROGRAM_NAME==__FILE__
  puts JSON.pretty_generate(ACATExchangeReconciliation.evaluate(JSON.parse(File.read(ARGV.fetch(0)))))
end

#!/usr/bin/env ruby
# frozen_string_literal: true
require "json"
require "digest"
module ACATTradingSafetyPlane
  SIDES=%w[buy sell].freeze
  MODES=%w[paper live].freeze
  DIGEST=/\Asha256:[0-9a-f]{64}\z/i
  module_function
  def canonical(v)
    case v
    when Hash then v.keys.sort.each_with_object({}){|k,h|h[k]=canonical(v[k])}
    when Array then v.map{|x|canonical(x)}
    else v end
  end
  def report(decision,holds,quarantine)
    body={"schema"=>"acat.trading-safety-report","version"=>1,"decision"=>decision,
      "holds"=>holds.uniq.sort,"quarantine_reasons"=>quarantine.uniq.sort,
      "authority"=>{"market_data_accessed"=>false,"account_accessed"=>false,"credentials_accessed"=>false,
        "exchange_contacted"=>false,"order_created"=>false,"order_cancelled"=>false,"funds_transferred"=>false,
        "portfolio_written"=>false,"memory_written"=>false,"database_written"=>false,
        "live_mode_enabled"=>false,"risk_policy_changed"=>false,"human_review_required"=>true}}
    body["report_digest"]="sha256:"+Digest::SHA256.hexdigest(JSON.generate(canonical(body)))
    body
  end
  def evaluate(x)
    q=[];h=[]
    unless x.is_a?(Hash)&&x["schema"]=="acat.trading-safety-request"&&x["version"]==1
      return report("quarantine",[],["invalid_contract_schema"])
    end
    mode=x["mode"];side=x["side"];symbol=x["symbol"]
    q<<"unsupported_mode" unless MODES.include?(mode)
    q<<"unsupported_side" unless SIDES.include?(side)
    q<<"invalid_symbol" unless symbol.is_a?(String)&&symbol.match?(/\A[A-Z0-9._-]{2,24}\z/)
    return report("quarantine",h,q) unless q.empty?
    numeric=%w[order_notional_usd leverage daily_loss_usd daily_loss_limit_usd max_order_notional_usd max_leverage market_data_age_seconds market_data_max_age_seconds]
    numeric.each do |k|
      v=x[k]
      q<<"invalid_#{k}" unless v.is_a?(Numeric)&&v.finite?&&v>=0
    end
    q<<"invalid_idempotency_key" unless x["idempotency_key"].is_a?(String)&&x["idempotency_key"].match?(/\A[a-zA-Z0-9._:-]{12,128}\z/)
    allow=x["symbol_allowlist"]
    q<<"invalid_symbol_allowlist" unless allow.is_a?(Array)&&allow.all?{|s|s.is_a?(String)}
    return report("quarantine",h,q) unless q.empty?
    h<<"symbol_not_allowlisted" unless allow.include?(symbol)
    h<<"order_notional_exceeds_limit" if x["order_notional_usd"]>x["max_order_notional_usd"]
    h<<"daily_loss_limit_reached" if x["daily_loss_usd"]>=x["daily_loss_limit_usd"]
    h<<"leverage_exceeds_limit" if x["leverage"]>x["max_leverage"]
    h<<"market_data_stale" if x["market_data_age_seconds"]>x["market_data_max_age_seconds"]
    h<<"kill_switch_active" if x["kill_switch_enabled"]==true
    h<<"risk_check_not_passed" unless x["independent_risk_check_passed"]==true
    if mode=="paper"
      return report(h.empty? ? "paper_simulation_eligible" : "hold",h,q)
    end
    h<<"live_trading_disabled" unless x["live_trading_enabled"]==true
    h<<"human_order_approval_missing" unless x["human_approval_present"]==true
    h<<"account_state_unverified" unless x["account_state_verified"]==true
    h<<"audit_sink_unavailable" unless x["audit_sink_ready"]==true
    h<<"execution_not_requested" unless x["execution_requested"]==true
    report(h.empty? ? "live_order_gate_ready_for_explicit_dispatch_confirmation" : "hold",h,q)
  end
end
if $PROGRAM_NAME==__FILE__
  puts JSON.pretty_generate(ACATTradingSafetyPlane.evaluate(JSON.parse(File.read(ARGV.fetch(0)))))
end

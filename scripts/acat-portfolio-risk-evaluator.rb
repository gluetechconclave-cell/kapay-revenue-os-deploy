#!/usr/bin/env ruby
# frozen_string_literal: true
require "json"
require "digest"
module ACATPortfolioRisk
  SIDES=%w[long short].freeze
  module_function
  def canonical(v)
    case v
    when Hash then v.keys.sort.each_with_object({}){|k,h|h[k]=canonical(v[k])}
    when Array then v.map{|x|canonical(x)}
    else v end
  end
  def report(decision,metrics,reasons,digest)
    body={"schema"=>"acat.portfolio-risk-report","version"=>1,"decision"=>decision,
      "metrics"=>metrics,"reasons"=>reasons.uniq.sort,"input_digest"=>digest,
      "authority"=>{"exchange_contacted"=>false,"account_accessed"=>false,"credentials_accessed"=>false,
        "order_created"=>false,"order_cancelled"=>false,"funds_transferred"=>false,"portfolio_written"=>false,
        "memory_written"=>false,"database_written"=>false,"risk_policy_changed"=>false,"live_mode_enabled"=>false,
        "human_review_required"=>true}}
    body["report_digest"]="sha256:"+Digest::SHA256.hexdigest(JSON.generate(canonical(body)))
    body
  end
  def evaluate(input)
    unless input.is_a?(Hash)&&input["schema"]=="acat.portfolio-risk-request"&&input["version"]==1
      return report("quarantine",{},["invalid_contract_schema"],nil)
    end
    policy=input["policy"];positions=input["positions"];scenarios=input["stress_scenarios"]
    unless policy.is_a?(Hash)&&positions.is_a?(Array)&&scenarios.is_a?(Array)&&!positions.empty?
      return report("quarantine",{},["invalid_policy_positions_or_scenarios"],nil)
    end
    digest="sha256:"+Digest::SHA256.hexdigest(JSON.generate(canonical(input)))
    errors=[];holds=[]
    required=%w[account_equity max_gross_leverage max_net_leverage max_symbol_weight max_asset_class_weight max_daily_loss_pct max_drawdown_pct]
    required.each do |k|
      v=policy[k]
      errors << "invalid_policy_#{k}" unless v.is_a?(Numeric)&&v.finite?&&v>=0
    end
    equity=input["account_equity"];daily=input["daily_realized_loss"];drawdown=input["peak_to_current_drawdown"]
    {"account_equity"=>equity,"daily_realized_loss"=>daily,"peak_to_current_drawdown"=>drawdown}.each do |k,v|
      errors << "invalid_#{k}" unless v.is_a?(Numeric)&&v.finite?&&v>=0
    end
    ids=[]
    positions.each_with_index do |p,i|
      unless p.is_a?(Hash)&&p["id"].is_a?(String)&&!p["id"].empty?&&p["symbol"].is_a?(String)&&!p["symbol"].empty?&&p["asset_class"].is_a?(String)&&!p["asset_class"].empty?&&SIDES.include?(p["side"])&&p["notional"].is_a?(Numeric)&&p["notional"].finite?&&p["notional"]>0
        errors << "invalid_position_#{i}";next
      end
      ids << p["id"]
    end
    errors << "duplicate_position_ids" unless ids.uniq.length==ids.length
    scenarios.each_with_index do |s,i|
      unless s.is_a?(Hash)&&s["name"].is_a?(String)&&!s["name"].empty?&&s["shocks"].is_a?(Hash)&&s["shocks"].values.all?{|v|v.is_a?(Numeric)&&v.finite?&&v>=-1&&v<=1}
        errors << "invalid_stress_scenario_#{i}"
      end
    end
    return report("quarantine",{},errors,digest) unless errors.empty?
    gross=positions.sum{|p|p["notional"].to_f}
    net=positions.sum{|p|p["side"]=="long" ? p["notional"].to_f : -p["notional"].to_f}
    symbol={};asset={}
    positions.each do |p|
      symbol[p["symbol"]]=(symbol[p["symbol"]]||0)+p["notional"].to_f
      asset[p["asset_class"]]=(asset[p["asset_class"]]||0)+p["notional"].to_f
    end
    if equity<=0
      errors << "account_equity_must_be_positive"
      return report("quarantine",{},errors,digest)
    end
    gross_lev=gross/equity;net_lev=net.abs/equity
    holds << "gross_leverage_limit_exceeded" if gross_lev>policy["max_gross_leverage"]
    holds << "net_leverage_limit_exceeded" if net_lev>policy["max_net_leverage"]
    symbol.each{|k,v|holds << "symbol_concentration_exceeded:#{k}" if v/equity>policy["max_symbol_weight"]}
    asset.each{|k,v|holds << "asset_class_concentration_exceeded:#{k}" if v/equity>policy["max_asset_class_weight"]}
    holds << "daily_loss_limit_exceeded" if daily/equity>policy["max_daily_loss_pct"]
    holds << "drawdown_limit_exceeded" if drawdown/equity>policy["max_drawdown_pct"]
    stress={}
    scenarios.each do |s|
      pnl=positions.sum do |p|
        shock=s["shocks"].fetch(p["symbol"],0.0).to_f
        signed=p["side"]=="long" ? shock : -shock
        p["notional"].to_f*signed
      end
      stress[s["name"]]=pnl.round(8)
      holds << "stress_loss_limit_exceeded:#{s["name"]}" if pnl<0 && (-pnl/equity)>policy["max_stress_loss_pct"].to_f
    end
    max_stress=policy["max_stress_loss_pct"]
    if !max_stress.is_a?(Numeric)||!max_stress.finite?||max_stress<0
      holds << "missing_or_invalid_max_stress_loss_pct"
    end
    metrics={"account_equity"=>equity.round(8),"gross_exposure"=>gross.round(8),"net_exposure"=>net.round(8),
      "gross_leverage"=>gross_lev.round(8),"net_leverage"=>net_lev.round(8),
      "symbol_weights"=>symbol.transform_values{|v|(v/equity).round(8)},
      "asset_class_weights"=>asset.transform_values{|v|(v/equity).round(8)},
      "daily_loss_pct"=>(daily/equity).round(8),"drawdown_pct"=>(drawdown/equity).round(8),
      "stress_scenario_pnl"=>stress,"gross_headroom"=>([policy["max_gross_leverage"]*equity-gross,0].max).round(8),
      "net_headroom"=>([policy["max_net_leverage"]*equity-net.abs,0].max).round(8)}
    report(holds.empty? ? "portfolio_within_declared_limits_for_human_review" : "hold",metrics,holds,digest)
  end
end
if $PROGRAM_NAME==__FILE__
  puts JSON.pretty_generate(ACATPortfolioRisk.evaluate(JSON.parse(File.read(ARGV.fetch(0)))))
end

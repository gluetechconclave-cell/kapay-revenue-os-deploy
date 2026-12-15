#!/usr/bin/env ruby
# frozen_string_literal: true
require "json"
require "digest"
module ACATPaperTrading
  module_function
  def canonical(v)
    case v
    when Hash then v.keys.sort.each_with_object({}){|k,h|h[k]=canonical(v[k])}
    when Array then v.map{|x|canonical(x)}
    else v end
  end
  def finite_num?(v); v.is_a?(Numeric)&&v.finite?; end
  def result(decision,metrics,errors)
    body={"schema"=>"acat.paper-trading-report","version"=>1,"decision"=>decision,
      "metrics"=>metrics,"errors"=>errors.uniq.sort,
      "authority"=>{"network_accessed"=>false,"exchange_contacted"=>false,"account_accessed"=>false,
        "credentials_accessed"=>false,"live_order_created"=>false,"paper_fill_only"=>true,
        "memory_written"=>false,"database_written"=>false,"strategy_promoted"=>false,"human_review_required"=>true}}
    body["report_digest"]="sha256:"+Digest::SHA256.hexdigest(JSON.generate(canonical(body)))
    body
  end
  def evaluate(x)
    e=[]
    unless x.is_a?(Hash)&&x["schema"]=="acat.paper-trading-request"&&x["version"]==1
      return result("quarantine",{},["invalid_contract_schema"])
    end
    cfg=x["config"]; candles=x["candles"]
    return result("quarantine",{},["invalid_config_or_candles"]) unless cfg.is_a?(Hash)&&candles.is_a?(Array)&&candles.length>=2
    required=%w[starting_equity fee_bps slippage_bps max_leverage funding_interval_hours]
    required.each{|k|e<<"invalid_config_#{k}" unless finite_num?(cfg[k])&&cfg[k]>=0}
    e<<"starting_equity_must_be_positive" if finite_num?(cfg["starting_equity"])&&cfg["starting_equity"]<=0
    e<<"invalid_max_leverage" if finite_num?(cfg["max_leverage"])&&cfg["max_leverage"]>1
    e<<"invalid_funding_interval_hours" if finite_num?(cfg["funding_interval_hours"])&&cfg["funding_interval_hours"]<=0
    return result("quarantine",{},e) unless e.empty?
    previous_time=nil
    candles.each_with_index do |c,i|
      unless c.is_a?(Hash)&&finite_num?(c["timestamp"])&&%w[open high low close target_exposure funding_rate].all?{|k|finite_num?(c[k])}
        e<<"invalid_candle_#{i}"; next
      end
      e<<"non_chronological_timestamp_#{i}" if previous_time&&c["timestamp"]<=previous_time
      previous_time=c["timestamp"]
      e<<"invalid_ohlc_#{i}" if c["low"]<=0||c["open"]<=0||c["close"]<=0||c["high"]<[c["open"],c["close"],c["low"]].max||c["low"]>[c["open"],c["close"]].min
      e<<"target_exposure_out_of_range_#{i}" if c["target_exposure"].abs>cfg["max_leverage"]
    end
    return result("quarantine",{},e) unless e.empty?
    equity=cfg["starting_equity"].to_f; peak=equity; max_dd=0.0
    exposure=0.0; fees=0.0; funding=0.0; slippage_cost=0.0; trades=0
    gross_exposure=0.0; periods=0; curve=[]
    candles.each_with_index do |c,i|
      # Position set by the previous close signal; execute at this candle's open.
      if i>0
        desired=candles[i-1]["target_exposure"].to_f
        delta=desired-exposure
        if delta.abs>1e-12
          raw_notional=equity*delta.abs
          slip=raw_notional*cfg["slippage_bps"]/10_000.0
          fee=raw_notional*cfg["fee_bps"]/10_000.0
          slippage_cost+=slip; fees+=fee; equity-=slip+fee; exposure=desired; trades+=1
        end
      end
      # Funding is charged on the position carried into this interval.
      if i>0
        fund=equity*exposure.abs*c["funding_rate"]*(cfg["funding_interval_hours"]/24.0)
        funding+=fund; equity-=fund
      end
      # Mark-to-market over the current candle after the open execution.
      move=(c["close"].to_f/c["open"].to_f)-1.0
      equity*=1.0+(exposure*move)
      peak=[peak,equity].max
      dd=peak.zero? ? 0.0 : (peak-equity)/peak
      max_dd=[max_dd,dd].max
      gross_exposure+=exposure.abs; periods+=1
      curve<<{"timestamp"=>c["timestamp"],"equity"=>equity.round(8),"exposure"=>exposure}
    end
    metrics={"starting_equity"=>cfg["starting_equity"],"ending_equity"=>equity.round(8),
      "net_return_pct"=>(((equity/cfg["starting_equity"])-1)*100).round(8),
      "max_drawdown_pct"=>(max_dd*100).round(8),"trade_count"=>trades,
      "fees_paid"=>fees.round(8),"funding_paid"=>funding.round(8),
      "slippage_cost"=>slippage_cost.round(8),"average_absolute_exposure"=>(gross_exposure/periods).round(8),
      "equity_curve"=>curve}
    result("paper_replay_completed",metrics,[])
  end
end
if $PROGRAM_NAME==__FILE__
  puts JSON.pretty_generate(ACATPaperTrading.evaluate(JSON.parse(File.read(ARGV.fetch(0)))))
end

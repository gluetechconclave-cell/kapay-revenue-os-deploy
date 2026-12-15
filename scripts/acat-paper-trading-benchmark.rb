#!/usr/bin/env ruby
# frozen_string_literal: true
require "json"
require "digest"
module ACATPaperTradingBenchmark
  SIDES = %w[long short].freeze
  module_function
  def canonical(v)
    case v
    when Hash then v.keys.sort.each_with_object({}) { |k,h| h[k]=canonical(v[k]) }
    when Array then v.map { |x| canonical(x) }
    else v end
  end
  def report(decision, metrics, errors, input_digest)
    body={"schema"=>"acat.paper-trading-benchmark-report","version"=>1,"decision"=>decision,
      "metrics"=>metrics,"validation_errors"=>errors.uniq.sort,"input_digest"=>input_digest,
      "authority"=>{"market_data_accessed"=>false,"account_accessed"=>false,"credentials_accessed"=>false,
        "exchange_contacted"=>false,"order_created"=>false,"order_cancelled"=>false,"funds_transferred"=>false,
        "portfolio_written"=>false,"memory_written"=>false,"database_written"=>false,"live_mode_enabled"=>false,
        "risk_policy_changed"=>false,"human_review_required"=>true}}
    body["report_digest"]="sha256:"+Digest::SHA256.hexdigest(JSON.generate(canonical(body)))
    body
  end
  def evaluate(input)
    unless input.is_a?(Hash)&&input["schema"]=="acat.paper-trading-benchmark"&&input["version"]==1
      return report("quarantine",{},["invalid_contract_schema"],nil)
    end
    trades=input["trades"]
    return report("quarantine",{},["invalid_trades_array"],nil) unless trades.is_a?(Array)&&!trades.empty?
    errors=[]; rows=[]
    trades.each_with_index do |t,i|
      unless t.is_a?(Hash)&&SIDES.include?(t["side"])
        errors << "trade_#{i}_invalid_side_or_record"; next
      end
      keys=%w[entry_price exit_price quantity fee_bps slippage_bps funding_cost]
      keys.each do |k|
        v=t[k]
        errors << "trade_#{i}_invalid_#{k}" unless v.is_a?(Numeric)&&v.finite?&&v>=0
      end
      next if keys.any?{|k|!t[k].is_a?(Numeric)||!t[k].finite?||t[k]<0}
      if t["entry_price"]<=0||t["exit_price"]<=0||t["quantity"]<=0
        errors << "trade_#{i}_non_positive_price_or_quantity"; next
      end
      if t["fee_bps"]>10_000||t["slippage_bps"]>10_000
        errors << "trade_#{i}_rate_out_of_range"; next
      end
      rows << t
    end
    digest="sha256:"+Digest::SHA256.hexdigest(JSON.generate(canonical(input)))
    return report("quarantine",{},errors,digest) unless errors.empty?&&rows.length==trades.length
    gross_total=fees_total=slippage_total=funding_total=net_total=0.0
    wins=0; equity=peak=drawdown=0.0; gross_wins=gross_losses=0.0
    rows.each do |t|
      e=t["entry_price"].to_f; x=t["exit_price"].to_f; q=t["quantity"].to_f
      slip=t["slippage_bps"].to_f/10_000; fee=t["fee_bps"].to_f/10_000
      if t["side"]=="long"
        ee=e*(1+slip); ex=x*(1-slip); gross=(x-e)*q
      else
        ee=e*(1-slip); ex=x*(1+slip); gross=(e-x)*q
      end
      fees=(ee+ex)*q*fee
      slippage=((ee-e).abs+(ex-x).abs)*q
      funding=t["funding_cost"].to_f; net=gross-fees-slippage-funding
      gross_total+=gross;fees_total+=fees;slippage_total+=slippage;funding_total+=funding;net_total+=net
      wins+=1 if net>0; gross_wins+=gross if gross>0;gross_losses+=gross.abs if gross<0
      equity+=net;peak=[peak,equity].max;drawdown=[drawdown,peak-equity].max
    end
    metrics={"trade_count"=>rows.length,"gross_pnl"=>gross_total.round(8),"fees"=>fees_total.round(8),
      "slippage_cost"=>slippage_total.round(8),"funding_cost"=>funding_total.round(8),"net_pnl"=>net_total.round(8),
      "net_win_rate"=>(wins.to_f/rows.length).round(8),
      "gross_profit_factor"=>(gross_losses.zero? ? nil : (gross_wins/gross_losses).round(8)),
      "max_drawdown"=>drawdown.round(8)}
    report("paper_benchmark_ready_for_human_review",metrics,[],digest)
  end
end
if $PROGRAM_NAME==__FILE__
  puts JSON.pretty_generate(ACATPaperTradingBenchmark.evaluate(JSON.parse(File.read(ARGV.fetch(0)))))
end

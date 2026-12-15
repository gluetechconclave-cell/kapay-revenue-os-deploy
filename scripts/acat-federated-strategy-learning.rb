# frozen_string_literal: true
require "json"
require "digest"

module ACATFederatedStrategyLearning
  module_function

  def canonical(value)
    case value
    when Hash then value.keys.sort.each_with_object({}) { |k,h| h[k]=canonical(value[k]) }
    when Array then value.map { |v| canonical(v) }
    else value
    end
  end
  def digest(value) = "sha256:" + Digest::SHA256.hexdigest(JSON.generate(canonical(value)))

  def validate(input)
    errors=[]
    errors << "input_must_be_object" unless input.is_a?(Hash)
    return errors unless errors.empty?
    errors << "market_window_digest_required" unless input["market_window_digest"].is_a?(String) && input["market_window_digest"].start_with?("sha256:")
    branches=input["branches"]
    errors << "at_least_two_branches_required" unless branches.is_a?(Array) && branches.length >= 2
    if branches.is_a?(Array)
      ids=branches.map { |b| b.is_a?(Hash) ? b["branch_id"] : nil }
      errors << "branch_ids_must_be_unique" unless ids.compact.uniq.length == ids.length
      branches.each do |b|
        unless b.is_a?(Hash) && b["trades"].is_a?(Array) && b["signals"].is_a?(Array)
          errors << "branch_trades_and_signals_required"
          next
        end
        trade_ids=b["trades"].map { |t| t.is_a?(Hash) ? t["sample_id"] : nil }
        errors << "trade_sample_ids_must_be_unique" unless trade_ids.compact.uniq.length == trade_ids.length
        signal_ids=b["signals"].map { |s| s.is_a?(Hash) ? s["sample_id"] : nil }
        errors << "trade_signal_sample_sets_must_match" unless trade_ids.sort == signal_ids.sort
        b["trades"].each do |t|
          errors << "invalid_trade_record" unless t.is_a?(Hash) && t["sample_id"].is_a?(String) &&
            %w[gross_pnl fees slippage funding].all? { |k| t[k].is_a?(Numeric) && t[k].finite? }
        end
        b["signals"].each do |s|
          errors << "invalid_calibration_record" unless s.is_a?(Hash) && s["sample_id"].is_a?(String) &&
            s["probability"].is_a?(Numeric) && s["probability"].between?(0,1) &&
            [0,1,false,true].include?(s["outcome"])
        end
      end
      if branches.length >= 2 && branches.all? { |b| b.is_a?(Hash) && b["trades"].is_a?(Array) }
        sets=branches.map { |b| b["trades"].map { |t| t["sample_id"] }.sort }
        errors << "branches_must_use_identical_trade_samples" unless sets.uniq.length == 1
      end
      if branches.length >= 2 && branches.all? { |b| b.is_a?(Hash) && b["signals"].is_a?(Array) }
        sets=branches.map { |b| b["signals"].map { |s| s["sample_id"] }.sort }
        errors << "branches_must_use_identical_calibration_samples" unless sets.uniq.length == 1
      end
    end
    folds=input["walk_forward_folds"]
    errors << "walk_forward_folds_required" unless folds.is_a?(Array) && !folds.empty?
    if folds.is_a?(Array)
      folds.each do |f|
        unless f.is_a?(Hash) && f["train_sample_ids"].is_a?(Array) && f["test_sample_ids"].is_a?(Array) &&
          !f["test_sample_ids"].empty?
          errors << "invalid_walk_forward_fold"
          next
        end
        errors << "train_test_leakage" unless (f["train_sample_ids"] & f["test_sample_ids"]).empty?
        errors << "duplicate_fold_ids" unless (f["train_sample_ids"]+f["test_sample_ids"]).uniq.length == f["train_sample_ids"].length+f["test_sample_ids"].length
        if branches.is_a?(Array) && branches.all? { |b| b.is_a?(Hash) && b["trades"].is_a?(Array) && b["signals"].is_a?(Array) }
          trade_ids=branches.first["trades"].map { |t| t["sample_id"] }
          signal_ids=branches.first["signals"].map { |s| s["sample_id"] }
          errors << "train_trade_sample_missing" unless (f["train_sample_ids"]-trade_ids).empty?
          errors << "train_calibration_sample_missing" unless (f["train_sample_ids"]-signal_ids).empty?
          errors << "holdout_trade_sample_missing" unless (f["test_sample_ids"]-trade_ids).empty?
          errors << "holdout_calibration_sample_missing" unless (f["test_sample_ids"]-signal_ids).empty?
        end
      end
    end
    errors.uniq.sort
  end

  def metrics(branch, sample_ids: nil)
    trades=sample_ids ? branch["trades"].select { |t| sample_ids.include?(t["sample_id"]) } : branch["trades"]
    net=trades.map { |t| t["gross_pnl"]-t["fees"]-t["slippage"]-t["funding"] }
    total=net.sum
    equity=0.0
    peak=0.0
    max_dd=0.0
    net.each { |v| equity+=v; peak=[peak,equity].max; max_dd=[max_dd,peak-equity].max }
    wins=net.count { |v| v>0 }
    gross_profit=net.select { |v| v>0 }.sum
    gross_loss=net.select { |v| v<0 }.sum.abs
    pf=gross_loss.zero? ? (gross_profit>0 ? nil : nil) : gross_profit/gross_loss
    signals=sample_ids ? branch["signals"].select { |s| sample_ids.include?(s["sample_id"]) } : branch["signals"]
    brier=signals.empty? ? nil : signals.sum { |s| p=s["probability"].to_f; y=(s["outcome"]==true || s["outcome"]==1) ? 1.0 : 0.0; (p-y)**2 }/signals.length
    bins=(0...10).map { |i| signals.select { |s| s["probability"]>=i/10.0 && (s["probability"]<(i+1)/10.0 || i==9) } }
    ece=signals.empty? ? nil : bins.sum do |bucket|
      next 0.0 if bucket.empty?
      confidence=bucket.sum { |s| s["probability"] }/bucket.length
      accuracy=bucket.count { |s| s["outcome"]==true || s["outcome"]==1 }.to_f/bucket.length
      bucket.length.to_f/signals.length*(confidence-accuracy).abs
    end
    { "trade_count"=>net.length, "net_pnl"=>total, "win_rate"=>net.empty? ? nil : wins.to_f/net.length,
      "profit_factor"=>pf, "max_drawdown"=>max_dd, "brier_score"=>brier,
      "expected_calibration_error"=>ece, "calibration_sample_count"=>signals.length }
  end

  def evaluate(input, min_improvement: 0.0, max_drawdown: nil, max_brier: nil)
    errors=validate(input)
    return { "decision"=>"quarantine", "reasons"=>errors } unless errors.empty?
    results=input["branches"].map { |b| { "branch_id"=>b["branch_id"], "metrics"=>metrics(b) } }
    baseline_id=input["baseline_branch_id"]
    baseline=results.find { |r| r["branch_id"]==baseline_id }
    return { "decision"=>"quarantine", "reasons"=>["baseline_branch_not_found"] } unless baseline
    baseline_net=baseline["metrics"]["net_pnl"]
    comparisons=results.map do |r|
      m=r["metrics"]
      improvement=m["net_pnl"]-baseline_net
      guards=[]
      guards << "minimum_net_improvement_not_met" if r["branch_id"]!=baseline_id && improvement < min_improvement
      guards << "max_drawdown_exceeded" if max_drawdown && m["max_drawdown"]>max_drawdown
      guards << "brier_score_exceeded" if max_brier && m["brier_score"] && m["brier_score"]>max_brier
      { "branch_id"=>r["branch_id"], "net_pnl_delta_vs_baseline"=>improvement,
        "guardrails"=>guards, "eligible_for_human_review"=>guards.empty? }
    end
    fold_results=input["walk_forward_folds"].map do |f|
      holdout=input["branches"].map do |branch|
        { "branch_id"=>branch["branch_id"],
          "holdout_metrics"=>metrics(branch, sample_ids: f["test_sample_ids"]) }
      end
      { "fold_id"=>f["fold_id"], "train_count"=>f["train_sample_ids"].length,
        "holdout_count"=>f["test_sample_ids"].length, "leakage_free"=>true,
        "holdout_metrics"=>holdout, "promotion_authority"=>false }
    end
    report={ "schema"=>"acat.federated-strategy-learning-report", "version"=>1,
      "market_window_digest"=>input["market_window_digest"], "metrics"=>results,
      "comparisons"=>comparisons, "walk_forward"=>fold_results,
      "decision"=>"human_review_required", "automatic_winner"=>false,
      "authority"=>{ "market_data_fetched"=>false, "orders_submitted"=>false,
        "portfolio_changed"=>false, "strategy_promoted"=>false, "memory_written"=>false,
        "live_trading_enabled"=>false } }
    report["report_digest"]=digest(report)
    report
  end
end

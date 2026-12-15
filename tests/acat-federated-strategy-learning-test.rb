# frozen_string_literal: true
require "minitest/autorun"
require_relative "../scripts/acat-federated-strategy-learning"

class ACATFederatedStrategyLearningTest < Minitest::Test
  def branch(id, pnl)
    { "branch_id"=>id,
      "trades"=>[
        {"sample_id"=>"s1","gross_pnl"=>pnl,"fees"=>0.1,"slippage"=>0.05,"funding"=>0.01},
        {"sample_id"=>"s2","gross_pnl"=>-0.2,"fees"=>0.01,"slippage"=>0.02,"funding"=>0},
        {"sample_id"=>"s3","gross_pnl"=>0.12,"fees"=>0.01,"slippage"=>0.01,"funding"=>0},
        {"sample_id"=>"s4","gross_pnl"=>-0.04,"fees"=>0.01,"slippage"=>0.01,"funding"=>0}
      ],
      "signals"=>[
        {"sample_id"=>"s1","probability"=>0.8,"outcome"=>1},
        {"sample_id"=>"s2","probability"=>0.3,"outcome"=>0},
        {"sample_id"=>"s3","probability"=>0.65,"outcome"=>1},
        {"sample_id"=>"s4","probability"=>0.25,"outcome"=>0}
      ] }
  end
  def input
    { "market_window_digest"=>"sha256:window-abc", "baseline_branch_id"=>"baseline",
      "branches"=>[branch("baseline",0.5),branch("candidate",0.8)],
      "walk_forward_folds"=>[
        {"fold_id"=>"wf-1","train_sample_ids"=>%w[s1 s2],"test_sample_ids"=>%w[s3 s4]},
        {"fold_id"=>"wf-2","train_sample_ids"=>%w[s1 s3],"test_sample_ids"=>%w[s2 s4]}
      ] }
  end

  def test_evaluates_net_cost_adjusted_metrics_and_calibration
    r=ACATFederatedStrategyLearning.evaluate(input,min_improvement:0.1,max_drawdown:1,max_brier:0.2)
    assert_equal "human_review_required",r["decision"]
    assert_equal false,r["automatic_winner"]
    assert_operator r["metrics"][1]["metrics"]["net_pnl"], :>, r["metrics"][0]["metrics"]["net_pnl"]
    assert r["metrics"][1]["metrics"]["brier_score"]
    assert_equal 2,r["walk_forward"].length
    assert_equal 2,r["walk_forward"][0]["holdout_metrics"][0]["holdout_metrics"]["trade_count"]
    assert_equal false,r["walk_forward"][0]["holdout_metrics"][1]["promotion_authority"] == true
  end

  def test_deterministic_digest
    a=ACATFederatedStrategyLearning.evaluate(input)
    b=ACATFederatedStrategyLearning.evaluate(input)
    assert_equal a["report_digest"],b["report_digest"]
  end

  def test_rejects_different_market_samples
    x=input
    x["branches"][1]["trades"][1]["sample_id"]="different"
    assert_includes ACATFederatedStrategyLearning.validate(x),"branches_must_use_identical_trade_samples"
  end

  def test_rejects_trade_signal_sample_mismatch
    x=input
    x["branches"][0]["signals"][0]["sample_id"]="not-the-trade"
    assert_includes ACATFederatedStrategyLearning.validate(x),"trade_signal_sample_sets_must_match"
  end

  def test_rejects_train_holdout_leakage
    x=input
    x["walk_forward_folds"][0]["train_sample_ids"] << "s3"
    assert_includes ACATFederatedStrategyLearning.validate(x),"train_test_leakage"
  end

  def test_rejects_probability_outside_range
    x=input
    x["branches"][0]["signals"][0]["probability"]=1.2
    assert_includes ACATFederatedStrategyLearning.validate(x),"invalid_calibration_record"
  end

  def test_rejects_holdout_sample_not_present_in_evidence
    x=input
    x["walk_forward_folds"][0]["test_sample_ids"]=["not-in-window"]
    assert_includes ACATFederatedStrategyLearning.validate(x),"holdout_trade_sample_missing"
  end

  def test_missing_baseline_is_quarantined
    x=input
    x["baseline_branch_id"]="unknown"
    assert_equal "quarantine",ACATFederatedStrategyLearning.evaluate(x)["decision"]
  end

  def test_drawdown_guardrail_holds_candidate_for_review
    x=input
    x["branches"][1]["trades"][1]["gross_pnl"]=-4.0
    r=ACATFederatedStrategyLearning.evaluate(x,max_drawdown:1)
    candidate=r["comparisons"].find { |c| c["branch_id"]=="candidate" }
    assert_includes candidate["guardrails"],"max_drawdown_exceeded"
    assert_equal false,candidate["eligible_for_human_review"]
  end

  def test_never_promotes_automatically
    r=ACATFederatedStrategyLearning.evaluate(input)
    assert_equal false,r["authority"]["strategy_promoted"]
    assert_equal false,r["authority"]["live_trading_enabled"]
  end
end

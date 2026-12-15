# frozen_string_literal: true
require "json"
require "digest"
module ACAT
 module VerifiedEvolutionLoop
  module_function
  def canonical(v)
   case v
   when Hash then v.keys.sort.each_with_object({}){|k,o|o[k]=canonical(v[k])}
   when Array then v.map{|x|canonical(x)}
   else v end
  end
  def digest(v); "sha256:#{Digest::SHA256.hexdigest(JSON.generate(canonical(v)))}"; end
  def valid_digest?(v); v.is_a?(String)&&v.match?(/\Asha256:[0-9a-f]{64}\z/); end
  def metrics(rows)
   return nil if rows.empty?
   n=rows.length
   {"case_count"=>n,"accuracy"=>rows.count{|r|r["correct"]}.to_f/n,
    "brier_score"=>rows.sum{|r|(r["confidence"]-(r["correct"] ? 1.0 : 0.0))**2}/n,
    "mean_latency_ms"=>rows.sum{|r|r["latency_ms"]}.to_f/n,
    "mean_cost_microunits"=>rows.sum{|r|r["cost_microunits"]}.to_f/n}
  end
  def dominates?(a,b)
   a["accuracy"]>=b["accuracy"]&&a["brier_score"]<=b["brier_score"]&&
    a["mean_latency_ms"]<=b["mean_latency_ms"]&&a["mean_cost_microunits"]<=b["mean_cost_microunits"]&&
    (a["accuracy"]>b["accuracy"]||a["brier_score"]<b["brier_score"]||
     a["mean_latency_ms"]<b["mean_latency_ms"]||a["mean_cost_microunits"]<b["mean_cost_microunits"])
  end
  def report(id,decision,proposals,results,holds,errors)
   r={"schema"=>"acat.verified-evolution-loop-report","version"=>1,"experiment_id"=>id,
    "decision"=>decision,"proposed_strategy_policy"=>proposals.sort.to_h,"cohort_results"=>results.sort_by{|x|x["cohort_id"]},
    "holds"=>holds.uniq.sort,"quarantine_reasons"=>errors.uniq.sort,
    "authority"=>{"model_updated"=>false,"prompt_changed"=>false,"policy_changed"=>false,"runtime_route_changed"=>false,
     "provider_invoked"=>false,"task_dispatched"=>false,"memory_written"=>false,"database_written"=>false,
     "trust_changed"=>false,"permissions_changed"=>false,"budget_changed"=>false,"production_mutation"=>false,
     "merge_authorized"=>false,"deployment_authorized"=>false,"human_review_required"=>true},
    "limitations"=>["offline evaluation of supplied observations only","source provenance and measurements are not independently authenticated",
     "train/holdout separation does not prove representativeness or prevent external leakage","passing guardrails do not establish causal improvement or future performance"]}
   r["report_digest"]=digest(r);r
  end
  def evaluate(input)
   return report(nil,"quarantine",{},[],[],["input_not_object"]) unless input.is_a?(Hash)
   m=input["manifest"].is_a?(Hash) ? input["manifest"] : {}
   obs=input["observations"].is_a?(Array) ? input["observations"] : []
   baseline=input["baseline_policy"].is_a?(Hash) ? input["baseline_policy"] : {}
   errors=[];holds=[];proposals={};results=[];id=m["experiment_id"]
   errors<<"experiment_id_invalid" unless id.is_a?(String)&&id.match?(/\A[a-zA-Z0-9:_-]{3,120}\z/)
   errors<<"dataset_digest_invalid" unless valid_digest?(m["dataset_digest"])
   errors<<"policy_version_invalid" unless m["policy_version"].is_a?(String)&&!m["policy_version"].empty?
   strategies=m["strategy_ids"].is_a?(Array) ? m["strategy_ids"] : []
   cohorts=m["cohort_ids"].is_a?(Array) ? m["cohort_ids"] : []
   errors<<"strategy_registry_invalid" if strategies.length<2||strategies.uniq.length!=strategies.length||strategies.any?{|x|!x.is_a?(String)||x.empty?}
   errors<<"cohort_registry_invalid" if cohorts.empty?||cohorts.uniq.length!=cohorts.length||cohorts.any?{|x|!x.is_a?(String)||x.empty?}
   min_train=m["minimum_train_cases_per_cohort"];min_hold=m["minimum_holdout_cases_per_cohort"]
   errors<<"sample_floors_invalid" unless min_train.is_a?(Integer)&&min_train>=2&&min_hold.is_a?(Integer)&&min_hold>=2
   g=m["guardrails"].is_a?(Hash) ? m["guardrails"] : {}
   {"minimum_accuracy_delta"=>->(v){v.is_a?(Numeric)&&v.finite?&&v.between?(-1,1)},
    "maximum_brier_delta"=>->(v){v.is_a?(Numeric)&&v.finite?&&v.between?(0,1)},
    "maximum_latency_ratio"=>->(v){v.is_a?(Numeric)&&v.finite?&&v>=0},
    "maximum_cost_ratio"=>->(v){v.is_a?(Numeric)&&v.finite?&&v>=0}}.each{|k,check|errors<<"guardrail_invalid:#{k}" unless check.call(g[k])}
   errors<<"baseline_policy_invalid" unless cohorts.all?{|c|strategies.include?(baseline[c])}
   return report(id,"quarantine",{},[],holds,errors) unless errors.empty?
   rows=[];pairs={};task_splits={}
   obs.each do |o|
    unless o.is_a?(Hash);errors<<"observation_not_object";next;end
    tid=o["task_id"];cohort=o["cohort_id"];split=o["split"];strategy=o["strategy_id"];v=o["outcome"].is_a?(Hash) ? o["outcome"] : {}
    errors<<"observation_identity_invalid" unless tid.is_a?(String)&&!tid.empty?
    errors<<"unknown_cohort:#{tid}" unless cohorts.include?(cohort)
    errors<<"invalid_split:#{tid}" unless %w[train holdout].include?(split)
    errors<<"unknown_strategy:#{tid}" unless strategies.include?(strategy)
    key=[tid,strategy]
    errors<<"duplicate_task_strategy:#{tid}:#{strategy}" if pairs[key]
    pairs[key]=true
    previous=task_splits[tid]
    errors<<"task_split_or_cohort_collision:#{tid}" if previous&&previous!=[cohort,split]
    task_splits[tid]=[cohort,split]
    correct=v["correct"];confidence=v["confidence"];latency=v["latency_ms"];cost=v["cost_microunits"]
    errors<<"invalid_correctness:#{tid}" unless [true,false].include?(correct)
    errors<<"invalid_confidence:#{tid}" unless confidence.is_a?(Numeric)&&confidence.finite?&&confidence.between?(0,1)
    errors<<"invalid_latency:#{tid}" unless latency.is_a?(Numeric)&&latency.finite?&&latency>=0
    errors<<"invalid_cost:#{tid}" unless cost.is_a?(Numeric)&&cost.finite?&&cost>=0
    sources=o["source_ids"]
    holds<<"source_provenance_missing:#{tid}:#{strategy}" unless sources.is_a?(Array)&&!sources.empty?&&sources.all?{|x|x.is_a?(String)&&!x.empty?}
    if [true,false].include?(correct)&&confidence.is_a?(Numeric)&&confidence.finite?&&confidence.between?(0,1)&&latency.is_a?(Numeric)&&latency.finite?&&latency>=0&&cost.is_a?(Numeric)&&cost.finite?&&cost>=0
     rows<<{"task_id"=>tid,"cohort_id"=>cohort,"split"=>split,"strategy_id"=>strategy,"correct"=>correct,
      "confidence"=>confidence,"latency_ms"=>latency,"cost_microunits"=>cost}
    end
   end
   task_splits.each do |tid,(cohort,split)|
    found=rows.select{|r|r["task_id"]==tid}.map{|r|r["strategy_id"]}.sort
    errors<<"strategy_coverage_incomplete:#{tid}" unless found==strategies.sort
   end
   return report(id,"quarantine",{},[],holds,errors) unless errors.empty?
   cohorts.each do |cohort|
    train_ids=task_splits.select{|_,v|v==[cohort,"train"]}.keys
    hold_ids=task_splits.select{|_,v|v==[cohort,"holdout"]}.keys
    holds<<"minimum_train_sample_not_met:#{cohort}" if train_ids.length<min_train
    holds<<"minimum_holdout_sample_not_met:#{cohort}" if hold_ids.length<min_hold
    train_metrics=strategies.map do |strategy|
     metric=metrics(rows.select{|r|r["cohort_id"]==cohort&&r["split"]=="train"&&r["strategy_id"]==strategy})
     metric&&metric.merge("strategy_id"=>strategy)
    end.compact
    frontier=train_metrics.reject{|candidate|train_metrics.any?{|other|other["strategy_id"]!=candidate["strategy_id"]&&dominates?(other,candidate)}}
    if frontier.length!=1
     holds<<"training_pareto_frontier_ambiguous:#{cohort}"
     next
    end
    selected=frontier.first["strategy_id"];proposals[cohort]=selected
    adaptive=metrics(rows.select{|r|r["cohort_id"]==cohort&&r["split"]=="holdout"&&r["strategy_id"]==selected})
    base=metrics(rows.select{|r|r["cohort_id"]==cohort&&r["split"]=="holdout"&&r["strategy_id"]==baseline[cohort]})
    if !adaptive||!base
     holds<<"holdout_metrics_unavailable:#{cohort}"
     next
    end
    accuracy_delta=adaptive["accuracy"]-base["accuracy"]
    brier_delta=adaptive["brier_score"]-base["brier_score"]
    latency_ratio=base["mean_latency_ms"].zero? ? (adaptive["mean_latency_ms"].zero? ? 1.0 : nil) : adaptive["mean_latency_ms"]/base["mean_latency_ms"]
    cost_ratio=base["mean_cost_microunits"].zero? ? (adaptive["mean_cost_microunits"].zero? ? 1.0 : nil) : adaptive["mean_cost_microunits"]/base["mean_cost_microunits"]
    passed=!latency_ratio.nil?&&!cost_ratio.nil?&&accuracy_delta>=g["minimum_accuracy_delta"]&&
     brier_delta<=g["maximum_brier_delta"]&&latency_ratio<=g["maximum_latency_ratio"]&&cost_ratio<=g["maximum_cost_ratio"]
    holds<<"holdout_guardrail_failed:#{cohort}" unless passed
    results<<{"cohort_id"=>cohort,"training_metrics"=>train_metrics.sort_by{|x|x["strategy_id"]},
     "training_pareto_frontier"=>frontier.map{|x|x["strategy_id"]}.sort,"proposed_strategy_id"=>selected,
     "baseline_strategy_id"=>baseline[cohort],"holdout_adaptive_metrics"=>adaptive,"holdout_baseline_metrics"=>base,
     "guardrail_deltas"=>{"accuracy"=>accuracy_delta,"brier_score"=>brier_delta,"latency_ratio"=>latency_ratio,
      "cost_ratio"=>cost_ratio,"passed"=>passed}}
   end
   decision=holds.empty?&&proposals.length==cohorts.length ? "evolution_candidate_valid_for_human_review" : "hold"
   report(id,decision,proposals,results,holds,[])
  end
 end
end
if $PROGRAM_NAME==__FILE__
 puts JSON.pretty_generate(ACAT::VerifiedEvolutionLoop.evaluate(JSON.parse(File.read(ARGV.fetch(0)))))
end

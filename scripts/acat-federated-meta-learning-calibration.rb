# frozen_string_literal: true
require "json"
require "digest"
require "set"
module ACAT
 module FederatedMetaLearningCalibration
  module_function
  def canonical(v); case v; when Hash then v.keys.sort.each_with_object({}){|k,o|o[k]=canonical(v[k])}; when Array then v.map{|x|canonical(x)}; else v end; end
  def digest(v); "sha256:#{Digest::SHA256.hexdigest(JSON.generate(canonical(v)))}"; end
  def valid_digest?(v); v.is_a?(String)&&v.match?(/\Asha256:[0-9a-f]{64}\z/); end
  def mean(a); a.empty? ? nil : a.sum.to_f/a.length; end
  def metrics(rows)
   return nil if rows.empty?
   n=rows.length
   {"case_count"=>n,"accuracy"=>rows.count{|r|r["correct"]}.to_f/n,
    "brier_score"=>rows.sum{|r|(r["confidence"]-(r["correct"] ? 1.0 : 0.0))**2}/n,
    "mean_latency_ms"=>mean(rows.map{|r|r["latency_ms"]}),
    "mean_cost_microunits"=>mean(rows.map{|r|r["cost_microunits"]})}
  end
  def dominates?(a,b)
   dirs={"accuracy"=>:max,"brier_score"=>:min,"mean_latency_ms"=>:min,"mean_cost_microunits"=>:min}
   dirs.all?{|k,d|d==:max ? a[k]>=b[k] : a[k]<=b[k]} &&
    dirs.any?{|k,d|d==:max ? a[k]>b[k] : a[k]<b[k]}
  end
  def report(decision,bid,policy,cohorts,holds,bad)
   r={"schema"=>"acat.federated-meta-learning-calibration-report","version"=>1,"benchmark_id"=>bid,
    "decision"=>decision,"proposed_policy"=>policy,"cohort_results"=>cohorts,
    "holds"=>holds.uniq.sort,"quarantine_reasons"=>bad.uniq.sort,
    "interpretation"=>{"recommendation_is_offline_and_review_only"=>true,"training_and_holdout_are_disjoint"=>true,
     "pareto_frontier_is_not_a_single_winner"=>true,"brier_score_measures_probability_calibration_not_truth"=>true},
    "authority"=>{"runtime_route_changed"=>false,"model_updated"=>false,"prompt_or_policy_changed"=>false,
     "memory_written"=>false,"trust_changed"=>false,"permissions_changed"=>false,"budget_changed"=>false,
     "provider_invoked"=>false,"production_mutation"=>false,"human_review_required"=>true},
    "limitations"=>["offline evaluation of supplied observations only","source IDs and measurements are not independently authenticated",
     "train/holdout separation does not establish representativeness","unique Pareto strategy is a review candidate, not an autonomous route decision"]}
   r["report_digest"]=digest(r);r
  end
  def evaluate(input)
   return report("quarantine",nil,{},[],[],["input_not_object"]) unless input.is_a?(Hash)
   m=input["manifest"].is_a?(Hash) ? input["manifest"] : {}
   obs=input["observations"].is_a?(Array) ? input["observations"] : []
   base=input["baseline_policy"].is_a?(Hash) ? input["baseline_policy"] : {}
   holds=[];bad=[];bid=m["benchmark_id"]
   bad<<"benchmark_id_missing" unless bid.is_a?(String)&&!bid.empty?
   bad<<"dataset_digest_invalid" unless valid_digest?(m["dataset_digest"])
   bad<<"policy_version_missing" unless m["policy_version"].is_a?(String)&&!m["policy_version"].empty?
   strategies=m["strategy_ids"].is_a?(Array) ? m["strategy_ids"] : []
   cohorts=m["cohort_ids"].is_a?(Array) ? m["cohort_ids"] : []
   bad<<"strategy_registry_invalid" if strategies.length<2||strategies.uniq.length!=strategies.length||strategies.any?{|x|!x.is_a?(String)||x.empty?}
   bad<<"cohort_registry_invalid" if cohorts.empty?||cohorts.uniq.length!=cohorts.length||cohorts.any?{|x|!x.is_a?(String)||x.empty?}
   min_train=m["minimum_train_cases_per_cohort"];min_hold=m["minimum_holdout_cases_per_cohort"]
   bad<<"minimum_sample_floor_invalid" unless min_train.is_a?(Integer)&&min_train>=2&&min_hold.is_a?(Integer)&&min_hold>=2
   g=m["guardrails"].is_a?(Hash) ? m["guardrails"] : {}
   %w[minimum_accuracy_delta maximum_brier_delta maximum_latency_ratio maximum_cost_ratio].each do |k|
    bad<<"guardrail_invalid:#{k}" unless g[k].is_a?(Numeric)&&g[k].finite?&&g[k]>=0
   end
   bad<<"baseline_policy_incomplete" unless cohorts.all?{|c|strategies.include?(base[c])}
   rows=[];task_index={};seen=Set.new
   obs.each do |o|
    unless o.is_a?(Hash)&&o["task_id"].is_a?(String)&&!o["task_id"].empty?;bad<<"observation_identity_invalid";next;end
    t=o["task_id"];c=o["cohort_id"];sp=o["split"];s=o["strategy_id"];v=o["outcome"].is_a?(Hash) ? o["outcome"] : {}
    bad<<"unknown_cohort:#{t}" unless cohorts.include?(c)
    bad<<"invalid_split:#{t}" unless %w[train holdout].include?(sp)
    bad<<"unknown_strategy:#{t}" unless strategies.include?(s)
    bad<<"duplicate_task_strategy:#{t}:#{s}" if seen.include?([t,s]);seen.add([t,s])
    bad<<"task_split_or_cohort_collision:#{t}" if task_index.key?(t)&&task_index[t]!=[c,sp]
    task_index[t]=[c,sp]
    correct=v["correct"];conf=v["confidence"];lat=v["latency_ms"];cost=v["cost_microunits"]
    bad<<"invalid_correctness:#{t}:#{s}" unless [true,false].include?(correct)
    bad<<"invalid_confidence:#{t}:#{s}" unless conf.is_a?(Numeric)&&conf.finite?&&conf.between?(0.0,1.0)
    bad<<"invalid_latency:#{t}:#{s}" unless lat.is_a?(Numeric)&&lat.finite?&&lat>=0
    bad<<"invalid_cost:#{t}:#{s}" unless cost.is_a?(Numeric)&&cost.finite?&&cost>=0
    src=o["source_ids"];holds<<"source_provenance_missing:#{t}:#{s}" unless src.is_a?(Array)&&!src.empty?&&src.all?{|x|x.is_a?(String)&&!x.empty?}
    if [true,false].include?(correct)&&conf.is_a?(Numeric)&&conf.finite?&&conf.between?(0.0,1.0)&&lat.is_a?(Numeric)&&lat.finite?&&lat>=0&&cost.is_a?(Numeric)&&cost.finite?&&cost>=0
     rows<<{"task_id"=>t,"cohort_id"=>c,"split"=>sp,"strategy_id"=>s,"correct"=>correct,"confidence"=>conf,
      "latency_ms"=>lat,"cost_microunits"=>cost,"source_ids"=>src}
    end
   end
   task_index.each do |t,(c,sp)|
    found=rows.select{|r|r["task_id"]==t}.map{|r|r["strategy_id"]}.sort
    bad<<"strategy_coverage_invalid:#{t}" unless found==strategies.sort
   end
   proposed={};results=[]
   cohorts.each do |cohort|
    train=task_index.select{|_,v|v==[cohort,"train"]}.keys
    hold=task_index.select{|_,v|v==[cohort,"holdout"]}.keys
    holds<<"minimum_train_sample_not_met:#{cohort}" if train.length<min_train.to_i
    holds<<"minimum_holdout_sample_not_met:#{cohort}" if hold.length<min_hold.to_i
    sm=strategies.map{|s|x=metrics(rows.select{|r|r["cohort_id"]==cohort&&r["split"]=="train"&&r["strategy_id"]==s});x&&x.merge("strategy_id"=>s)}.compact
    frontier=sm.reject{|x|sm.any?{|y|x["strategy_id"]!=y["strategy_id"]&&dominates?(y,x)}}
    proposed[cohort]=frontier.first["strategy_id"] if frontier.length==1
    holds<<"training_pareto_frontier_ambiguous:#{cohort}" unless frontier.length==1
    selected=proposed[cohort];baseline=base[cohort]
    ar=metrics(rows.select{|r|r["cohort_id"]==cohort&&r["split"]=="holdout"&&r["strategy_id"]==selected})
    br=metrics(rows.select{|r|r["cohort_id"]==cohort&&r["split"]=="holdout"&&r["strategy_id"]==baseline})
    gr={}
    if ar&&br
     ad=ar["accuracy"]-br["accuracy"];bd=ar["brier_score"]-br["brier_score"]
     lr=br["mean_latency_ms"].zero? ? (ar["mean_latency_ms"].zero? ? 1.0 : nil) : ar["mean_latency_ms"]/br["mean_latency_ms"]
     cr=br["mean_cost_microunits"].zero? ? (ar["mean_cost_microunits"].zero? ? 1.0 : nil) : ar["mean_cost_microunits"]/br["mean_cost_microunits"]
     passed=!lr.nil?&&!cr.nil?&&ad>=g.fetch("minimum_accuracy_delta",Float::INFINITY)&&bd<=g.fetch("maximum_brier_delta",-Float::INFINITY)&&lr<=g.fetch("maximum_latency_ratio",-Float::INFINITY)&&cr<=g.fetch("maximum_cost_ratio",-Float::INFINITY)
     gr={"accuracy_delta"=>ad,"brier_delta"=>bd,"latency_ratio"=>lr,"cost_ratio"=>cr,"passed"=>passed}
     holds<<"holdout_guardrail_failed:#{cohort}" unless passed
    else
     holds<<"holdout_metrics_unavailable:#{cohort}"
    end
    results<<{"cohort_id"=>cohort,"training_strategy_metrics"=>sm.sort_by{|x|x["strategy_id"]},
     "training_pareto_frontier"=>frontier.map{|x|x["strategy_id"]}.sort,"proposed_strategy_id"=>selected,
     "baseline_strategy_id"=>baseline,"holdout_adaptive_metrics"=>ar,"holdout_baseline_metrics"=>br,"guardrails"=>gr}
   end
   decision=bad.any? ? "quarantine" : (holds.any?||proposed.length!=cohorts.length ? "hold" : "adaptive_strategy_policy_valid_for_human_review")
   report(decision,bid,proposed,results,holds,bad)
  end
 end
end
if $PROGRAM_NAME==__FILE__
 input=JSON.parse(File.read(ARGV.fetch(0)))
 puts JSON.pretty_generate(ACAT::FederatedMetaLearningCalibration.evaluate(input))
end

# frozen_string_literal: true
require "json"; require "digest"; require "set"
module ACAT
 module FederatedAdaptiveIntelligenceBenchmark
  LABELS=%w[supported refuted conflict insufficient].freeze
  module_function
  def canonical(v);case v;when Hash then v.keys.sort.each_with_object({}){|k,o|o[k]=canonical(v[k])};when Array then v.map{|x|canonical(x)};else v end;end
  def digest(v);"sha256:#{Digest::SHA256.hexdigest(JSON.generate(canonical(v)))}";end
  def valid_digest?(v);v.is_a?(String)&&v.match?(/\Asha256:[0-9a-f]{64}\z/);end
  def ratio(n,d);d.zero? ? nil : n.to_f/d;end
  def mean(a);a.empty? ? nil : a.sum.to_f/a.length;end
  def report(decision,bid,metrics,frontier,holds,bad)
   r={"schema"=>"acat.federated-adaptive-intelligence-benchmark-report","version"=>1,"benchmark_id"=>bid,"decision"=>decision,"candidate_metrics"=>metrics,"pareto_frontier_candidate_ids"=>frontier,"holds"=>holds.uniq.sort,"quarantine_reasons"=>bad.uniq.sort,
   "interpretation"=>{"pareto_frontier_is_not_a_single_winner"=>true,"metrics_are_descriptive_not_future_guarantees"=>true,"null_metrics_mean_denominator_unavailable"=>true,"source_overlap_is_dependence_warning_not_independence_proof"=>true},
   "authority"=>{"model_updated"=>false,"prompt_or_policy_changed"=>false,"candidate_promoted"=>false,"route_selected"=>false,"trust_changed"=>false,"permissions_changed"=>false,"budget_changed"=>false,"memory_written"=>false,"production_mutation"=>false,"human_review_required"=>true},
   "limitations"=>["offline_benchmark_only","metrics_depend_on_label_quality_and_dataset_representativeness","latency_and_cost_are_candidate_supplied_not_independently_instrumented","pareto_dominance_does_not_prove_causal_improvement_or_generalization","independent_review_and_source_independence_require_separate_verification"]}
   r["report_digest"]=digest(r);r
  end
  def evaluate(input)
   return report("quarantine",nil,[],[],[],["input_not_object"]) unless input.is_a?(Hash)
   m=input["manifest"].is_a?(Hash) ? input["manifest"] : {};candidates=input["candidates"].is_a?(Array) ? input["candidates"] : [];h=[];b=[]
   bid=m["benchmark_id"];b<<"benchmark_id_missing" unless bid.is_a?(String)&&!bid.empty?
   b<<"dataset_digest_invalid" unless valid_digest?(m["dataset_digest"])
   b<<"policy_version_missing" unless m["policy_version"].is_a?(String)&&!m["policy_version"].empty?
   b<<"evaluation_time_missing" unless m["evaluation_time"].is_a?(String)&&!m["evaluation_time"].empty?
   h<<"label_provenance_missing" if m["label_provenance"].to_s.empty?
   h<<"independent_review_missing" unless m["independent_review"]==true
   cases=m["cases"].is_a?(Array) ? m["cases"] : [];min=m["minimum_cases"].is_a?(Integer)&&m["minimum_cases"]>=2 ? m["minimum_cases"] : 5
   h<<"minimum_case_count_not_met" if cases.length<min
   ids=[];gold={}
   cases.each do |x|
    unless x.is_a?(Hash)&&x["case_id"].is_a?(String)&&!x["case_id"].empty?;b<<"benchmark_case_identity_invalid";next;end
    b<<"duplicate_benchmark_case_id:#{x["case_id"]}" if ids.include?(x["case_id"]);ids<<x["case_id"]
    b<<"invalid_gold_label:#{x["case_id"]}" unless LABELS.include?(x["gold_label"])
    h<<"case_label_source_missing:#{x["case_id"]}" if x["label_source"].to_s.empty?
    gold[x["case_id"]]=x["gold_label"] if LABELS.include?(x["gold_label"])
   end
   b<<"benchmark_cases_missing" if cases.empty?
   seen=[];metrics=[]
   candidates.each do |c|
    unless c.is_a?(Hash)&&c["candidate_id"].is_a?(String)&&!c["candidate_id"].empty?;b<<"candidate_identity_invalid";next;end
    id=c["candidate_id"];b<<"duplicate_candidate_id:#{id}" if seen.include?(id);seen<<id
    h<<"candidate_model_version_missing:#{id}" if c["model_version"].to_s.empty?
    h<<"candidate_method_missing:#{id}" if c["method"].to_s.empty?
    h<<"candidate_independent_review_missing:#{id}" unless c["independent_review"]==true
    results=c["results"].is_a?(Array) ? c["results"] : [];rids=[];rows=[]
    results.each do |r|
     unless r.is_a?(Hash)&&r["case_id"].is_a?(String);b<<"candidate_result_identity_invalid:#{id}";next;end
     cid=r["case_id"];b<<"duplicate_candidate_case:#{id}:#{cid}" if rids.include?(cid);rids<<cid
     b<<"unknown_candidate_case:#{id}:#{cid}" unless gold.key?(cid)
     label=r["predicted_label"];b<<"invalid_predicted_label:#{id}:#{cid}" unless LABELS.include?(label)
     conf=r["confidence"];b<<"invalid_confidence:#{id}:#{cid}" unless conf.is_a?(Numeric)&&conf.finite?&&conf.between?(0.0,1.0)
     lat=r["latency_ms"];b<<"invalid_latency:#{id}:#{cid}" unless lat.is_a?(Numeric)&&lat.finite?&&lat>=0
     cost=r["cost_microunits"];b<<"invalid_cost:#{id}:#{cid}" unless cost.is_a?(Integer)&&cost>=0
     src=r["source_ids"].is_a?(Array) ? r["source_ids"].select{|s|s.is_a?(String)&&!s.empty?}.uniq : []
     h<<"candidate_sources_missing:#{id}:#{cid}" if src.empty?
     if gold.key?(cid)&&LABELS.include?(label)&&conf.is_a?(Numeric)&&conf.finite?&&conf.between?(0.0,1.0)&&lat.is_a?(Numeric)&&lat.finite?&&lat>=0&&cost.is_a?(Integer)&&cost>=0
      rows<<{"case_id"=>cid,"gold"=>gold[cid],"predicted"=>label,"confidence"=>conf,"latency_ms"=>lat,"cost"=>cost,"sources"=>src}
     end
    end
    h<<"candidate_case_coverage_incomplete:#{id}" unless (ids-rids).empty?&&(rids-ids).empty?&&rows.length==cases.length
    next unless rows.length==cases.length&&rows.map{|r|r["case_id"]}.uniq.length==cases.length
    n=rows.length;correct=rows.count{|r|r["gold"]==r["predicted"]};tp=rows.count{|r|r["gold"]=="conflict"&&r["predicted"]=="conflict"};fp=rows.count{|r|r["gold"]!="conflict"&&r["predicted"]=="conflict"};fn=rows.count{|r|r["gold"]=="conflict"&&r["predicted"]!="conflict"}
    prec=ratio(tp,tp+fp);rec=ratio(tp,tp+fn);f1=prec.nil?||rec.nil?||prec+rec==0 ? nil : 2*prec*rec/(prec+rec)
    sets=rows.map{|r|r["sources"].to_set};pairs=[];sets.each_with_index{|a,i|((i+1)...sets.length).each{|j|u=a|sets[j];pairs<<(u.empty? ? 0.0 : (a&sets[j]).length.to_f/u.length)}}
    metrics<<{"candidate_id"=>id,"case_count"=>n,"accuracy"=>correct.to_f/n,"conflict_precision"=>prec,"conflict_recall"=>rec,"conflict_f1"=>f1,"brier_score"=>rows.sum{|r|(r["confidence"]-(r["gold"]==r["predicted"] ? 1.0 : 0.0))**2}/n,"mean_latency_ms"=>mean(rows.map{|r|r["latency_ms"]}),"total_cost_microunits"=>rows.sum{|r|r["cost"]},"coverage"=>rows.count{|r|r["predicted"]!="insufficient"}.to_f/n,"abstention_rate"=>rows.count{|r|r["predicted"]=="insufficient"}.to_f/n,"mean_pairwise_source_jaccard_overlap"=>pairs.empty? ? nil : mean(pairs),"model_version"=>c["model_version"],"method"=>c["method"]}
   end
   objectives={"accuracy"=>:max,"brier_score"=>:min,"mean_latency_ms"=>:min,"total_cost_microunits"=>:min,"coverage"=>:max}
   dominates=lambda do |a,z|
    nw=objectives.all?{|k,d|d==:max ? a[k]>=z[k] : a[k]<=z[k]}
    better=objectives.any?{|k,d|d==:max ? a[k]>z[k] : a[k]<z[k]}
    nw&&better
   end
   frontier=metrics.reject{|x|metrics.any?{|y|y["candidate_id"]!=x["candidate_id"]&&dominates.call(y,x)}}.map{|x|x["candidate_id"]}.sort
   decision=b.any? ? "quarantine" : h.any?||metrics.length!=candidates.length||metrics.empty? ? "hold" : "q_branch_comparison_valid_for_human_review"
   report(decision,bid,metrics.sort_by{|x|x["candidate_id"]},frontier,h,b)
  end
 end
end
if $PROGRAM_NAME==__FILE__;puts JSON.pretty_generate(ACAT::FederatedAdaptiveIntelligenceBenchmark.evaluate(JSON.parse(File.read(ARGV.fetch(0)))));end

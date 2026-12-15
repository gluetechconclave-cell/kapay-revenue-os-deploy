# frozen_string_literal: true
require "json";require_relative "../scripts/acat-federated-adaptive-intelligence-benchmark"
E=ACAT::FederatedAdaptiveIntelligenceBenchmark
def ck(n,v);raise "FAIL #{n}" unless v;puts "PASS #{n}";end
def fixture
 cases=[["c1","supported"],["c2","conflict"],["c3","refuted"],["c4","insufficient"],["c5","supported"]].map{|id,g|{"case_id"=>id,"gold_label"=>g,"label_source"=>"double-review"}}
 mk=lambda{|id,labs,conf,lats,costs|{"candidate_id"=>id,"model_version"=>"model-1","method"=>"branch-#{id}","independent_review"=>true,"results"=>cases.each_with_index.map{|c,i|{"case_id"=>c["case_id"],"predicted_label"=>labs[i],"confidence"=>conf[i],"latency_ms"=>lats[i],"cost_microunits"=>costs[i],"source_ids"=>["source-#{i}"]}}}}
 {"manifest"=>{"benchmark_id"=>"bench-52","dataset_digest"=>"sha256:#{"a"*64}","policy_version"=>"policy-1","evaluation_time"=>"2026-12-15T04:00:00Z","label_provenance"=>"double-reviewed synthetic fixture","independent_review"=>true,"minimum_cases"=>5,"cases"=>cases},"candidates"=>[mk.call("branch-A",%w[supported conflict refuted insufficient supported],[0.9,0.8,0.9,0.7,0.9],[100,110,105,100,120],[10,10,10,10,10]),mk.call("branch-B",%w[supported refuted refuted insufficient supported],[0.8,0.6,0.8,0.7,0.8],[50,55,52,50,60],[4,4,4,4,4])]}
end
x=fixture;r=E.evaluate(x)
ck("valid comparison",r["decision"]=="q_branch_comparison_valid_for_human_review")
ck("metrics computed",r["candidate_metrics"].length==2)
ck("Pareto preserves tradeoffs",r["pareto_frontier_candidate_ids"]==%w[branch-A branch-B])
ck("authority disabled",r["authority"].values_at("model_updated","candidate_promoted","route_selected","trust_changed","permissions_changed","production_mutation").all?{|v|v==false})
ck("deterministic report",r["report_digest"]==E.evaluate(x)["report_digest"])
ck("candidate order invariant",r["report_digest"]==E.evaluate({"manifest"=>x["manifest"],"candidates"=>x["candidates"].reverse})["report_digest"])
y=Marshal.load(Marshal.dump(x));y["candidates"][0]["results"][0]["confidence"]=1.2;ck("bad confidence quarantine",E.evaluate(y)["quarantine_reasons"].any?{|v|v.start_with?("invalid_confidence")})
y=Marshal.load(Marshal.dump(x));y["candidates"][0]["results"].pop;ck("missing case held",E.evaluate(y)["holds"].any?{|v|v.start_with?("candidate_case_coverage_incomplete")})
y=Marshal.load(Marshal.dump(x));y["candidates"][0]["results"][0]["latency_ms"]=-1;ck("negative latency quarantine",E.evaluate(y)["quarantine_reasons"].any?{|v|v.start_with?("invalid_latency")})
y=Marshal.load(Marshal.dump(x));y["candidates"][0]["results"][0]["cost_microunits"]=-1;ck("negative cost quarantine",E.evaluate(y)["quarantine_reasons"].any?{|v|v.start_with?("invalid_cost")})
y=Marshal.load(Marshal.dump(x));y["candidates"][0]["results"][0]["case_id"]="unknown";ck("unknown case quarantine",E.evaluate(y)["quarantine_reasons"].any?{|v|v.start_with?("unknown_candidate_case")})
y=Marshal.load(Marshal.dump(x));y["candidates"][0]["results"][1]["case_id"]="c1";ck("duplicate case quarantine",E.evaluate(y)["quarantine_reasons"].any?{|v|v.start_with?("duplicate_candidate_case")})
y=Marshal.load(Marshal.dump(x));y["manifest"]["dataset_digest"]="bad";ck("dataset pin required",E.evaluate(y)["quarantine_reasons"].include?("dataset_digest_invalid"))
y=Marshal.load(Marshal.dump(x));y["manifest"]["independent_review"]=false;ck("benchmark review required",E.evaluate(y)["holds"].include?("independent_review_missing"))
y=Marshal.load(Marshal.dump(x));y["candidates"][0]["independent_review"]=false;ck("candidate review required",E.evaluate(y)["holds"].include?("candidate_independent_review_missing:branch-A"))
y=Marshal.load(Marshal.dump(x));y["candidates"][0]["results"][0]["source_ids"]=[];ck("source provenance required",E.evaluate(y)["holds"].include?("candidate_sources_missing:branch-A:c1"))
y=Marshal.load(Marshal.dump(x));y["manifest"]["cases"]<<y["manifest"]["cases"][0];ck("duplicate benchmark case quarantine",E.evaluate(y)["quarantine_reasons"].any?{|v|v.start_with?("duplicate_benchmark_case_id")})
y=Marshal.load(Marshal.dump(x));y["candidates"]<<y["candidates"][0];ck("duplicate candidate quarantine",E.evaluate(y)["quarantine_reasons"].include?("duplicate_candidate_id:branch-A"))
y=Marshal.load(Marshal.dump(x));y["manifest"]["minimum_cases"]=10;ck("minimum sample gate",E.evaluate(y)["holds"].include?("minimum_case_count_not_met"))
y=Marshal.load(Marshal.dump(x));y["candidates"][0]["results"][0]["predicted_label"]="invalid";ck("invalid label quarantine",E.evaluate(y)["quarantine_reasons"].any?{|v|v.start_with?("invalid_predicted_label")})
puts "All ACAT 3A.52 adaptive intelligence benchmark tests passed."

#!/usr/bin/env ruby
# frozen_string_literal: true
require "json"
require_relative "../scripts/acat-cross-satellite-benchmark"
P = ACAT::CrossSatelliteBenchmark
def fixture
  {
    "manifest" => { "benchmark_id" => "acat-demo-v1", "dataset_digest" => "sha256:" + "a" * 64,
      "policy_version" => "3a42.1", "evaluation_time" => "2026-12-15T04:00:00Z",
      "label_provenance" => "synthetic-gold-set-v1", "independent_review" => true,
      "minimum_cases" => 5, "calibration_bins" => 5 },
    "cases" => [
      ["a","conflict","conflict",0.9,["src-a"]],
      ["b","supported","supported",0.1,["src-b"]],
      ["c","refuted","refuted",0.2,["src-c"]],
      ["d","insufficient","conflict",0.8,["src-d"]],
      ["e","conflict","supported",0.4,["src-e"]]
    ].map { |id,g,p,c,s| { "case_id"=>id,"gold_label"=>g,"predicted_label"=>p,"conflict_probability"=>c,
      "source_ids"=>s,"label_source"=>"reviewed-labels.csv","reviewer_id"=>"reviewer-1" } }
  }
end
$count=0
def check(name, condition)
  abort "FAIL: #{name}" unless condition
  $count+=1
  puts "PASS: #{name}"
end
s=fixture; r=P.evaluate(s)
check("valid pinned benchmark eligible for review",r["decision"]=="benchmark_valid_for_review")
check("accuracy computed",r["metrics"]["accuracy"]==0.6)
check("conflict recall computed",r["metrics"]["conflict_recall"]==0.5)
check("Brier score bounded",r["metrics"]["conflict_brier_score"].between?(0.0,1.0))
check("ECE bounded",r["metrics"]["expected_calibration_error"].between?(0.0,1.0))
check("calibration bins fixed",r["metrics"]["calibration_bins"].length==5)
check("source overlap reported",r["metrics"]["mean_pairwise_source_jaccard_overlap"]==0.0)
s=fixture; s["manifest"]["independent_review"]=false
check("missing independent review held",P.evaluate(s)["decision"]=="hold")
s=fixture; s["manifest"]["label_provenance"]=""
check("missing label provenance held",P.evaluate(s)["decision"]=="hold")
s=fixture; s["cases"][0]["conflict_probability"]=1.4
check("out of range conflict probability quarantined",P.evaluate(s)["decision"]=="quarantine")
s=fixture; s["cases"][0]["gold_label"]="unknown"
check("unknown gold label quarantined",P.evaluate(s)["decision"]=="quarantine")
s=fixture; s["cases"][1]["case_id"]="a"
check("duplicate case quarantined",P.evaluate(s)["decision"]=="quarantine")
s=fixture; s["cases"][0]["source_ids"]=["shared"]; s["cases"][1]["source_ids"]=["shared"]
check("overlapping sources flagged quantitatively",P.evaluate(s)["metrics"]["mean_pairwise_source_jaccard_overlap"]>0.0)
s=fixture; s["cases"][0]["reviewer_id"]=""
check("missing case reviewer held",P.evaluate(s)["decision"]=="hold")
s=fixture; s["cases"]=s["cases"].first(4)
check("undersized sample held",P.evaluate(s)["decision"]=="hold")
s=fixture; a=P.evaluate(s); b=P.evaluate(s)
check("report digest deterministic",a["report_digest"]==b["report_digest"])
check("no automatic model update",a["authority"]["model_updated"]==false)
puts "#{$count} tests passed"

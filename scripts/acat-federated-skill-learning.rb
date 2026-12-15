#!/usr/bin/env ruby
# frozen_string_literal: true
require "json"
require "digest"
module ACATFederatedSkillLearning
  TYPES=%w[prompt procedure evaluation_rubric adapter code_module workflow_template documentation].freeze
  DIGEST=/\Asha256:[0-9a-f]{64}\z/i
  METRICS=%w[task_success_rate factual_accuracy calibration_error latency_ms cost_per_task].freeze
  module_function
  def canonical(v)
    case v
    when Hash then v.keys.sort.each_with_object({}){|k,h|h[k]=canonical(v[k])}
    when Array then v.map{|x|canonical(x)}
    else v end
  end
  def report(decision,holds,quarantine,stats)
    body={"schema"=>"acat.federated-skill-learning-report","version"=>1,"decision"=>decision,
      "holds"=>holds.uniq.sort,"quarantine_reasons"=>quarantine.uniq.sort,"statistics"=>stats,
      "authority"=>{"network_accessed"=>false,"provider_invoked"=>false,"task_dispatched"=>false,
      "memory_written"=>false,"database_written"=>false,"skill_installed"=>false,"skill_promoted"=>false,
      "model_weights_changed"=>false,"identity_transferred"=>false,"credentials_transferred"=>false,
      "permissions_changed"=>false,"human_review_required"=>true}}
    body["report_digest"]="sha256:"+Digest::SHA256.hexdigest(JSON.generate(canonical(body)))
    body
  end
  def evaluate(x)
    h=[];q=[]
    return report("quarantine",[],["invalid_contract_schema"],{}) unless x.is_a?(Hash)&&x["schema"]=="acat.federated-skill-learning"&&x["version"]==1
    c=x["candidate"];b=x["baseline"];co=x["cohorts"];v=x["validation"]
    return report("quarantine",[],["missing_candidate_baseline_cohorts_or_validation"],{}) unless [c,b,co,v].all?{|z|z.is_a?(Hash)}
    q<<"unsupported_artifact_type" unless c["artifact_type"].is_a?(String)&&TYPES.include?(c["artifact_type"])
    %w[skill_id source_proposal_id].each{|k|q<<"invalid_candidate_#{k}" unless c[k].is_a?(String)&&!c[k].empty?}
    %w[artifact_digest provenance_digest].each{|k|q<<"invalid_candidate_#{k}" unless c[k].is_a?(String)&&DIGEST.match?(c[k])}
    q<<"invalid_baseline_identity_or_digest" unless b["baseline_id"].is_a?(String)&&!b["baseline_id"].empty?&&b["artifact_digest"].is_a?(String)&&DIGEST.match?(b["artifact_digest"])
    ev=c["source_evidence_ids"]
    h<<"missing_source_evidence" unless ev.is_a?(Array)&&!ev.empty?
    q<<"duplicate_source_evidence_ids" if ev.is_a?(Array)&&ev.uniq.length!=ev.length
    %w[train holdout].each{|k|h<<"missing_#{k}_cohort" unless co[k].is_a?(Hash)&&co[k]["dataset_id"].is_a?(String)&&!co[k]["dataset_id"].empty?&&co[k]["sample_count"].is_a?(Integer)&&co[k]["sample_count"]>0}
    if co["train"].is_a?(Hash)&&co["holdout"].is_a?(Hash)
      q<<"train_holdout_dataset_leakage" if co["train"]["dataset_id"]==co["holdout"]["dataset_id"]
      a=co["train"]["record_ids"];z=co["holdout"]["record_ids"]
      if a.is_a?(Array)&&z.is_a?(Array)
        q<<"train_holdout_record_leakage" unless (a&z).empty?
      else
        h<<"record_level_disjointness_unknown"
      end
    end
    %w[benchmark_digest test_suite_digest].each{|k|q<<"invalid_validation_#{k}" unless v[k].is_a?(String)&&DIGEST.match?(v[k])}
    %w[reproducible syntax_tests_passed adversarial_tests_passed].each{|k|h<<"validation_not_confirmed_#{k}" unless v[k]==true}
    threshold=x["minimum_holdout_success_delta"]
    q<<"invalid_minimum_holdout_success_delta" unless threshold.is_a?(Numeric)&&threshold.finite?&&threshold>0&&threshold<=1
    metrics=x["metrics"]
    unless metrics.is_a?(Hash)
      h<<"missing_metrics"
    else
      METRICS.each do |m|
        pair=metrics[m]
        unless pair.is_a?(Hash)&&%w[baseline_holdout candidate_holdout].all?{|k|pair[k].is_a?(Numeric)&&pair[k].finite?}
          h<<"missing_or_invalid_metric_#{m}";next
        end
        vals=[pair["baseline_holdout"],pair["candidate_holdout"]]
        if %w[task_success_rate factual_accuracy calibration_error].include?(m)
          q<<"metric_out_of_range_#{m}" unless vals.all?{|n|n>=0&&n<=1}
        else
          q<<"negative_metric_#{m}" unless vals.all?{|n|n>=0}
        end
      end
      pair=metrics["task_success_rate"]
      if pair.is_a?(Hash)&&pair["candidate_holdout"].is_a?(Numeric)&&pair["baseline_holdout"].is_a?(Numeric)
        h<<"holdout_improvement_below_threshold" if threshold.is_a?(Numeric)&&pair["candidate_holdout"]-pair["baseline_holdout"]<threshold
      end
      {"factual_accuracy"=>:higher,"calibration_error"=>:lower,"latency_ms"=>:lower,"cost_per_task"=>:lower}.each do |m,direction|
        pair=metrics[m];next unless pair.is_a?(Hash)&&pair["baseline_holdout"].is_a?(Numeric)&&pair["candidate_holdout"].is_a?(Numeric)
        regressed=direction==:higher ? pair["candidate_holdout"]<pair["baseline_holdout"] : pair["candidate_holdout"]>pair["baseline_holdout"]
        h<<"guardrail_regression_#{m}" if regressed
      end
    end
    h<<"human_review_must_remain_required" unless x["human_review_required"]==true
    pair=metrics.is_a?(Hash) ? metrics["task_success_rate"] : nil
    delta=pair.is_a?(Hash)&&pair["candidate_holdout"].is_a?(Numeric)&&pair["baseline_holdout"].is_a?(Numeric) ? pair["candidate_holdout"]-pair["baseline_holdout"] : nil
    stats={"train_samples"=>co.dig("train","sample_count"),"holdout_samples"=>co.dig("holdout","sample_count"),
      "source_evidence_count"=>ev.is_a?(Array) ? ev.length : nil,"holdout_success_delta"=>delta}
    decision=q.any? ? "quarantine" : (h.any? ? "hold" : "skill_candidate_eligible_for_human_review")
    report(decision,h,q,stats)
  end
end
if $PROGRAM_NAME==__FILE__
  puts JSON.pretty_generate(ACATFederatedSkillLearning.evaluate(JSON.parse(File.read(ARGV.fetch(0)))))
end

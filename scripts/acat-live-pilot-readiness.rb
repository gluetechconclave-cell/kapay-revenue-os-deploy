#!/usr/bin/env ruby
# frozen_string_literal: true
require "json"
require "digest"
module ACATLivePilotReadiness
  CONTROL_KEYS=%w[testnet_passed paper_shadow_min_sample_met reconciliation_tested withdrawals_disabled trade_only_scope secret_manager_configured ip_allowlist_configured independent_kill_switch_tested manual_arming_required immutable_audit_enabled emergency_stop_runbook_tested rollback_runbook_tested daily_loss_stop_enabled max_order_notional_limit_enabled max_open_exposure_limit_enabled stale_data_stop_enabled slippage_stop_enabled rate_limit_and_outage_controls_tested].freeze
  module_function
  def canonical(v)
    case v
    when Hash then v.keys.sort.each_with_object({}){|k,h|h[k]=canonical(v[k])}
    when Array then v.map{|x|canonical(x)}
    else v end
  end
  def report(decision,reasons,digest,present)
    body={"schema"=>"acat.live-pilot-readiness-report","version"=>1,"decision"=>decision,"reasons"=>reasons.uniq.sort,"controls_present"=>present,"input_digest"=>digest,
      "authority"=>{"exchange_contacted"=>false,"account_accessed"=>false,"credentials_accessed"=>false,"order_created"=>false,"order_cancelled"=>false,"funds_transferred"=>false,"live_mode_enabled"=>false,"order_submission_enabled"=>false,"withdrawals_enabled"=>false,"execution_authority_granted"=>false,"human_owner_approval_required"=>true}}
    body["report_digest"]="sha256:"+Digest::SHA256.hexdigest(JSON.generate(canonical(body)));body
  end
  def evaluate(x)
    unless x.is_a?(Hash)&&x["schema"]=="acat.live-pilot-readiness-request"&&x["version"]==1&&x["mode"]=="readiness_assessment_only"
      return report("quarantine",["invalid_schema_version_or_mode"],nil,[])
    end
    digest="sha256:"+Digest::SHA256.hexdigest(JSON.generate(canonical(x)));errors=[];holds=[]
    %w[venue account_alias].each{|k|errors<<"invalid_#{k}" unless x[k].is_a?(String)&&!x[k].strip.empty?}
    syms=x["symbols"];errors<<"invalid_symbol_allowlist" unless syms.is_a?(Array)&&!syms.empty?&&syms.all?{|v|v.is_a?(String)&&!v.strip.empty?}&&syms.uniq.length==syms.length
    limits=x["limits"]
    unless limits.is_a?(Hash);errors<<"missing_limits";else
      %w[max_order_notional max_total_exposure max_daily_loss max_drawdown max_slippage_bps max_quote_age_seconds pilot_duration_hours].each{|k|v=limits[k];errors<<"invalid_limit_#{k}" unless v.is_a?(Numeric)&&v.finite?&&v>0}
    end
    controls=x["controls"];errors<<"missing_controls" unless controls.is_a?(Hash)
    evidence=x["evidence"];errors<<"missing_evidence_list" unless evidence.is_a?(Array)&&!evidence.empty?
    if evidence.is_a?(Array)
      ids=[];evidence.each_with_index do |e,i|
        unless e.is_a?(Hash)&&e["id"].is_a?(String)&&!e["id"].empty?&&e["type"].is_a?(String)&&e["digest"].is_a?(String)&&e["digest"].match?(/\Asha256:[0-9a-f]{64}\z/)
          errors<<"invalid_evidence_#{i}";next
        end
        ids<<e["id"]
      end
      errors<<"duplicate_evidence_ids" unless ids.uniq.length==ids.length
    end
    auth=x["authority"];errors<<"missing_authority_declarations" unless auth.is_a?(Hash)
    if auth.is_a?(Hash)
      %w[live_mode_enabled order_submission_enabled withdrawals_enabled credentials_in_model_context].each{|k|errors<<"invalid_authority_#{k}" unless auth[k]==false}
    end
    return report("quarantine",errors,digest,[]) unless errors.empty?
    missing=CONTROL_KEYS.reject{|k|controls[k]==true};holds.concat(missing.map{|k|"control_missing_or_unverified:#{k}"})
    holds<<"insufficient_evidence_coverage" if evidence.length<3
    report(holds.empty? ? "bounded_pilot_proposal_ready_for_human_review" : "hold",holds,digest,CONTROL_KEYS.select{|k|controls[k]==true})
  end
end
if $PROGRAM_NAME==__FILE__;puts JSON.pretty_generate(ACATLivePilotReadiness.evaluate(JSON.parse(File.read(ARGV.fetch(0)))));end

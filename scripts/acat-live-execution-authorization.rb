#!/usr/bin/env ruby
# frozen_string_literal: true
require "json"
require "digest"
module ACATLiveExecutionAuthorization
  module_function
  def canonical(v)
    case v
    when Hash then v.keys.sort.each_with_object({}){|k,h|h[k]=canonical(v[k])}
    when Array then v.map{|x|canonical(x)}
    else v end
  end
  def digest(v); "sha256:"+Digest::SHA256.hexdigest(JSON.generate(canonical(v))); end
  def valid_digest?(v); v.is_a?(String)&&v.match?(/\Asha256:[0-9a-f]{64}\z/); end
  def result(decision,reasons,request_digest=nil)
    r={"schema"=>"acat.live-authorization-report","version"=>1,"decision"=>decision,"reasons"=>reasons.uniq.sort,"request_digest"=>request_digest,
      "authority"=>{"exchange_connected"=>false,"credentials_accessed"=>false,"order_api_invoked"=>false,"real_order_created"=>false,"real_order_cancelled"=>false,"funds_transferred"=>false,"live_mode_enabled"=>false,"execution_token_issued"=>false,"human_review_required"=>true}}
    r["report_digest"]=digest(r);r
  end
  def evaluate(x)
    return result("quarantine",["invalid_schema_or_version"]) unless x.is_a?(Hash)&&x["schema"]=="acat.live-authorization-request"&&x["version"]==1
    req=%w[request_id idempotency_key environment venue symbol side order_type quantity max_notional_usd request_expires_at_ms evaluation_time_ms strategy_digest market_evidence_digest paper_report_digest risk_report_digest policy_digest approvals risk kill_switch seen_request_ids seen_idempotency_keys]
    return result("quarantine",["missing_required_fields"]) unless (req-x.keys).empty?
    return result("blocked",["live_environment_forbidden"]) if x["environment"]=="live"
    return result("quarantine",["unsupported_environment"]) unless x["environment"]=="testnet"
    return result("quarantine",["unsupported_venue"]) unless x["venue"]=="binance"
    errors=[]
    %w[request_id idempotency_key symbol].each{|k|errors<<"invalid_#{k}" unless x[k].is_a?(String)&&!x[k].strip.empty?}
    errors<<"invalid_side" unless %w[buy sell].include?(x["side"])
    errors<<"invalid_order_type" unless %w[limit market].include?(x["order_type"])
    %w[quantity max_notional_usd].each{|k|v=x[k];errors<<"invalid_#{k}" unless v.is_a?(Numeric)&&v.finite?&&v>0}
    %w[strategy_digest market_evidence_digest paper_report_digest risk_report_digest policy_digest].each{|k|errors<<"invalid_#{k}" unless valid_digest?(x[k])}
    errors<<"invalid_expiry" unless x["request_expires_at_ms"].is_a?(Integer)&&x["request_expires_at_ms"]>0
    errors<<"invalid_evaluation_time" unless x["evaluation_time_ms"].is_a?(Integer)&&x["evaluation_time_ms"]>0
    errors<<"invalid_approvals" unless x["approvals"].is_a?(Array)
    errors<<"invalid_risk" unless x["risk"].is_a?(Hash)
    errors<<"invalid_kill_switch" unless x["kill_switch"].is_a?(Hash)&&[true,false].include?(x["kill_switch"]["engaged"])
    errors<<"invalid_replay_snapshots" unless x["seen_request_ids"].is_a?(Array)&&x["seen_idempotency_keys"].is_a?(Array)
    return result("quarantine",errors) unless errors.empty?
    return result("quarantine",["duplicate_request_or_idempotency_key"]) if x["seen_request_ids"].include?(x["request_id"])||x["seen_idempotency_keys"].include?(x["idempotency_key"])
    holds=[]
    holds<<"request_expired" if x["request_expires_at_ms"]<=x["evaluation_time_ms"]
    holds<<"kill_switch_engaged" if x["kill_switch"]["engaged"]
    request_digest=digest(x.reject{|k,_|%w[approvals risk kill_switch seen_request_ids seen_idempotency_keys evaluation_time_ms].include?(k)})
    approvals=x["approvals"]
    if !approvals.is_a?(Array)||approvals.length!=2||!approvals.all?{|a|a.is_a?(Hash)&&a["decision"]=="approve"&&a["request_digest"]==request_digest&&a["expires_at_ms"].is_a?(Integer)&&a["expires_at_ms"]>x["evaluation_time_ms"]&&a["approver_id"].is_a?(String)&&!a["approver_id"].empty?}
      holds<<"two_exact_request_approvals_required"
    elsif approvals.map{|a|a["approver_id"]}.uniq.length!=2
      holds<<"approver_independence_required"
    end
    risk=x["risk"]
    holds<<"independent_risk_pass_required" unless risk["decision"]=="pass"&&risk["independent"]==true
    holds<<"risk_limits_not_satisfied" unless risk["within_limits"]==true&&risk["notional_usd"].is_a?(Numeric)&&risk["notional_usd"].finite?&&risk["notional_usd"]<=x["max_notional_usd"]
    holds<<"risk_report_digest_mismatch" unless risk["report_digest"]==x["risk_report_digest"]
    return result("hold",holds,request_digest) unless holds.empty?
    result("authorization_review_ready",["review_only_not_execution_permission"],request_digest)
  end
end

#!/usr/bin/env ruby
# frozen_string_literal: true
require "json"
require "digest"
module ACATLiveExecutionGate
  module_function
  def canonical(v)
    case v
    when Hash then v.keys.sort.each_with_object({}){|k,h|h[k]=canonical(v[k])}
    when Array then v.map{|x|canonical(x)}
    else v end
  end
  def digest(v); "sha256:"+Digest::SHA256.hexdigest(JSON.generate(canonical(v))); end
  def report(decision,reasons,intent_digest=nil)
    r={"schema"=>"acat.live-execution-gate-report","version"=>1,"decision"=>decision,"reasons"=>reasons.uniq.sort,
      "intent_digest"=>intent_digest,
      "authority"=>{"exchange_contacted"=>false,"credentials_received"=>false,"order_signed"=>false,
      "order_submission_attempted"=>false,"real_order_created"=>false,"real_order_cancelled"=>false,
      "funds_transferred"=>false,"live_execution_enabled"=>false,"human_review_required"=>true}}
    r["report_digest"]=digest(r);r
  end
  def evaluate(x)
    return report("quarantine",["invalid_schema_version_or_mode"]) unless x.is_a?(Hash)&&x["schema"]=="acat.live-execution-gate-request"&&x["version"]==1&&x["mode"]=="authorization_review_only"
    intent=x["intent"];policy=x["policy"];approvals=x["approvals"]
    return report("quarantine",["missing_intent_policy_or_approvals"]) unless intent.is_a?(Hash)&&policy.is_a?(Hash)&&approvals.is_a?(Hash)
    required_intent=%w[intent_id symbol side order_type quantity notional_quote created_at_ms expires_at_ms]
    return report("quarantine",["malformed_intent"]) unless (required_intent-intent.keys).empty?
    return report("quarantine",["invalid_intent_identity"]) unless intent["intent_id"].is_a?(String)&&!intent["intent_id"].empty?&&intent["symbol"].is_a?(String)&&!intent["symbol"].empty?
    return report("quarantine",["invalid_order_side_or_type"]) unless %w[buy sell].include?(intent["side"])&&%w[market limit].include?(intent["order_type"])
    %w[quantity notional_quote].each{|k|return report("quarantine",["invalid_#{k}"]) unless intent[k].is_a?(Numeric)&&intent[k].finite?&&intent[k]>0}
    return report("quarantine",["invalid_intent_window"]) unless intent["created_at_ms"].is_a?(Integer)&&intent["expires_at_ms"].is_a?(Integer)&&intent["expires_at_ms"]>intent["created_at_ms"]
    policy_required=%w[allowed_symbols allowed_sides allowed_order_types max_order_notional max_position_notional max_daily_loss_quote withdrawals_enabled transfer_scope_enabled kill_switch_state approval_ttl_ms]
    return report("quarantine",["incomplete_policy"]) unless (policy_required-policy.keys).empty?
    return report("quarantine",["invalid_policy_allowlists"]) unless %w[allowed_symbols allowed_sides allowed_order_types].all?{|k|policy[k].is_a?(Array)&&!policy[k].empty?}
    %w[max_order_notional max_position_notional max_daily_loss_quote approval_ttl_ms].each{|k|return report("quarantine",["invalid_policy_#{k}"]) unless policy[k].is_a?(Numeric)&&policy[k].finite?&&policy[k]>0}
    return report("quarantine",["unsafe_credential_scope_policy"]) unless policy["withdrawals_enabled"]==false&&policy["transfer_scope_enabled"]==false
    return report("quarantine",["invalid_kill_switch_state"]) unless %w[verified_disengaged engaged unavailable].include?(policy["kill_switch_state"])
    approval_names=%w[owner risk security]
    return report("quarantine",["missing_approval_fields"]) unless (approval_names-approvals.keys).empty?
    approval_digest=digest(intent)
    now=x["evaluation_time_ms"]
    return report("quarantine",["invalid_evaluation_time"]) unless now.is_a?(Integer)&&now>=0
    reasons=[]
    reasons<<"production_requires_separate_pilot_gate" unless x["environment"]=="testnet"
    reasons<<"symbol_not_allowlisted" unless policy["allowed_symbols"].include?(intent["symbol"])
    reasons<<"side_not_allowlisted" unless policy["allowed_sides"].include?(intent["side"])
    reasons<<"order_type_not_allowlisted" unless policy["allowed_order_types"].include?(intent["order_type"])
    reasons<<"order_notional_limit_exceeded" if intent["notional_quote"]>policy["max_order_notional"]
    reasons<<"position_limit_exceeded" if x["projected_position_notional"].is_a?(Numeric)&&x["projected_position_notional"]+intent["notional_quote"]>policy["max_position_notional"]
    reasons<<"daily_loss_limit_breached" if x["daily_loss_quote"].is_a?(Numeric)&&x["daily_loss_quote"]>=policy["max_daily_loss_quote"]
    reasons<<"kill_switch_engaged" if policy["kill_switch_state"]=="engaged"
    reasons<<"kill_switch_unverified" if policy["kill_switch_state"]=="unavailable"
    reasons<<"intent_expired" if now>intent["expires_at_ms"]
    reasons<<"approval_digest_mismatch" if approvals.values.any?{|a|!a.is_a?(Hash)||a["intent_digest"]!=approval_digest}
    reasons<<"approval_missing_or_expired" if approval_names.any?{|n|a=approvals[n];!a.is_a?(Hash)||a["approved"]!=true||!a["approved_at_ms"].is_a?(Integer)||a["approved_at_ms"]>now||now-a["approved_at_ms"]>policy["approval_ttl_ms"]}
    return report("hold",reasons,approval_digest) unless reasons.empty?
    report("testnet_execution_proposal_eligible_for_manual_review",[],approval_digest)
  end
end

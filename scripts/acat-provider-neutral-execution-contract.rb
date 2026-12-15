#!/usr/bin/env ruby
# frozen_string_literal: true
require "json"
require "digest"
module ACATProviderNeutralExecutionContract
  module_function
  STATES = %w[created submitted accepted partially_filled filled cancel_pending cancelled rejected expired uncertain].freeze
  TERMINAL = %w[filled cancelled rejected expired].freeze
  def canonical(v)
    case v
    when Hash then v.keys.sort.each_with_object({}) { |k,h| h[k]=canonical(v[k]) }
    when Array then v.map { |x| canonical(x) }
    else v end
  end
  def digest(v); Digest::SHA256.hexdigest(JSON.generate(canonical(v))); end
  def result(decision,reasons,x={})
    r={"schema"=>"acat.execution-adapter-contract-report","version"=>1,"decision"=>decision,
       "reasons"=>reasons.uniq.sort,"venue_environment"=>x.dig("adapter","environment"),
       "events_checked"=>(x["events"].is_a?(Array) ? x["events"].length : 0),
       "authority"=>{"network_contacted"=>false,"credentials_accessed"=>false,
         "orders_dispatched"=>false,"cancellations_dispatched"=>false,"funds_moved"=>false,
         "live_enabled"=>false}}
    r["report_digest"]=digest(r); r
  end
  def evaluate(x)
    return result("quarantine",["invalid_request"]) unless x.is_a?(Hash) && x["schema"]=="acat.execution-adapter-contract-request" && x["version"]==1
    a=x["adapter"]
    return result("hold",["adapter_manifest_missing"],x) unless a.is_a?(Hash)
    return result("hold",["testnet_only_environment_required"],x) unless a["environment"]=="testnet"
    return result("hold",["provider_and_product_required"],x) unless %w[provider product].all?{|k|a[k].is_a?(String)&&!a[k].empty?}
    caps=a["capabilities"]
    return result("hold",["unsafe_capability_manifest"],x) unless caps=={"submit"=>true,"query"=>true,"cancel"=>true,"transfer"=>false,"withdrawal"=>false,"live"=>false}
    events=x["events"]
    return result("quarantine",["events_must_be_array"],x) unless events.is_a?(Array)
    return result("hold",["empty_event_trace"],x) if events.empty?
    reasons=[]; seen={}; state="created"; last_seq=0; cum_qty=0; cum_fee=0; timed_out=false; queried_after_timeout=false
    events.each_with_index do |e,i|
      unless e.is_a?(Hash) && e["event_id"].is_a?(String) && !e["event_id"].empty? && e["sequence"].is_a?(Integer) && e["sequence"]>0 && e["type"].is_a?(String)
        reasons << "malformed_event_#{i}"; next
      end
      h=digest(e)
      if seen.key?(e["event_id"])
        reasons << (seen[e["event_id"]]==h ? "duplicate_event_#{i}" : "event_id_collision_#{i}")
        next
      end
      seen[e["event_id"]]=h
      reasons << "non_monotonic_sequence_#{i}" unless e["sequence"]>last_seq
      last_seq=[last_seq,e["sequence"]].max
      type=e["type"]
      if TERMINAL.include?(state)
        reasons << "event_after_terminal_state_#{i}"; next
      end
      case type
      when "submitted"
        reasons << "invalid_submit_transition_#{i}" unless state=="created"
        state="submitted"
      when "accepted"
        reasons << "invalid_accept_transition_#{i}" unless %w[submitted uncertain].include?(state)
        state="accepted"; queried_after_timeout=true if timed_out
      when "partial_fill","fill"
        qty=e["cumulative_filled_micros"]; fee=e["cumulative_fee_micros"]
        unless %w[accepted partially_filled].include?(state) && qty.is_a?(Integer) && qty>cum_qty && fee.is_a?(Integer) && fee>=cum_fee && e["order_qty_micros"].is_a?(Integer) && qty<=e["order_qty_micros"]
          reasons << "invalid_fill_accounting_#{i}"
        else
          cum_qty=qty; cum_fee=fee; state=qty==e["order_qty_micros"] ? "filled" : "partially_filled"
        end
      when "cancel_requested"
        reasons << "invalid_cancel_transition_#{i}" unless %w[accepted partially_filled].include?(state)
        state="cancel_pending"
      when "cancelled"
        reasons << "invalid_cancel_confirmation_#{i}" unless state=="cancel_pending"
        state="cancelled"
      when "rejected","expired"
        reasons << "invalid_terminal_transition_#{i}" unless %w[submitted accepted uncertain].include?(state)
        state=type
      when "timeout"
        reasons << "timeout_without_submission_#{i}" unless %w[submitted accepted].include?(state)
        state="uncertain"; timed_out=true; queried_after_timeout=false
      when "query_reconciled"
        reasons << "query_required_after_timeout_#{i}" unless state=="uncertain" && timed_out
        unless e["result"].is_a?(String) && %w[open filled cancelled rejected not_found].include?(e["result"])
          reasons << "invalid_query_result_#{i}"
        else
          queried_after_timeout=true
          state={"open"=>"accepted","filled"=>"filled","cancelled"=>"cancelled","rejected"=>"rejected","not_found"=>"created"}[e["result"]]
        end
      when "retry_authorized"
        reasons << "retry_without_reconciliation_#{i}" unless state=="created" && timed_out && queried_after_timeout
        reasons << "client_order_id_must_be_reused_#{i}" unless e["same_client_order_id"]==true
        state="submitted"
      else
        reasons << "unknown_event_type_#{i}"
      end
    end
    result(reasons.empty? ? "contract_trace_valid" : "quarantine",reasons,x)
  end
end
if $PROGRAM_NAME == __FILE__
  puts JSON.generate(ACATProviderNeutralExecutionContract.evaluate(JSON.parse(STDIN.read)))
end

# frozen_string_literal: true
require "json"
require "digest"

module ACATTestnetExecutionGateway
  module_function
  def canonical(v)
    case v
    when Hash then v.keys.sort.each_with_object({}){|k,h|h[k]=canonical(v[k])}
    when Array then v.map{|x|canonical(x)}
    else v end
  end
  def digest(v); "sha256:"+Digest::SHA256.hexdigest(JSON.generate(canonical(v))); end
  def report(decision,reasons,body={})
    r={"schema"=>"acat.testnet-execution-report","version"=>1,"decision"=>decision,
      "reasons"=>reasons.uniq.sort,"authority"=>{"environment"=>"testnet_simulation",
      "live_mode_enabled"=>false,"credentials_accessed"=>false,"exchange_connected"=>false,
      "real_order_created"=>false,"funds_transferred"=>false,"portfolio_written"=>false,
      "database_written"=>false,"human_review_required"=>true}}.merge(body)
    r["report_digest"]=digest(r);r
  end
  def evaluate(x)
    return report("quarantine",["invalid_schema"]) unless x.is_a?(Hash)&&x["schema"]=="acat.testnet-execution-request"&&x["version"]==1
    return report("quarantine",["environment_not_testnet"]) unless x["environment"]=="testnet"
    return report("quarantine",["live_or_real_execution_forbidden"]) if x["live"]==true||x["real_execution"]==true
    return report("quarantine",["adapter_not_allowlisted"]) unless %w[mock sandbox].include?(x["adapter"])
    rules=x["market_rules"]; risk=x["risk"]; orders=x["orders"]
    return report("quarantine",["missing_contracts"]) unless rules.is_a?(Hash)&&risk.is_a?(Hash)&&orders.is_a?(Array)&&!orders.empty?
    tick=rules["tick_size"];step=rules["step_size"];min_notional=rules["min_notional"]
    cap=risk["max_order_notional"];max_loss=risk["max_session_loss"];expiry=x["expires_at_ms"];now=x["now_ms"]
    nums=[tick,step,min_notional,cap,max_loss,expiry,now]
    return report("quarantine",["invalid_numeric_limits"]) unless nums.all?{|v|v.is_a?(Numeric)&&v.finite?}&&[tick,step,min_notional,cap,max_loss].all?{|v|v>0}
    return report("hold",["request_expired"]) if now>expiry
    return report("hold",["kill_switch_active"]) if risk["kill_switch"]==true
    seen={};events=[];total_loss=0.0
    orders.each do |o|
      return report("quarantine",["malformed_order"]) unless o.is_a?(Hash)
      id=o["client_order_id"];side=o["side"];type=o["type"];price=o["price"];qty=o["quantity"]
      return report("quarantine",["invalid_order_identity_or_side"]) unless id.is_a?(String)&&!id.empty?&&%w[buy sell].include?(side)
      return report("quarantine",["unsupported_order_type"]) unless %w[market limit].include?(type)
      return report("quarantine",["duplicate_order_id"]) if seen.key?(id)
      seen[id]=true
      return report("quarantine",["invalid_quantity_or_step"]) unless qty.is_a?(Numeric)&&qty.finite?&&qty>0&&((qty/step)-(qty/step).round).abs<1e-8
      if type=="limit"
        return report("quarantine",["invalid_price_or_tick"]) unless price.is_a?(Numeric)&&price.finite?&&price>0&&((price/tick)-(price/tick).round).abs<1e-8
      else
        return report("quarantine",["market_order_requires_reference_price"]) unless price.is_a?(Numeric)&&price.finite?&&price>0
      end
      notional=price*qty
      return report("hold",["minimum_notional_not_met"]) if notional<min_notional
      return report("hold",["order_notional_cap_exceeded"]) if notional>cap
      fills=o["simulated_fills"]||[]
      return report("quarantine",["invalid_fill_list"]) unless fills.is_a?(Array)
      filled=0.0;weighted=0.0;state="accepted"
      fills.each do |f|
        return report("quarantine",["malformed_fill"]) unless f.is_a?(Hash)&&f["quantity"].is_a?(Numeric)&&f["price"].is_a?(Numeric)&&f["quantity"]>0&&f["price"]>0
        return report("quarantine",["fill_exceeds_order_quantity"]) if filled+f["quantity"]>qty+1e-9
        return report("quarantine",["fill_after_expiry"]) if f["timestamp_ms"].is_a?(Numeric)&&f["timestamp_ms"]>expiry
        filled+=f["quantity"];weighted+=f["quantity"]*f["price"];state=filled>=qty-1e-9 ? "filled" : "partially_filled"
      end
      state="cancelled" if o["cancel_requested"]==true&&filled<qty
      state="rejected" if o["reject"]==true
      avg=filled>0 ? weighted/filled : nil
      events << {"client_order_id"=>id,"state"=>state,"requested_quantity"=>qty,"filled_quantity"=>filled.round(10),
        "remaining_quantity"=>(qty-filled).round(10),"average_fill_price"=>avg,"notional"=>notional.round(8)}
      total_loss += [o.fetch("simulated_loss",0).to_f,0].max
    end
    return report("hold",["session_loss_cap_exceeded"]) if total_loss>max_loss
    report("testnet_simulation_review_ready",[],{"adapter"=>x["adapter"],"order_count"=>orders.length,
      "orders"=>events,"simulated_session_loss"=>total_loss,"risk_limits"=>risk.reject{|k,_|k=="secret"||k=="token"},
      "reconciliation"=>{"all_client_ids_unique"=>true,"all_fills_bounded_by_order_quantity"=>true,
        "terminal_states"=>events.count{|e|%w[filled cancelled rejected].include?(e["state"])}},
      "review_only"=>true})
  end
end

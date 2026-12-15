# frozen_string_literal: true
require "json"
require "digest"
require_relative "acat-persistent-market-data-runtime"
require_relative "acat-paper-shadow-runtime"

module ACATContinuousPaperShadowRuntime
  module_function
  def canonical(v)
    case v
    when Hash then v.keys.sort.each_with_object({}){|k,h|h[k]=canonical(v[k])}
    when Array then v.map{|x|canonical(x)}
    else v end
  end
  def digest(v); "sha256:"+Digest::SHA256.hexdigest(JSON.generate(canonical(v))); end
  def valid_report?(r)
    return false unless r.is_a?(Hash)&&r["report_digest"].is_a?(String)
    body=r.reject{|k,_|k=="report_digest"}
    digest(body)==r["report_digest"]
  end
  def report(decision,reasons,body={})
    out={"schema"=>"acat.continuous-paper-shadow-report","version"=>1,"decision"=>decision,
      "reasons"=>reasons.uniq.sort,"authority"=>{"public_market_data_only"=>true,
      "account_stream_connected"=>false,"credentials_accessed"=>false,"order_api_connected"=>false,
      "real_order_created"=>false,"funds_transferred"=>false,"portfolio_written"=>false,
      "memory_written"=>false,"database_written"=>false,"live_mode_enabled"=>false,
      "human_review_required"=>true}}.merge(body)
    out["report_digest"]=digest(out);out
  end
  def evaluate(x)
    unless x.is_a?(Hash)&&x["schema"]=="acat.continuous-paper-shadow-request"&&x["version"]==1
      return report("quarantine",["invalid_schema_or_version"])
    end
    stream_input=x["market_stream"]
    paper_input=x["paper_shadow"]
    limits=x["risk_limits"]
    return report("quarantine",["missing_contracts"]) unless stream_input.is_a?(Hash)&&paper_input.is_a?(Hash)&&limits.is_a?(Hash)
    stream=ACATPersistentMarketDataRuntime.evaluate(stream_input)
    return report("quarantine",["stream_report_digest_invalid"]) unless valid_report?(stream)
    return report("hold",["market_stream_not_review_ready"],{"stream_decision"=>stream["decision"]}) unless stream["decision"]=="stream_ready_for_paper_shadow_review"
    return report("quarantine",["paper_stream_identity_mismatch"]) unless
      %w[venue symbol source_id].all?{|k|stream_input[k]==paper_input[k]}
    se=stream_input["events"];pe=paper_input["events"]
    return report("quarantine",["paper_event_window_mismatch"]) unless
      se.is_a?(Array)&&pe.is_a?(Array)&&se.map{|e|[e["event_id"],e["sequence"],e["event_time_ms"],e["captured_at_ms"],e["payload_digest"]]}==
      pe.map{|e|[e["event_id"],e["sequence"],e["event_time_ms"],e["captured_at_ms"],e["payload_digest"]]}
    paper=ACATPaperShadowRuntime.evaluate(paper_input)
    return report("quarantine",["paper_report_digest_invalid"]) unless valid_report?(paper)
    return report("hold",["paper_shadow_not_review_ready"],{"paper_decision"=>paper["decision"]}) unless paper["decision"]=="paper_shadow_report_ready_for_human_review"
    max_loss=limits["max_loss_per_branch"]
    max_spread=limits["max_spread_bps"]
    return report("quarantine",["invalid_risk_limits"]) unless
      [max_loss,max_spread].all?{|v|v.is_a?(Numeric)&&v.finite?&&v>0}
    payload_errors=pe.any? do |e|
      payload=e.reject{|k,_|k=="payload_digest"}
      e["payload_digest"]!=digest(payload)
    end
    return report("quarantine",["market_payload_digest_mismatch"]) if payload_errors
    spreads=pe.map{|e|((e["ask"].to_f-e["bid"].to_f)/((e["ask"].to_f+e["bid"].to_f)/2.0))*10_000.0}
    return report("hold",["spread_limit_exceeded"]) if spreads.any?{|s|s>max_spread}
    breaches=paper["branches"].select{|b|b["trade"]&&b["trade"]["net_pnl"] < -max_loss}.map{|b|b["strategy_id"]}
    return report("hold",["branch_loss_limit_exceeded"],{"breached_branches"=>breaches}) unless breaches.empty?
    report("continuous_paper_shadow_review_ready",[],{
      "market_stream_report_digest"=>stream["report_digest"],
      "paper_shadow_report_digest"=>paper["report_digest"],
      "event_digest"=>stream["event_digest"],
      "event_count"=>stream["accepted_event_count"],
      "branches"=>paper["branches"],
      "risk_summary"=>{"max_observed_spread_bps"=>spreads.max.round(6),"max_loss_per_branch"=>max_loss,"max_spread_bps"=>max_spread},
      "review_only"=>true
    })
  end
end

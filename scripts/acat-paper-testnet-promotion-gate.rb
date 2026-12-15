#!/usr/bin/env ruby
# frozen_string_literal: true
require "json"
require "digest"
module ACATPaperTestnetPromotionGate
  module_function
  REQUIRED = %w[paper_ledger market_feed stream_integrity shadow_strategy testnet_conformance live_authorization].freeze
  def canonical(v)
    case v
    when Hash then v.keys.sort.each_with_object({}) { |k,h| h[k] = canonical(v[k]) }
    when Array then v.map { |x| canonical(x) }
    else v end
  end
  def digest(v); "sha256:" + Digest::SHA256.hexdigest(JSON.generate(canonical(v))); end
  def report(decision, reasons, input = {})
    r = { "schema"=>"acat.paper-testnet-promotion-report", "version"=>1,
      "decision"=>decision, "reasons"=>reasons.uniq.sort,
      "venue"=>input["venue"], "evidence_count"=>(input["evidence"].is_a?(Hash) ? input["evidence"].size : 0),
      "authority"=>{ "exchange_contacted"=>false, "credentials_received"=>false,
        "orders_submitted"=>false, "live_enabled"=>false, "funds_moved"=>false,
        "human_review_required"=>true } }
    r["report_digest"] = digest(r); r
  end
  def evaluate(x)
    return report("quarantine",["invalid_request"]) unless x.is_a?(Hash) && x["schema"]=="acat.paper-testnet-promotion-request" && x["version"]==1
    return report("quarantine",["invalid_evaluation_time"],x) unless x["evaluation_time"].is_a?(Integer) && x["evaluation_time"]>=0
    return report("hold",["venue_not_explicitly_selected"],x) unless x["venue"].is_a?(Hash) && x["venue"]["provider"].is_a?(String) && !x["venue"]["provider"].empty? && x["venue"]["environment"]=="testnet" && x["venue"]["product"].is_a?(String) && !x["venue"]["product"].empty?
    ev=x["evidence"]
    return report("quarantine",["missing_evidence_bundle"],x) unless ev.is_a?(Hash)
    missing=REQUIRED-ev.keys
    return report("hold",["missing_evidence:#{missing.join(",")}"],x) unless missing.empty?
    reasons=[]
    REQUIRED.each do |name|
      e=ev[name]
      unless e.is_a?(Hash) && e["status"]=="passed" && e["commit"].is_a?(String) && e["commit"].match?(/\A[0-9a-f]{40}\z/) && e["checked_at"].is_a?(Integer) && e["checked_at"]<=x["evaluation_time"]
        reasons << "invalid_or_unverified_#{name}_evidence"; next
      end
      max_age=e["max_age_seconds"]
      if !max_age.is_a?(Integer) || max_age<=0 || x["evaluation_time"]-e["checked_at"] > max_age*1000
        reasons << "stale_#{name}_evidence"
      end
      reasons << "failed_checks_#{name}" unless e["checks"].is_a?(Hash) && !e["checks"].empty? && e["checks"].values.all? { |v| v=="success" }
    end
    reasons << "production_environment_forbidden" if x["venue"]["environment"]!="testnet"
    reasons << "live_authorization_must_remain_non_executable" unless ev["live_authorization"].is_a?(Hash) && ev["live_authorization"]["execution_enabled"]==false
    reasons << "strategy_promotion_not_permitted" unless x["promotion_policy"]=={"automatic_promotion"=>false,"human_review_required"=>true}
    decision = reasons.empty? ? "eligible_for_manual_testnet_configuration_review" : "hold"
    report(decision,reasons,x)
  end
end
if $PROGRAM_NAME == __FILE__
  input=JSON.parse(STDIN.read)
  puts JSON.generate(ACATPaperTestnetPromotionGate.evaluate(input))
end

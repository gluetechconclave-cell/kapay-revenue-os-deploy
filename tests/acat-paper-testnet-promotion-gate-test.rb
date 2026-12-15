# frozen_string_literal: true
require "json"
require_relative "../scripts/acat-paper-testnet-promotion-gate"
P=ACATPaperTestnetPromotionGate
def check(name, ok); raise "FAIL #{name}" unless ok; puts "PASS #{name}"; end
def fixture
  names=P::REQUIRED
  evidence=names.to_h do |n|
    [n,{"status"=>"passed","commit"=>"a"*40,"checked_at"=>1_000_000,"max_age_seconds"=>3600,"checks"=>{"unit"=>"success","schema"=>"success"}}]
  end
  evidence["live_authorization"]["execution_enabled"]=false
  {"schema"=>"acat.paper-testnet-promotion-request","version"=>1,"evaluation_time"=>1_001_000,
   "venue"=>{"provider"=>"binance","product"=>"spot","environment"=>"testnet"},
   "evidence"=>evidence,"promotion_policy"=>{"automatic_promotion"=>false,"human_review_required"=>true}}
end
x=fixture
check("valid evidence eligible for manual review",P.evaluate(x)["decision"]=="eligible_for_manual_testnet_configuration_review")
check("deterministic digest",P.evaluate(x)["report_digest"]==P.evaluate(x)["report_digest"])
x=fixture;x["venue"]=nil
check("missing venue held",P.evaluate(x)["decision"]=="hold")
x=fixture;x["venue"]["environment"]="production"
check("production venue held",P.evaluate(x)["decision"]=="hold")
x=fixture;x["evidence"].delete("market_feed")
check("missing evidence held",P.evaluate(x)["decision"]=="hold")
x=fixture;x["evidence"]["paper_ledger"]["checks"]["unit"]="failure"
check("failed check held",P.evaluate(x)["decision"]=="hold")
x=fixture;x["evidence"]["stream_integrity"]["max_age_seconds"]=1;x["evidence"]["stream_integrity"]["checked_at"]=0
check("stale evidence held",P.evaluate(x)["decision"]=="hold")
x=fixture;x["evidence"]["live_authorization"]["execution_enabled"]=true
check("live execution flag held",P.evaluate(x)["decision"]=="hold")
x=fixture;x["promotion_policy"]["automatic_promotion"]=true
check("automatic promotion rejected",P.evaluate(x)["decision"]=="hold")
x=fixture;x["evidence"]["shadow_strategy"]["commit"]="not-a-sha"
check("unverifiable commit held",P.evaluate(x)["decision"]=="hold")
x=fixture;x["evidence"]["testnet_conformance"]["checks"]={}
check("empty checks held",P.evaluate(x)["decision"]=="hold")
puts "10 tests, 10 assertions"

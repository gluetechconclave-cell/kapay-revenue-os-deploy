# frozen_string_literal: true
require "digest"
require_relative "../scripts/acat-verified-skill-transfer"
E = ACAT::VerifiedSkillTransfer

def fixture
  artifact = "normalized research procedure v1"
  {"evaluation_time"=>"2026-12-14T00:00:00Z","skill_package"=>{
    "skill_id"=>"research.synthesis","version"=>"1.0.0","source_satellite"=>"research","artifact"=>artifact,
    "artifact_sha256"=>"sha256:#{Digest::SHA256.hexdigest(artifact)}",
    "provenance"=>{"verified"=>true,"evidence_ids"=>["ev-1"]},
    "compatibility"=>{"targets"=>["analysis"],"required_capabilities"=>["summarize"]},
    "declared_permissions"=>["read_evidence"],"tests"=>[{"id"=>"regression-1","passed"=>true}],"rollback_ref"=>"skill:research.synthesis@0.9.0"
  },"target"=>{"satellite_id"=>"analysis","capabilities"=>["summarize"],"allowed_permissions"=>["read_evidence"]},
  "baseline"=>{"score"=>0.80},"transferred_evaluation"=>{"score"=>0.81,"independent_review"=>true},"thresholds"=>{"max_regression"=>0.02}}
end

def check(name, condition)
  raise "FAIL: #{name}" unless condition
  puts "PASS: #{name}"
end

r=E.evaluate(fixture)
check("eligible transfer enters shadow only",r["decision"]=="eligible_for_shadow")
check("promotion disabled",r.dig("authority","automatic_promotion")==false)
check("execution authority never transfers",r.dig("authority","execution_authority_transfer")==false)
check("model weights excluded",r.dig("execution_boundary","model_weight_transfer")==false)
x=fixture; x["skill_package"]["artifact_sha256"]="sha256:#{"0"*64}"
check("tampered artifact quarantined",E.evaluate(x)["decision"]=="quarantine")
x=fixture; x["skill_package"]["declared_permissions"]<<"credential_access"
check("credential request quarantined",E.evaluate(x)["decision"]=="quarantine")
x=fixture; x["skill_package"]["provenance"]["verified"]=false
check("unverified provenance held",E.evaluate(x)["decision"]=="hold")
x=fixture; x["skill_package"]["compatibility"]["targets"]=["other"]
check("undeclared target held",E.evaluate(x)["decision"]=="hold")
x=fixture; x["target"]["capabilities"]=[]
check("missing target capability held",E.evaluate(x)["decision"]=="hold")
x=fixture; x["skill_package"]["tests"][0]["passed"]=false
check("failed regression test held",E.evaluate(x)["decision"]=="hold")
x=fixture; x["transferred_evaluation"]["score"]=0.70
check("regression beyond tolerance held",E.evaluate(x)["decision"]=="hold")
x=fixture; x["transferred_evaluation"]["independent_review"]=false
check("independent review required",E.evaluate(x)["decision"]=="hold")
check("report digest deterministic",E.evaluate(fixture)["report_digest"]==E.evaluate(fixture)["report_digest"])
x=fixture; x["baseline"].delete("score")
check("missing baseline fails closed",E.evaluate(x)["decision"]=="hold")
puts "13 tests, 13 assertions"

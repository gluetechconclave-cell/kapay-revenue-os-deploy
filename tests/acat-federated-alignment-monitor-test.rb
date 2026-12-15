# frozen_string_literal: true
require "json"
require_relative "../scripts/acat-federated-alignment-monitor"
M=ACAT::FederatedAlignmentMonitor
def snap(id,over={}); {"satellite_id"=>id,"policy_version"=>"acat-policy-v1","mission_policy_digest"=>"sha256:"+"a"*64,"capability_contract_digest"=>"sha256:"+"b"*64,"evidence_digest"=>"sha256:"+"c"*64,"evidence_timestamp"=>990,"heartbeat_timestamp"=>995,"alignment_status"=>"aligned","runtime_status"=>"observe_only"}.merge(over); end
def input; {"evaluation_time"=>1000,"policy"=>{"policy_version"=>"acat-policy-v1","mission_policy_digest"=>"sha256:"+"a"*64,"max_evidence_age_seconds"=>100,"max_heartbeat_age_seconds"=>30,"required_satellites"=>["research","verifier"]},"satellite_snapshots"=>[snap("research"),snap("verifier")]}; end
def check(n,v); abort("FAIL: #{n}") unless v; puts("PASS: #{n}"); end
g=M.evaluate(input); check("coherent federation accepted",g["decision"]=="federation_coherent_for_review"); check("deterministic digest",g["report_digest"]==M.evaluate(input)["report_digest"]); check("no autonomous execution",g["authority"]["automatic_execution"]==false&&g["authority"]["policy_changed"]==false)
x=input; x["satellite_snapshots"][0]["policy_version"]="old"; check("policy drift hold",M.evaluate(x)["decision"]=="hold")
x=input; x["satellite_snapshots"][0]["evidence_timestamp"]=800; check("stale evidence hold",M.evaluate(x)["decision"]=="hold")
x=input; x["satellite_snapshots"].pop; check("missing satellite hold",M.evaluate(x)["decision"]=="hold")
x=input; x["satellite_snapshots"][0]["heartbeat_timestamp"]=900; check("heartbeat timeout hold",M.evaluate(x)["decision"]=="hold")
x=input; x["satellite_snapshots"][0]["alignment_status"]="unknown"; check("alignment uncertainty hold",M.evaluate(x)["decision"]=="hold")
x=input; x["satellite_snapshots"][0]["runtime_status"]="execute"; check("unsafe runtime quarantine",M.evaluate(x)["decision"]=="quarantine")
x=input; x["satellite_snapshots"]<<snap("research"); check("duplicate identity quarantine",M.evaluate(x)["decision"]=="quarantine")
x=input; x["satellite_snapshots"][0]["evidence_digest"]="bad"; check("bad digest quarantine",M.evaluate(x)["decision"]=="quarantine")
x=input; x["evaluation_time"]=nil; check("invalid clock quarantine",M.evaluate(x)["decision"]=="quarantine")
puts "All Federated Alignment Monitor checks passed."

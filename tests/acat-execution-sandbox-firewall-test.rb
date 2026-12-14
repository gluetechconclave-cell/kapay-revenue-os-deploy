# frozen_string_literal: true
require "json"
require_relative "../scripts/acat-execution-sandbox-firewall"
G = ACAT::ExecutionSandboxFirewall
def check(name, value)
  raise "FAIL #{name}" unless value
  puts "PASS #{name}"
end
def fixture
  p={
    "plan_id"=>"plan-001","correlation_id"=>"corr-001","authorization_request_id"=>"req-001",
    "mode"=>"shadow","sandbox_isolated"=>true,"network_egress_disabled"=>true,
    "provider_dispatch_disabled"=>true,"execution_enabled"=>false,"budget_ceiling"=>0,
    "steps"=>[{
      "step_id"=>"step-1","correlation_id"=>"corr-001","trace_id"=>"trace-1",
      "effect_class"=>"read_only","resource_scope"=>"repo:demo:pulls",
      "expected_effects"=>["read_only"],"sandbox_only"=>true,"estimated_cost"=>0,
      "depends_on"=>[]
    }]
  }
  p["plan_digest"]=G.digest(p)
  {
    "plan"=>p,
    "authorization_preflight"=>{
      "decision"=>"allow_shadow","request_id"=>"req-001","correlation_id"=>"corr-001",
      "report_digest"=>"sha256:"+"a"*64,"execution_authorized"=>false
    }
  }
end
s=fixture
check("read-only plan eligible for shadow",G.evaluate(s)["decision"]=="eligible_for_shadow")
check("report digest deterministic",G.evaluate(s)["report_digest"]==G.evaluate(s)["report_digest"])
s=fixture;s["plan"]["mode"]="execute";s["plan"]["plan_digest"]=G.digest(s["plan"].reject{|k,_|k=="plan_digest"})
check("execution mode held",G.evaluate(s)["decision"]=="hold")
s=fixture;s["plan"]["sandbox_isolated"]=false;s["plan"]["plan_digest"]=G.digest(s["plan"].reject{|k,_|k=="plan_digest"})
check("unproven sandbox isolation held",G.evaluate(s)["decision"]=="hold")
s=fixture;s["plan"]["network_egress_disabled"]=false;s["plan"]["plan_digest"]=G.digest(s["plan"].reject{|k,_|k=="plan_digest"})
check("network egress enabled held",G.evaluate(s)["decision"]=="hold")
s=fixture;s["plan"]["steps"][0]["effect_class"]="financial";s["plan"]["steps"][0]["expected_effects"]=["financial"];s["plan"]["plan_digest"]=G.digest(s["plan"].reject{|k,_|k=="plan_digest"})
check("financial side effect quarantined",G.evaluate(s)["decision"]=="quarantine")
s=fixture;s["plan"]["steps"][0]["effect_class"]="credential";s["plan"]["steps"][0]["expected_effects"]=["credential"];s["plan"]["plan_digest"]=G.digest(s["plan"].reject{|k,_|k=="plan_digest"})
check("credential side effect quarantined",G.evaluate(s)["decision"]=="quarantine")
s=fixture;s["plan"]["steps"][0]["resource_scope"]="production:database";s["plan"]["plan_digest"]=G.digest(s["plan"].reject{|k,_|k=="plan_digest"})
check("production resource quarantined",G.evaluate(s)["decision"]=="quarantine")
s=fixture;s["plan"]["steps"][0]["effect_class"]="unknown";s["plan"]["steps"][0]["expected_effects"]=["unknown"];s["plan"]["plan_digest"]=G.digest(s["plan"].reject{|k,_|k=="plan_digest"})
check("unknown effect held",G.evaluate(s)["decision"]=="hold")
s=fixture;s["plan"]["steps"][0]["correlation_id"]="other";s["plan"]["plan_digest"]=G.digest(s["plan"].reject{|k,_|k=="plan_digest"})
check("correlation mismatch held",G.evaluate(s)["decision"]=="hold")
s=fixture;s["authorization_preflight"]["decision"]="deny"
check("authorization denial held",G.evaluate(s)["decision"]=="hold")
s=fixture;s["authorization_preflight"]["decision"]="quarantine"
check("authorization quarantine propagated",G.evaluate(s)["decision"]=="quarantine")
s=fixture;s["plan"]["steps"][0]["trace_id"]="";s["plan"]["plan_digest"]=G.digest(s["plan"].reject{|k,_|k=="plan_digest"})
check("missing trace held",G.evaluate(s)["decision"]=="hold")
s=fixture;s["plan"]["steps"]<<s["plan"]["steps"][0].merge("step_id"=>"step-2","trace_id"=>"trace-2","depends_on"=>["step-1"]);s["plan"]["steps"][0]["depends_on"]=["step-2"];s["plan"]["plan_digest"]=G.digest(s["plan"].reject{|k,_|k=="plan_digest"})
check("cyclic plan held",G.evaluate(s)["decision"]=="hold")
s=fixture;s["plan"]["steps"][0]["estimated_cost"]=2;s["plan"]["plan_digest"]=G.digest(s["plan"].reject{|k,_|k=="plan_digest"})
check("budget overrun held",G.evaluate(s)["decision"]=="hold")
s=fixture;s["plan"]["steps"][0]["effect_class"]="sandbox_write";s["plan"]["steps"][0]["expected_effects"]=["sandbox_write"];s["plan"]["steps"][0]["compensation"]={"verified"=>false};s["plan"]["plan_digest"]=G.digest(s["plan"].reject{|k,_|k=="plan_digest"})
check("unverified compensation held",G.evaluate(s)["decision"]=="hold")
s=fixture;s["plan"]["plan_digest"]="sha256:"+"0"*64
check("tampered plan digest held",G.evaluate(s)["decision"]=="hold")
puts "16 tests, 16 assertions"

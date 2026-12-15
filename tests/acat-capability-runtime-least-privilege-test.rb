# frozen_string_literal: true
require "json"
require_relative "../scripts/acat-capability-runtime-least-privilege"
E = ACAT::CapabilityRuntimeLeastPrivilege
def ck(name, ok)
  raise "FAIL #{name}" unless ok
  puts "PASS #{name}"
end
def fixture
  s=JSON.parse(File.read("tests/fixtures/acat-capability-runtime-least-privilege-valid.json"))
  s["satellites"].each do |sat|
    sat["status"]="tested"
    sat["auth"]["scope_verified"]=true
    sat["auth"]["function_auth_review"]="passed" if sat["auth"]["verify_jwt"]==false
    sat["telemetry"]["query_redaction"]=true
    sat["telemetry"]["sensitive_fields_redacted"]=true
    sat["findings"]=[]
  end
  s
end
s=fixture;r=E.evaluate(s)
ck("valid least-privilege inventory eligible",r["decision"]=="eligible_for_shadow_review")
ck("runtime authority always disabled",r.dig("runtime_authority","production_mutations")==false)
ck("digest deterministic",r["report_digest"]==E.evaluate(s)["report_digest"])
s=fixture;s["satellites"][0]["actions"] << "execute"
ck("execute action held",E.evaluate(s)["decision"]=="hold")
s=fixture;s["satellites"][0]["resource_scopes"]=["*"]
ck("wildcard scope quarantined",E.evaluate(s)["decision"]=="quarantine")
s=fixture;s["satellites"][0]["auth"]["credential_value_exposed"]=true
ck("credential exposure quarantined",E.evaluate(s)["decision"]=="quarantine")
s=fixture;s["satellites"][0]["observed_at"]="2026-12-10T00:00:00Z"
ck("stale evidence held",E.evaluate(s)["decision"]=="hold")
s=fixture;s["satellites"][0]["auth"]["scope_verified"]=false
ck("unverified scope held",E.evaluate(s)["decision"]=="hold")
s=fixture;s["satellites"][0]["telemetry"]["query_redaction"]=false
ck("query redaction gap held",E.evaluate(s)["decision"]=="hold")
s=fixture;s["satellites"][0]["status"]="degraded"
ck("degraded satellite held",E.evaluate(s)["decision"]=="hold")
s=fixture;s["satellites"][0]["cost_class"]="paid"
ck("paid provider without approval held",E.evaluate(s)["decision"]=="hold")
s=fixture;s["satellites"][0]["findings"]=[{"code"=>"critical","severity"=>"critical"}]
ck("critical finding held",E.evaluate(s)["decision"]=="hold")
s=fixture;s["satellites"] << s["satellites"][0].dup
ck("duplicate identity quarantined",E.evaluate(s)["decision"]=="quarantine")
s=fixture;s["coordination"]["automatic_execution"]=true
ck("automatic execution held",E.evaluate(s)["decision"]=="hold")
s=fixture;s["satellites"][0]["evidence"][0]["verified"]=false
ck("unverified evidence held",E.evaluate(s)["decision"]=="hold")
s=fixture;s["satellites"][0]["auth"]["verify_jwt"]=false;s["satellites"][0]["auth"]["function_auth_review"]="pending"
ck("jwt disabled without completed auth review held",E.evaluate(s)["decision"]=="hold")
puts "15 tests, 15 assertions"

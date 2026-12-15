# frozen_string_literal: true
require "json";require_relative "../scripts/acat-federated-cognitive-interoperability"
E=ACAT::FederatedCognitiveInteroperability
def ck(n,v);raise "FAIL #{n}" unless v;puts "PASS #{n}";end
def fx
 t={"task_id"=>"task-001","revision"=>3,"capability"=>"research.summarize","required_scopes"=>["public.read"],"data_classification"=>"internal"}
 rq={"satellite_id"=>"research-core","contract_digest"=>"sha256:#{"1"*64}"}
 p={"satellite_id"=>"exa-adapter","adapter_version"=>"1.2.0","contract_digest"=>"sha256:#{"2"*64}"}
 q={"correlation_id"=>"corr-001","task_id"=>t["task_id"],"task_revision"=>3,"capability"=>t["capability"],"scopes"=>t["required_scopes"]};q["digest"]=E.digest(q)
 c={"capability"=>t["capability"],"scopes"=>t["required_scopes"],"provider_id"=>p["satellite_id"],"execution_status"=>"not_executed","provider_invoked"=>false};c["plan_digest"]=E.digest(c)
 ev=[{"evidence_id"=>"ev-001","digest"=>"sha256:#{"3"*64}","source"=>"public-source-1","provider_id"=>p["satellite_id"],"observed_at"=>"2026-12-15T08:00:00Z","expires_at"=>"2026-12-16T08:00:00Z","signature_verified"=>true,"classification"=>"public"}]
 s={"state"=>"completed_for_review","task_id"=>t["task_id"],"task_revision"=>3,"correlation_id"=>"corr-001","request_digest"=>q["digest"],"provider_id"=>p["satellite_id"],"evidence_refs"=>ev,"review_record_digest"=>"sha256:#{"4"*64}"};s["digest"]=E.digest(s)
 [{"protocol"=>"acat.federated_cognitive_interoperability","protocol_version"=>1,"exchange_id"=>"exchange-001","correlation_id"=>"corr-001","idempotency_key"=>"idem-001","task"=>t,"requester"=>rq,"provider"=>p,"request"=>q,"capability"=>c,"response"=>s}]
end
x=fx;r=E.evaluate(x);puts JSON.pretty_generate(r)
ck("valid exchange reviewable",r["decision"]=="exchange_coherent_for_human_review")
ck("authority disabled",r["authority"].values_at("provider_invocation","task_execution","memory_write","production_mutation").all?{|v|v==false})
ck("deterministic report",r["report_digest"]==E.evaluate(x)["report_digest"])
y=Marshal.load(Marshal.dump(x));y["response"]["task_revision"]=4;y["response"]["digest"]=E.digest(y["response"]);ck("task revision mismatch",E.evaluate(y)["quarantine_reasons"].include?("response_task_mismatch"))
y=Marshal.load(Marshal.dump(x));y["response"]["request_digest"]="sha256:#{"9"*64}";y["response"]["digest"]=E.digest(y["response"]);ck("request-response binding",E.evaluate(y)["quarantine_reasons"].include?("response_request_digest_mismatch"))
y=Marshal.load(Marshal.dump(x));y["capability"]["provider_invoked"]=true;y["capability"]["plan_digest"]=E.digest(y["capability"]);ck("provider invocation prohibited",E.evaluate(y)["quarantine_reasons"].include?("capability_provider_invocation_detected"))
y=Marshal.load(Marshal.dump(x));y["response"]["evidence_refs"]<<y["response"]["evidence_refs"][0];y["response"]["digest"]=E.digest(y["response"]);ck("duplicate evidence quarantined",E.evaluate(y)["quarantine_reasons"].any?{|v|v.start_with?("duplicate_evidence_id")})
y=Marshal.load(Marshal.dump(x));y["response"]["evidence_refs"][0]["classification"]="restricted";y["response"]["digest"]=E.digest(y["response"]);ck("classification ceiling enforced",E.evaluate(y)["quarantine_reasons"].include?("evidence_classification_exceeds_task:0"))
y=Marshal.load(Marshal.dump(x));y["response"]["evidence_refs"][0]["signature_verified"]=false;y["response"]["digest"]=E.digest(y["response"]);ck("unverified evidence quarantined",E.evaluate(y)["quarantine_reasons"].include?("evidence_signature_not_verified:0"))
y=Marshal.load(Marshal.dump(x));y["response"]["review_record_digest"]=nil;y["response"]["digest"]=E.digest(y["response"]);ck("missing review record held",E.evaluate(y)["holds"].include?("approval_record_missing"))
y=Marshal.load(Marshal.dump(x));y["credentials"]={"access_token"=>"redacted"};ck("sensitive field quarantined",E.evaluate(y)["quarantine_reasons"].include?("forbidden_sensitive_or_executable_field"))
y=Marshal.load(Marshal.dump(x));y["correlation_id"]="other";ck("correlation mismatch quarantined",E.evaluate(y)["quarantine_reasons"].include?("request_correlation_mismatch"))
y=Marshal.load(Marshal.dump(x));y["response"]["evidence_refs"][0]["expires_at"]="not-a-date";y["response"]["digest"]=E.digest(y["response"]);ck("invalid expiry held",E.evaluate(y)["holds"].include?("evidence_expiry_invalid:0"))
puts "All ACAT 3A.50 interoperability tests passed."

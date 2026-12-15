# frozen_string_literal: true
require "digest";require_relative "../scripts/acat-shadow-replay-observability";E=ACAT::ShadowReplayObservability
def fixture
 p='{"op":"summarize","ref":"evidence-7"}';h="sha256:#{Digest::SHA256.hexdigest(p)}"
 {"evaluation_time"=>"2026-12-14T10:00:00Z","ledger"=>[],"events"=>[{"event_id"=>"evt-1","correlation_id"=>"corr-1","idempotency_key"=>"idem-1","payload"=>p,"payload_sha256"=>h,"issued_at"=>"2026-12-14T09:59:00Z","expires_at"=>"2026-12-14T10:02:00Z"}],"traces"=>[{"span_id"=>"span-1","correlation_id"=>"corr-1","satellite_id"=>"research","duration_ms"=>12}],"metrics"=>{"estimated_cost_units"=>2,"actual_cost_units"=>2.5,"estimated_latency_ms"=>100,"actual_latency_ms"=>125}}
end
def check(n,v);raise "FAIL #{n}" unless v;puts "PASS #{n}";end
r=E.evaluate(fixture);check("new event replay candidate",r.dig("events",0,"disposition")=="replay_candidate");check("report only",r["decision"]=="shadow_report_only");check("no dispatch",r.dig("execution_boundary","event_dispatch")==false);check("no side effects",r.dig("execution_boundary","side_effects")==false)
x=fixture;x["ledger"]=[{"idempotency_key"=>"idem-1","payload_sha256"=>r.dig("events",0,"payload_sha256")}];check("same idempotency suppressed",E.evaluate(x).dig("events",0,"disposition")=="duplicate_suppressed")
x=fixture;x["ledger"]=[{"idempotency_key"=>"idem-1","payload_sha256"=>"sha256:#{"0"*64}"}];check("idempotency collision quarantined",E.evaluate(x).dig("events",0,"disposition")=="quarantine")
x=fixture;x["events"][0]["payload"]="tampered";check("payload tampering held",E.evaluate(x).dig("events",0,"disposition")=="hold")
x=fixture;x["events"][0]["expires_at"]="2026-12-14T09:58:00Z";check("expired event held",E.evaluate(x).dig("events",0,"disposition")=="hold")
x=fixture;x["traces"]=[];check("missing trace observed",E.evaluate(x)["warnings"].any?{|v|v.include?("events_without_trace_spans")})
x=fixture;x["traces"]<<x["traces"][0].merge("span_id"=>"span-1");check("duplicate span detected",E.evaluate(x)["reasons"].any?{|v|v.include?("duplicate_trace_span_id")})
check("cost delta measured",r.dig("metrics_comparison","cost_delta_units")==0.5);check("latency delta measured",r.dig("metrics_comparison","latency_delta_ms")==25)
x=fixture;x["metrics"]={};check("unknown measurements incomplete",E.evaluate(x).dig("metrics_comparison","measurement_status")=="incomplete")
check("digest deterministic",E.evaluate(fixture)["report_digest"]==E.evaluate(fixture)["report_digest"])
x=fixture;x["ledger"]=[{"idempotency_key"=>"idem-1","payload_sha256"=>"sha256:a"},{"idempotency_key"=>"idem-1","payload_sha256"=>"sha256:b"}];check("ledger conflict surfaced",E.evaluate(x)["reasons"].any?{|v|v.start_with?("ledger_conflict")})
puts "14 tests, 14 assertions"

# frozen_string_literal: true
require "digest"
require_relative "../scripts/acat-federated-runtime-mesh"
E=ACAT::FederatedRuntimeMesh
def fixture
 payload='{"task":"summarize","input_ref":"ev-42"}'; h="sha256:#{Digest::SHA256.hexdigest(payload)}"
 {"evaluation_time"=>"2026-12-14T10:00:00Z","event"=>{"event_id"=>"evt-001","correlation_id"=>"corr-001","idempotency_key"=>"idem-001","source_satellite"=>"research","target_satellite"=>"analysis","capability"=>"summarize","payload"=>payload,"payload_sha256"=>h,"issued_at"=>"2026-12-14T09:59:00Z","expires_at"=>"2026-12-14T10:02:00Z","classification"=>"internal","requested_scopes"=>["read_evidence"],"estimated_cost_units"=>2,"signature_attestation"=>{"status"=>"verified","verifier_id"=>"gateway-v1","verified_payload_sha256"=>h}},"adapter"=>{"adapter_id"=>"analysis","provider"=>"internal","status"=>"verified","capabilities"=>["summarize"],"allowed_scopes"=>["read_evidence"]},"policy"=>{"max_payload_bytes"=>4096,"max_ttl_seconds"=>300,"max_cost_units"=>5}}
end
def check(n,v); raise "FAIL #{n}" unless v; puts "PASS #{n}"; end
check("valid event shadow eligible",E.evaluate(fixture)["decision"]=="eligible_for_shadow")
check("dispatch disabled",E.evaluate(fixture).dig("authority","automatic_dispatch")==false)
check("adapter invocation disabled",E.evaluate(fixture).dig("execution_boundary","adapter_invocation")==false)
x=fixture;x["event"]["payload_sha256"]="sha256:#{"0"*64}";check("payload tampering quarantined",E.evaluate(x)["decision"]=="quarantine")
x=fixture;x["event"]["signature_attestation"]["status"]="unknown";check("unverified signature quarantined",E.evaluate(x)["decision"]=="quarantine")
x=fixture;x["adapter"]["status"]="candidate";check("unverified adapter held",E.evaluate(x)["decision"]=="hold")
x=fixture;x["event"]["capability"]="execute_shell";check("undeclared capability held",E.evaluate(x)["decision"]=="hold")
x=fixture;x["event"]["requested_scopes"]<< "credential_access";check("credential scope quarantined",E.evaluate(x)["decision"]=="quarantine")
x=fixture;x["event"]["expires_at"]="2026-12-14T09:58:00Z";check("expired event held",E.evaluate(x)["decision"]=="hold")
x=fixture;x["event"]["expires_at"]="2026-12-14T11:00:00Z";check("excessive ttl held",E.evaluate(x)["decision"]=="hold")
x=fixture;x["event"]["estimated_cost_units"]=9;check("cost ceiling enforced",E.evaluate(x)["decision"]=="hold")
x=fixture;x["event"]["estimated_cost_units"]=nil;check("unknown cost held",E.evaluate(x)["decision"]=="hold")
x=fixture;x["event"]["classification"]="secret";check("unknown classification held",E.evaluate(x)["decision"]=="hold")
x=fixture;x["event"]["requested_scopes"]=["write_database"];check("unauthorized scope held",E.evaluate(x)["decision"]=="hold")
x=fixture;x["event"].delete("correlation_id");check("missing correlation id held",E.evaluate(x)["decision"]=="hold")
check("report digest deterministic",E.evaluate(fixture)["report_digest"]==E.evaluate(fixture)["report_digest"])
puts "15 tests, 15 assertions"

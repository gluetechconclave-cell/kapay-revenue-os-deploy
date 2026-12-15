# frozen_string_literal: true
require_relative "../scripts/acat-federated-autonomy-control-plane"
P = ACATFederatedAutonomyControlPlane

def check(name, condition)
  raise "FAIL: #{name}" unless condition
  puts "PASS: #{name}"
end

def request
  domains = P::DOMAINS
  {
    "schema" => "acat.federated-autonomy-control-plane",
    "version" => 1,
    "correlation_id" => "acat-run-20261216-0001",
    "evidence" => domains.map.with_index do |domain, i|
      {
        "domain" => domain, "status" => "pass",
        "evidence_digest" => "sha256:" + (i.to_s(16).rjust(64, "0")),
        "source_commit" => i.to_s(16).rjust(40, "0"),
        "observed_at" => 1_797_408_000
      }
    end
  }
end

x = request
check("complete evidence reaches review only", P.evaluate(x)["decision"] == "ready_for_human_review")
check("deterministic digest", P.evaluate(x)["report_digest"] == P.evaluate(x)["report_digest"])
x = request; x["evidence"].pop
check("missing domain holds", P.evaluate(x)["decision"] == "hold")
x = request; x["evidence"][0]["status"] = "hold"
check("upstream hold propagates", P.evaluate(x)["decision"] == "hold")
x = request; x["evidence"][0]["status"] = "quarantine"
check("upstream quarantine propagates", P.evaluate(x)["decision"] == "quarantine")
x = request; x["evidence"] << x["evidence"][0].dup
check("duplicate domain quarantined", P.evaluate(x)["decision"] == "quarantine")
x = request; x["evidence"][0]["evidence_digest"] = "not-a-digest"
check("malformed digest quarantined", P.evaluate(x)["decision"] == "quarantine")
x = request; x["evidence"][0]["source_commit"] = "main"
check("unpinned source quarantined", P.evaluate(x)["decision"] == "quarantine")
x = request; x["correlation_id"] = "short"
check("invalid correlation quarantined", P.evaluate(x)["decision"] == "quarantine")
x = request; x["evidence"][0]["domain"] = "execution"
check("unknown domain quarantined", P.evaluate(x)["decision"] == "quarantine")
x = request; x["evidence"][0]["observed_at"] = "yesterday"
check("invalid observation time quarantined", P.evaluate(x)["decision"] == "quarantine")
result = P.evaluate(request)
check("execution authority remains disabled", result.dig("authority", "testnet_dispatch") == false && result.dig("authority", "live_execution") == false)
puts "11 tests, 11 assertions"

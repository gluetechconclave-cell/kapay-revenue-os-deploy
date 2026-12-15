# frozen_string_literal: true
require "json"
require_relative "../scripts/acat-skill-supply-chain-gate"
G=ACAT::SkillSupplyChainGate
def ck(n,v);raise "FAIL #{n}" unless v;puts "PASS #{n}";end
def d(c);"sha256:"+c*64;end
def fx
 ad=d("a")
 {"manifest"=>{"package_id"=>"skill.pkg-1"},"artifact"=>{"artifact_type"=>"documentation","artifact_digest"=>ad,"files"=>[{"path"=>"docs/skill.md","digest"=>d("b"),"size_bytes"=>128}]},
 "provenance"=>{"subject_digest"=>ad,"source_id"=>"repo.main","builder_id"=>"ci.runner","created_at"=>"2026-12-15T06:00:00Z","signature_digest"=>d("c"),"trust_root_digest"=>d("d")},
 "sbom"=>{"format"=>"SPDX-2.3","digest"=>d("e"),"dependencies"=>[{"name"=>"ruby","version"=>"3.3","license"=>"MIT"}]},
 "scans"=>%w[static_analysis dependency_audit malware_scan secret_scan].map.with_index{|n,i|{"name"=>n,"tool_id"=>"scanner-#{i}","status"=>"clean","fresh"=>true,"evidence_digest"=>d("f")}},
 "sandbox_plan"=>{"allowed_capabilities"=>[],"read_only"=>true,"limits"=>{"cpu_ms"=>1000,"memory_mb"=>128,"wall_time_ms"=>2000},"execution_mode"=>"not_executed_metadata_review_only"},
 "rollback"=>{"previous_release_digest"=>d("1"),"validation_evidence"=>"restore rehearsal","owner_id"=>"ops.owner"}}
end
s=fx;ck("eligible",G.evaluate(s)["decision"]=="skill_package_eligible_for_human_review");ck("deterministic",G.evaluate(s)["report_digest"]==G.evaluate(s)["report_digest"]);ck("authority false",G.evaluate(s).dig("authority","execution_authorized")==false)
s=fx;s["artifact"]["artifact_digest"]="bad";s["provenance"]["subject_digest"]="bad";ck("bad digest hold",G.evaluate(s)["decision"]=="hold")
s=fx;s["artifact"]["files"][0]["path"]="../escape";ck("path traversal quarantine",G.evaluate(s)["decision"]=="quarantine")
s=fx;s["provenance"]["subject_digest"]=d("9");ck("provenance mismatch quarantine",G.evaluate(s)["decision"]=="quarantine")
s=fx;s["provenance"]["signature_digest"]=nil;ck("signature missing hold",G.evaluate(s)["decision"]=="hold")
s=fx;s["sbom"]["dependencies"]=[];ck("SBOM missing hold",G.evaluate(s)["decision"]=="hold")
s=fx;s["scans"].pop;ck("scan missing hold",G.evaluate(s)["decision"]=="hold")
s=fx;s["scans"][2]["status"]="malicious";ck("malware quarantine",G.evaluate(s)["decision"]=="quarantine")
s=fx;s["scans"][0]["status"]="unknown";ck("scan not clean hold",G.evaluate(s)["decision"]=="hold")
s=fx;s["sandbox_plan"]["allowed_capabilities"]=["network"];ck("network capability quarantine",G.evaluate(s)["decision"]=="quarantine")
s=fx;s["sandbox_plan"]["read_only"]=false;ck("not read only hold",G.evaluate(s)["decision"]=="hold")
s=fx;s["rollback"]["previous_release_digest"]=nil;ck("rollback missing hold",G.evaluate(s)["decision"]=="hold")
s=fx;s["artifact"]["credentials"]="x";ck("credential key quarantine",G.evaluate(s)["decision"]=="quarantine")
s=fx;s["scans"]<<s["scans"][0];ck("duplicate scans quarantine",G.evaluate(s)["decision"]=="quarantine")
ck("malformed fails closed",G.evaluate({"unexpected"=>true})["decision"]=="quarantine")
puts "15 tests, 15 assertions"

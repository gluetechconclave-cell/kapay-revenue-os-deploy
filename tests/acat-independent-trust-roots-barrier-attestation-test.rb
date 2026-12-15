# frozen_string_literal: true
require "json"; require "openssl"; require "base64"
require_relative "../scripts/acat-independent-trust-roots-barrier-attestation"
E=ACAT::IndependentTrustRootsBarrierAttestation
def check(n,v); raise "FAIL: #{n}" unless v; puts "PASS: #{n}"; end
def fixture
 now="2026-12-15T08:00:00Z"; ks={}
 specs=[["a","issuer-a","anchor_issuer"],["b","issuer-b","anchor_issuer"],["c","coord","barrier_coordinator"]]
 kl=specs.map{|id,issuer,role|k=OpenSSL::PKey.generate_key("ED25519");ks[id]=k;{"key_id"=>id,"issuer"=>issuer,"role"=>role,"public_key_pem"=>k.public_to_pem}}
 roots={"sequence"=>9,"keys"=>kl}
 sign=lambda{|r,id|r["signature"]={"algorithm"=>"Ed25519","key_id"=>id,"value"=>Base64.strict_encode64(ks[id].sign(nil,E.signed_payload(r)))};r["record_digest"]=E.digest(r,["record_digest"]);r}
 anchors=%w[sat-a sat-b].each_with_index.map do |id,n|
  kid=n==0 ? "a" : "b"; issuer=n==0 ? "issuer-a" : "issuer-b"
  sign.call({"satellite_id"=>id,"generation"=>4+n,"journal_sequence"=>70+n,"checkpoint_digest"=>E.sha("cp#{id}"),"journal_head_digest"=>E.sha("j#{id}"),"observed_at"=>now,"issuer"=>issuer,"issuer_domain"=>"domain-#{kid}","key_id"=>kid},kid)
 end
 ar={"sequence"=>14,"anchors"=>anchors}
 commits=anchors.to_h{|a|[a["satellite_id"],{"record_digest"=>a["record_digest"],"generation"=>a["generation"],"journal_sequence"=>a["journal_sequence"]}]}
 b={"recovery_id"=>"rec-48","barrier_epoch"=>"epoch-48","required_satellites"=>%w[sat-a sat-b],"anchor_commitments"=>commits,"coordinator"=>{"issuer"=>"coord","key_id"=>"c"},"issued_at"=>now,"expires_at"=>"2026-12-15T09:00:00Z"}
 b["signature"]={"algorithm"=>"Ed25519","key_id"=>"c","value"=>Base64.strict_encode64(ks["c"].sign(nil,E.signed_payload(b)))}
 i={"evaluation_time"=>now,"policy"=>{"max_revocation_age_seconds"=>3600,"minimum_independent_anchor_issuer_domains"=>2},
 "root_registry"=>roots,"expected_root_registry_digest"=>E.sha(E.json(roots)),"minimum_root_registry_sequence"=>9,
 "anchor_registry"=>ar,"expected_anchor_registry_digest"=>E.sha(E.json(ar)),"minimum_anchor_registry_sequence"=>14,
 "revocation_snapshot"=>{"observed_at"=>"2026-12-15T07:59:00Z","expires_at"=>"2026-12-15T09:00:00Z","revoked_key_ids"=>[]},"barrier_attestation"=>b}
 [i,ks]
end
i,keys=fixture; good=E.evaluate(i)
check("valid independent roots and barrier accepted",good["decision"]=="barrier_attested_for_review")
check("both anchor signatures verified",good["verified_anchor_count"]==2)
check("coordinator signature checked",good["coordinator_signature_checked"])
check("deterministic report",good["report_digest"]==E.evaluate(i)["report_digest"])
check("authority remains disabled",good["authority"].values_at("trust_promotion","root_rotation","rollback_execution","production_mutations").all?{|v|v==false})
x=Marshal.load(Marshal.dump(i));x["minimum_root_registry_sequence"]=10;check("root registry rollback quarantined",E.evaluate(x)["quarantine_reasons"].include?("root_registry_rollback_detected"))
x=Marshal.load(Marshal.dump(i));x["minimum_anchor_registry_sequence"]=15;check("anchor registry rollback quarantined",E.evaluate(x)["quarantine_reasons"].include?("anchor_registry_rollback_detected"))
x=Marshal.load(Marshal.dump(i));x["barrier_attestation"]["barrier_epoch"]="forked";check("coordinator barrier tampering quarantined",E.evaluate(x)["quarantine_reasons"].include?("barrier_coordinator_signature_invalid"))
x=Marshal.load(Marshal.dump(i));x["anchor_registry"]["anchors"][0]["generation"]=2;check("anchor tampering quarantined",E.evaluate(x)["quarantine_reasons"].any?{|v|v.start_with?("anchor_signature_invalid:")})
x=Marshal.load(Marshal.dump(i));x["anchor_registry"]["anchors"].pop;x["expected_anchor_registry_digest"]=E.sha(E.json(x["anchor_registry"]));check("missing anchor held",E.evaluate(x)["decision"]=="hold")
x=Marshal.load(Marshal.dump(i));x["anchor_registry"]["anchors"][1]["issuer_domain"]="domain-a";check("issuer-domain quorum enforced",E.evaluate(x)["holds"].include?("independent_anchor_issuer_quorum_not_met"))
x=Marshal.load(Marshal.dump(i));x["revocation_snapshot"]["revoked_key_ids"]=["c"];check("revoked coordinator quarantined",E.evaluate(x)["quarantine_reasons"].include?("barrier_coordinator_key_revoked"))
x=Marshal.load(Marshal.dump(i));x["expected_root_registry_digest"]="sha256:#{"0"*64}";check("root pin mismatch quarantined",E.evaluate(x)["quarantine_reasons"].include?("root_registry_pin_mismatch"))
puts "All independent trust-root and barrier-attestation tests passed."

# frozen_string_literal: true
require "json";require "openssl";require "base64"
require_relative "../scripts/acat-transparency-ledger-threshold-governance"
E=ACAT::TransparencyLedgerThresholdGovernance
def ck(n,v);raise "FAIL #{n}" unless v;puts "PASS #{n}";end
def fixture
 keys={};make=lambda{|id,issuer,role,domain|k=OpenSSL::PKey.generate_key("ED25519");keys[id]=k;{"key_id"=>id,"issuer"=>issuer,"role"=>role,"administrative_domain"=>domain,"public_key_pem"=>k.public_to_pem}}
 cr={"sequence"=>4,"custodians"=>[make.call("c1","org1","governance_custodian","domain1"),make.call("c2","org2","governance_custodian","domain2")]}
 wr={"sequence"=>8,"witnesses"=>[make.call("w1","witness1","transparency_witness","wdom1"),make.call("w2","witness2","transparency_witness","wdom2")]}
 proposal={"action"=>"ROOT_ROTATE","target_key_id"=>"root-next","reason"=>"scheduled test rotation","proposal_id"=>"p-1"};pd=E.sha(E.json(proposal))
 approvals=%w[c1 c2].map do |id|
  k=cr["custodians"].find{|x|x["key_id"]==id};a={"key_id"=>id,"issuer"=>k["issuer"],"proposal_digest"=>pd}
  a["signature"]={"algorithm"=>"Ed25519","key_id"=>id,"value"=>Base64.strict_encode64(keys[id].sign(nil,E.signed_payload(a)))};a
 end
 e={"sequence"=>1,"previous_digest"=>"GENESIS","proposal"=>proposal,"proposal_digest"=>pd,"approvals"=>approvals};e["record_digest"]=E.record_digest(e)
 cp={"tree_size"=>1,"merkle_root"=>E.merkle_root([e["record_digest"]]),"issued_at"=>"2026-12-15T08:00:00Z"}
 unsigned=E.json(cp);cp["signatures"]=%w[w1 w2].map do |id|
  k=wr["witnesses"].find{|x|x["key_id"]==id};{"algorithm"=>"Ed25519","key_id"=>id,"issuer"=>k["issuer"],"value"=>Base64.strict_encode64(keys[id].sign(nil,unsigned))}
 end
 i={"entries"=>[e],"custodian_registry"=>cr,"witness_registry"=>wr,"expected_custodian_registry_digest"=>E.sha(E.json(cr)),
 "expected_witness_registry_digest"=>E.sha(E.json(wr)),"minimum_custodian_registry_sequence"=>4,"minimum_witness_registry_sequence"=>8,
 "minimum_checkpoint_sequence"=>1,"expected_checkpoint_digest"=>E.sha(E.json(cp)),"checkpoint"=>cp,
 "policy"=>{"custodian_threshold"=>2,"independent_custodian_domains"=>2,"witness_threshold"=>2}};[i,keys]
end
i,_=fixture;g=E.evaluate(i)
ck("valid threshold governance checkpoint",g["decision"]=="transparency_checkpoint_attested_for_review")
ck("two independent witnesses verified",g["verified_witness_count"]==2)
ck("deterministic merkle root",g["merkle_root"]==E.evaluate(i)["merkle_root"])
ck("no authority granted",g["authority"].values_at("root_rotation","trust_promotion","production_mutations").all?{|v|v==false})
x=Marshal.load(Marshal.dump(i));x["minimum_checkpoint_sequence"]=2;ck("checkpoint rollback quarantined",E.evaluate(x)["quarantine_reasons"].include?("checkpoint_rollback_detected"))
x=Marshal.load(Marshal.dump(i));x["expected_checkpoint_digest"]="sha256:#{"0"*64}";ck("external checkpoint pin enforced",E.evaluate(x)["quarantine_reasons"].include?("external_checkpoint_pin_mismatch"))
x=Marshal.load(Marshal.dump(i));x["entries"][0]["proposal"]["action"]="UNSAFE";x["entries"][0]["record_digest"]=E.record_digest(x["entries"][0]);ck("unlisted action quarantined",E.evaluate(x)["quarantine_reasons"].include?("governance_action_not_allowlisted:1"))
x=Marshal.load(Marshal.dump(i));x["entries"][0]["approvals"].pop;x["entries"][0]["record_digest"]=E.record_digest(x["entries"][0]);x["checkpoint"]["merkle_root"]=E.merkle_root([x["entries"][0]["record_digest"]]);x["expected_checkpoint_digest"]=E.sha(E.json(x["checkpoint"]));ck("custodian threshold enforced",E.evaluate(x)["holds"].include?("proposal_quorum_not_met:1"))
x=Marshal.load(Marshal.dump(i));x["checkpoint"]["signatures"].pop;x["expected_checkpoint_digest"]=E.sha(E.json(x["checkpoint"]));ck("witness threshold enforced",E.evaluate(x)["holds"].include?("checkpoint_witness_quorum_not_met"))
x=Marshal.load(Marshal.dump(i));x["entries"][0]["previous_digest"]="fork";ck("ledger fork detected",E.evaluate(x)["quarantine_reasons"].include?("ledger_previous_digest_mismatch:1"))
x=Marshal.load(Marshal.dump(i));x["expected_custodian_registry_digest"]="sha256:#{"0"*64}";ck("custodian pin enforced",E.evaluate(x)["quarantine_reasons"].include?("custodian_registry_pin_mismatch"))
puts "All transparency ledger governance tests passed."

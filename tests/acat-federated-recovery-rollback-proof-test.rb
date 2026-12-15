# frozen_string_literal: true
require "json"; require "openssl"; require "base64"
require_relative "../scripts/acat-federated-recovery-rollback-proof"
R=ACAT::FederatedRecoveryRollbackProof
def check(n,v); raise "FAIL: #{n}" unless v; puts "PASS: #{n}"; end
def fixture
  now="2026-12-15T06:00:00Z"; key=OpenSSL::PKey.generate_key("ED25519")
  tr={"keys"=>[{"key_id"=>"rk","issuer"=>"issuer","provider"=>"provider","algorithm"=>"Ed25519","public_key_pem"=>key.public_to_pem,"valid_from"=>"2026-12-14T00:00:00Z","valid_until"=>"2026-12-16T00:00:00Z"}]}
  ids=%w[research reasoning]; pol=ids.to_h{|x|[x,R.sha("p#{x}")]} ; caps=ids.to_h{|x|[x,R.sha("c#{x}")]}
  ceiling=ids.to_h{|x|[x,{"allowed_capabilities"=>%w[observe analyze],"denied_capabilities"=>%w[production_write credential_access]}]}
  build=lambda do |id,g,s|
    c={"satellite_id"=>id,"recovery_id"=>"rec-1","barrier_epoch"=>"epoch-1","generation"=>g,"journal_sequence"=>s,
      "journal_head_digest"=>R.sha("j#{id}#{s}"),"state_digest"=>R.sha("s#{id}#{g}"),"policy_digest"=>pol[id],
      "capability_contract_digest"=>caps[id],"created_at"=>now,"issuer"=>"issuer","provider"=>"provider","key_id"=>"rk",
      "authority"=>{"allowed_capabilities"=>%w[observe analyze],"denied_capabilities"=>%w[production_write credential_access],
        "production_writes"=>false,"credential_access"=>false,"permission_changes"=>false,"external_dispatch"=>false,"autonomous_execution"=>false},
      "signature"=>{"algorithm"=>"Ed25519","key_id"=>"rk","value"=>""}}
    c["signature"]["value"]=Base64.strict_encode64(key.sign(nil,R.signed_bytes(c))); c["checkpoint_digest"]=R.digest(c); c
  end
  cps=[build.call("research",7,120),build.call("reasoning",5,88)]
  manifest={"recovery_id"=>"rec-1","barrier_epoch"=>"epoch-1","required_satellites"=>ids,"checkpoint_digests"=>cps.to_h{|c|[c["satellite_id"],c["checkpoint_digest"]]}}
  anchors={"research"=>{"minimum_generation"=>7,"minimum_journal_sequence"=>120,"checkpoint_digest"=>cps[0]["checkpoint_digest"],"journal_head_digest"=>cps[0]["journal_head_digest"]},
    "reasoning"=>{"minimum_generation"=>5,"minimum_journal_sequence"=>88,"checkpoint_digest"=>cps[1]["checkpoint_digest"],"journal_head_digest"=>cps[1]["journal_head_digest"]}}
  i={"evaluation_time"=>now,"policy"=>{"max_revocation_age_seconds"=>3600},"trust_registry"=>tr,
    "expected_trust_registry_digest"=>R.sha(R.json(tr)),"revocation_snapshot"=>{"observed_at"=>"2026-12-15T05:59:00Z","expires_at"=>"2026-12-15T07:00:00Z","revoked_key_ids"=>[]},
    "recovery_manifest"=>manifest,"checkpoints"=>cps,"trusted_anchors"=>anchors,"expected_policy_digests"=>pol,
    "expected_capability_digests"=>caps,"authority_ceiling"=>ceiling}
  [i,build]
end
i,build=fixture; good=R.evaluate(i)
check("valid federation accepted",good["decision"]=="recovery_coherent_for_review")
check("both signatures verified",good["cryptographically_verified_checkpoint_count"]==2)
check("deterministic report",good["report_digest"]==R.evaluate(i)["report_digest"])
check("restore and rollback remain disabled",good["recovery_plan"]["restore_authorized"]==false&&good["recovery_plan"]["rollback_authorized"]==false)
x=Marshal.load(Marshal.dump(i)); x["checkpoints"][0]["state_digest"]=R.sha("tampered"); check("state tampering quarantined",R.evaluate(x)["decision"]=="quarantine")
x=Marshal.load(Marshal.dump(i)); x["checkpoints"][0]["generation"]=6; check("checkpoint rollback quarantined",R.evaluate(x)["quarantine_reasons"].any?{|z|z.start_with?("checkpoint_rollback_detected:")})
x=Marshal.load(Marshal.dump(i)); x["checkpoints"][0]["journal_sequence"]=119; check("journal rollback quarantined",R.evaluate(x)["quarantine_reasons"].any?{|z|z.start_with?("journal_rollback_detected:")})
x=Marshal.load(Marshal.dump(i)); x["checkpoints"].pop; check("missing satellite held",R.evaluate(x)["decision"]=="hold")
x=Marshal.load(Marshal.dump(i)); x["checkpoints"][1]["barrier_epoch"]="epoch-0"; check("barrier conflict quarantined",R.evaluate(x)["decision"]=="quarantine")
x=Marshal.load(Marshal.dump(i)); x["checkpoints"][0]["policy_digest"]=R.sha("wrong"); check("policy drift held",R.evaluate(x)["decision"]=="hold")
x=Marshal.load(Marshal.dump(i)); x["checkpoints"][0]["authority"]["allowed_capabilities"]<< "production_write"; check("authority expansion quarantined",R.evaluate(x)["decision"]=="quarantine")
x=Marshal.load(Marshal.dump(i)); x["checkpoints"][0]["authority"]["denied_capabilities"].delete("credential_access"); check("weakened deny quarantined",R.evaluate(x)["decision"]=="quarantine")
x=Marshal.load(Marshal.dump(i)); x["revocation_snapshot"]["revoked_key_ids"]=["rk"]; check("revoked issuer quarantined",R.evaluate(x)["decision"]=="quarantine")
x=Marshal.load(Marshal.dump(i)); x["expected_trust_registry_digest"]=R.sha("wrong"); check("trust pin mismatch quarantined",R.evaluate(x)["decision"]=="quarantine")
x=Marshal.load(Marshal.dump(i)); x["recovery_manifest"]["checkpoint_digests"]["research"]=R.sha("wrong"); check("manifest fork quarantined",R.evaluate(x)["decision"]=="quarantine")
x=Marshal.load(Marshal.dump(i)); x["checkpoints"][0]["signature"]["value"]=Base64.strict_encode64("x"*64); check("bad signature quarantined",R.evaluate(x)["decision"]=="quarantine")
x=Marshal.load(Marshal.dump(i)); x["trusted_anchors"].delete("research"); check("missing anchor held",R.evaluate(x)["decision"]=="hold")
x=Marshal.load(Marshal.dump(i)); x["checkpoints"][0]["capability_contract_digest"]=R.sha("wrong"); check("capability drift held",R.evaluate(x)["decision"]=="hold")
puts "All federated recovery/rollback proof checks passed."

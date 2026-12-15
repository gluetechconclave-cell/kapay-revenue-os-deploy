# frozen_string_literal: true
require "json";require "digest";require "base64";require "openssl"
module ACAT
 module TransparencyLedgerThresholdGovernance
  module_function
  def canonical(v);case v;when Hash then v.keys.sort.each_with_object({}){|k,o|o[k]=canonical(v[k])};when Array then v.map{|x|canonical(x)};else v end;end
  def json(v);JSON.generate(canonical(v));end
  def sha(v);"sha256:#{Digest::SHA256.hexdigest(v)}";end
  def signed_payload(v);json(v.reject{|k,_|%w[signature signatures record_digest].include?(k)});end
  def record_digest(v);sha(json(v.reject{|k,_|k=="record_digest"}));end
  def verify_bytes(sig,key,bytes)
   sig.is_a?(Hash)&&sig["algorithm"]=="Ed25519"&&sig["key_id"]==key["key_id"]&&
    OpenSSL::PKey.read(key["public_key_pem"].to_s).verify(nil,Base64.strict_decode64(sig["value"].to_s),bytes)
  rescue StandardError;false;end
  def merkle_root(ds)
   return sha("") if ds.empty?
   level=ds.map{|d|Digest::SHA256.digest("leaf:#{d}")}
   while level.length>1;level=level.each_slice(2).map{|a|Digest::SHA256.digest("node:"+a[0]+(a[1]||a[0]))};end
   "sha256:#{level.first.unpack1("H*")}"
  end
  def evaluate(i)
   holds=[];bad=[];entries=i["entries"].is_a?(Array) ? i["entries"] : []
   cr=i["custodian_registry"].is_a?(Hash) ? i["custodian_registry"] : {};wr=i["witness_registry"].is_a?(Hash) ? i["witness_registry"] : {}
   cp=i["checkpoint"].is_a?(Hash) ? i["checkpoint"] : {}
   bad << "custodian_registry_pin_mismatch" unless i["expected_custodian_registry_digest"]==sha(json(cr))
   bad << "witness_registry_pin_mismatch" unless i["expected_witness_registry_digest"]==sha(json(wr))
   [["custodian",cr,i["minimum_custodian_registry_sequence"]],["witness",wr,i["minimum_witness_registry_sequence"]]].each do |name,r,floor|
    bad << "#{name}_registry_sequence_rollback" if r["sequence"].is_a?(Integer)&&floor.is_a?(Integer)&&r["sequence"]<floor
   end
   holds << "independent_registry_sequence_floor_missing" unless [cr["sequence"],i["minimum_custodian_registry_sequence"],wr["sequence"],i["minimum_witness_registry_sequence"]].all?{|x|x.is_a?(Integer)}
   custodians=(cr["custodians"].is_a?(Array) ? cr["custodians"] : []).to_h{|k|[k["key_id"],k]}
   witnesses=(wr["witnesses"].is_a?(Array) ? wr["witnesses"] : []).to_h{|k|[k["key_id"],k]}
   prev="GENESIS";ds=[];seq=1;actions=[]
   entries.each do |e|
    unless e.is_a?(Hash);bad << "ledger_entry_invalid";next;end
    bad << "ledger_sequence_gap_or_reorder" unless e["sequence"]==seq
    bad << "ledger_previous_digest_mismatch:#{seq}" unless e["previous_digest"]==prev
    actual=record_digest(e);bad << "ledger_entry_digest_mismatch:#{seq}" unless e["record_digest"]==actual
    proposal=e["proposal"].is_a?(Hash) ? e["proposal"] : {};pd=sha(json(proposal))
    bad << "proposal_digest_mismatch:#{seq}" unless e["proposal_digest"]==pd
    approvals=e["approvals"].is_a?(Array) ? e["approvals"] : [];valid=[];domains=[]
    approvals.each do |a|
     next unless a.is_a?(Hash);k=custodians[a["key_id"]]
     next unless k&&k["role"]=="governance_custodian"&&k["issuer"]==a["issuer"]&&a["proposal_digest"]==pd
     next unless verify_bytes(a["signature"],k,signed_payload(a))
     next if valid.include?(a["key_id"]);valid << a["key_id"];domains << k["administrative_domain"]
    end
    pol=i["policy"].is_a?(Hash) ? i["policy"] : {};t=pol["custodian_threshold"].is_a?(Integer) ? pol["custodian_threshold"] : 2
    dt=pol["independent_custodian_domains"].is_a?(Integer) ? pol["independent_custodian_domains"] : t
    holds << "proposal_quorum_not_met:#{seq}" if valid.length<t||domains.compact.uniq.length<dt
    action=proposal["action"];unless %w[ROOT_ADD ROOT_ROTATE ROOT_REVOKE POLICY_CHANGE].include?(action);bad << "governance_action_not_allowlisted:#{seq}";end
    actions << action;prev=actual;ds << actual;seq+=1
   end
   root=merkle_root(ds);bad << "merkle_root_mismatch" unless cp["merkle_root"]==root
   bad << "checkpoint_sequence_mismatch" unless cp["tree_size"]==entries.length
   cpd=sha(json(cp));bad << "external_checkpoint_pin_mismatch" unless i["expected_checkpoint_digest"]==cpd
   floor=i["minimum_checkpoint_sequence"];bad << "checkpoint_rollback_detected" if floor.is_a?(Integer)&&cp["tree_size"].is_a?(Integer)&&cp["tree_size"]<floor
   holds << "checkpoint_sequence_floor_missing" unless floor.is_a?(Integer)
   unsigned=json(cp.reject{|k,_|k=="signatures"});sigs=cp["signatures"].is_a?(Array) ? cp["signatures"] : [];validw=[];wd=[]
   sigs.each do |s|
    next unless s.is_a?(Hash);k=witnesses[s["key_id"]]
    next unless k&&k["role"]=="transparency_witness"&&k["issuer"]==s["issuer"]&&verify_bytes(s,k,unsigned)
    next if validw.include?(s["key_id"]);validw << s["key_id"];wd << k["administrative_domain"]
   end
   wt=i["policy"].is_a?(Hash)&&i["policy"]["witness_threshold"].is_a?(Integer) ? i["policy"]["witness_threshold"] : 2
   holds << "checkpoint_witness_quorum_not_met" if validw.length<wt||wd.compact.uniq.length<wt
   decision=bad.any? ? "quarantine" : holds.any? ? "hold" : "transparency_checkpoint_attested_for_review"
   out={"schema"=>"acat.transparency-ledger-threshold-governance-report","version"=>1,"decision"=>decision,"entry_count"=>entries.length,
    "ledger_head_digest"=>prev,"merkle_root"=>root,"checkpoint_digest"=>cpd,"custodian_registry_digest"=>sha(json(cr)),
    "witness_registry_digest"=>sha(json(wr)),"verified_witness_count"=>validw.length,"verified_witness_domains"=>wd.compact.uniq.sort,
    "recorded_governance_actions"=>actions,"holds"=>holds.uniq.sort,"quarantine_reasons"=>bad.uniq.sort,
    "authority"=>{"root_addition"=>false,"root_rotation"=>false,"root_revocation"=>false,"policy_change"=>false,"registry_mutation"=>false,
    "trust_promotion"=>false,"revocation_execution"=>false,"runtime_restart"=>false,"production_mutations"=>false,"human_approval_required"=>true}}
   out["report_digest"]=sha(json(out));out
  end
 end
end
if $PROGRAM_NAME==__FILE__;puts JSON.pretty_generate(ACAT::TransparencyLedgerThresholdGovernance.evaluate(JSON.parse(File.read(ARGV.fetch(0)))));end

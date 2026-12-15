# frozen_string_literal: true
require "json"; require "digest"; require "time"; require "base64"; require "openssl"
module ACAT
 module IndependentTrustRootsBarrierAttestation
  module_function
  def canonical(v)
   case v
   when Hash then v.keys.sort.each_with_object({}){|k,o|o[k]=canonical(v[k])}
   when Array then v.map{|x|canonical(x)}
   else v end
  end
  def json(v); JSON.generate(canonical(v)); end
  def sha(v); "sha256:#{Digest::SHA256.hexdigest(v)}"; end
  def digest(v,ex); sha(json(v.reject{|k,_|ex.include?(k)})); end
  def timestamp(v); Time.iso8601(v.to_s); rescue ArgumentError,TypeError; nil; end
  def signed_payload(v); json(v.reject{|k,_|%w[signature record_digest].include?(k)}); end
  def verify_signature(r,k)
   s=r["signature"]
   return false unless s.is_a?(Hash)&&s["algorithm"]=="Ed25519"&&s["key_id"]==k["key_id"]
   OpenSSL::PKey.read(k["public_key_pem"].to_s).verify(nil,Base64.strict_decode64(s["value"].to_s),signed_payload(r))
  rescue OpenSSL::PKey::PKeyError,OpenSSL::OpenSSLError,ArgumentError,TypeError
   false
  end
  def evaluate(i)
   p=i["policy"].is_a?(Hash) ? i["policy"] : {}; now=timestamp(i["evaluation_time"])
   roots=i["root_registry"].is_a?(Hash) ? i["root_registry"] : {}
   ar=i["anchor_registry"].is_a?(Hash) ? i["anchor_registry"] : {}
   b=i["barrier_attestation"].is_a?(Hash) ? i["barrier_attestation"] : {}
   holds=[]; bad=[]; verified=[]; rd=sha(json(roots)); ad=sha(json(ar))
   bad << "root_registry_pin_mismatch" unless i["expected_root_registry_digest"]==rd
   bad << "anchor_registry_pin_mismatch" unless i["expected_anchor_registry_digest"]==ad
   rs=roots["sequence"]; rmin=i["minimum_root_registry_sequence"]
   bad << "root_registry_rollback_detected" if rs.is_a?(Integer)&&rmin.is_a?(Integer)&&rs<rmin
   holds << "root_registry_sequence_anchor_invalid" unless rs.is_a?(Integer)&&rmin.is_a?(Integer)
   as=ar["sequence"]; amin=i["minimum_anchor_registry_sequence"]
   bad << "anchor_registry_rollback_detected" if as.is_a?(Integer)&&amin.is_a?(Integer)&&as<amin
   holds << "anchor_registry_sequence_anchor_invalid" unless as.is_a?(Integer)&&amin.is_a?(Integer)
   keys={}
   (roots["keys"].is_a?(Array) ? roots["keys"] : []).each do |k|
    next unless k.is_a?(Hash); id=k["key_id"].to_s
    if id.empty?||keys.key?(id); bad << "root_registry_duplicate_or_missing_key_id"; else keys[id]=k end
   end
   rv=i["revocation_snapshot"].is_a?(Hash) ? i["revocation_snapshot"] : {}
   observed=timestamp(rv["observed_at"]); expires=timestamp(rv["expires_at"])
   holds << "revocation_snapshot_invalid" unless observed&&expires&&rv["revoked_key_ids"].is_a?(Array)
   if now&&observed
    holds << "revocation_snapshot_future_dated" if observed>now
    max=p["max_revocation_age_seconds"].is_a?(Integer) ? p["max_revocation_age_seconds"] : 3600
    holds << "revocation_snapshot_stale" if now-observed>max
   end
   holds << "revocation_snapshot_expired" if now&&expires&&expires<=now
   anchors=ar["anchors"].is_a?(Array) ? ar["anchors"] : []; seen={}
   required=b["required_satellites"].is_a?(Array) ? b["required_satellites"] : []
   holds << "anchor_set_empty" if anchors.empty?
   anchors.each do |a|
    unless a.is_a?(Hash); bad << "anchor_record_invalid"; next end
    id=a["satellite_id"].to_s; bad << "anchor_satellite_missing" if id.empty?
    bad << "anchor_satellite_duplicate:#{id}" if seen[id]; seen[id]=true
    k=keys[a["key_id"].to_s]
    if !k
     holds << "anchor_signing_key_unknown:#{id}"
    elsif rv["revoked_key_ids"].is_a?(Array)&&rv["revoked_key_ids"].include?(a["key_id"])
     bad << "anchor_signing_key_revoked:#{id}"
    elsif k["issuer"]!=a["issuer"]||k["role"]!="anchor_issuer"
     bad << "anchor_issuer_binding_mismatch:#{id}"
    elsif !verify_signature(a,k)
     bad << "anchor_signature_invalid:#{id}"
    else
     verified << id
    end
    %w[generation journal_sequence].each{|f|bad << "anchor_#{f}_invalid:#{id}" unless a[f].is_a?(Integer)&&a[f]>=0}
    %w[checkpoint_digest journal_head_digest].each{|f|bad << "anchor_#{f}_invalid:#{id}" unless a[f].is_a?(String)&&a[f].match?(/\Asha256:[0-9a-f]{64}\z/)}
    at=timestamp(a["observed_at"]); holds << "anchor_timestamp_invalid:#{id}" unless at
    holds << "anchor_timestamp_future_dated:#{id}" if now&&at&&at>now
    bad << "anchor_record_digest_mismatch:#{id}" unless a["record_digest"]==digest(a,["record_digest"])
   end
   coord=b["coordinator"].is_a?(Hash) ? b["coordinator"] : {}; ck=keys[coord["key_id"].to_s]
   if !ck
    holds << "barrier_coordinator_key_unknown"
   elsif ck["role"]!="barrier_coordinator"||ck["issuer"]!=coord["issuer"]
    bad << "barrier_coordinator_identity_mismatch"
   elsif rv["revoked_key_ids"].is_a?(Array)&&rv["revoked_key_ids"].include?(coord["key_id"])
    bad << "barrier_coordinator_key_revoked"
   elsif !verify_signature(b,ck)
    bad << "barrier_coordinator_signature_invalid"
   end
   bt=timestamp(b["issued_at"]); be=timestamp(b["expires_at"])
   holds << "barrier_timestamp_invalid" unless bt
   holds << "barrier_timestamp_future_dated" if now&&bt&&bt>now
   holds << "barrier_attestation_expired" if now&&be&&be<=now
   bad << "barrier_identity_invalid" if b["recovery_id"].to_s.empty?||b["barrier_epoch"].to_s.empty?
   bad << "barrier_satellite_set_invalid" if required.empty?||required.uniq.length!=required.length||required.any?{|x|!x.is_a?(String)||x.empty?}
   missing=required-seen.keys; holds << "barrier_anchor_set_incomplete:#{missing.sort.join(',')}" unless missing.empty?
   extra=seen.keys-required; bad << "unexpected_anchor_satellites:#{extra.sort.join(',')}" unless extra.empty?
   commitments=b["anchor_commitments"].is_a?(Hash) ? b["anchor_commitments"] : {}
   anchors.each do |a|
    next unless a.is_a?(Hash); id=a["satellite_id"]; c=commitments[id]
    if !c.is_a?(Hash); bad << "barrier_anchor_commitment_missing:#{id}"
    elsif c["record_digest"]!=a["record_digest"]||c["generation"]!=a["generation"]||c["journal_sequence"]!=a["journal_sequence"]
     bad << "barrier_anchor_commitment_mismatch:#{id}"
    end
   end
   domains=anchors.filter_map{|a|a["issuer_domain"] if a.is_a?(Hash)&&verified.include?(a["satellite_id"])}.uniq
   quorum=p["minimum_independent_anchor_issuer_domains"].is_a?(Integer) ? p["minimum_independent_anchor_issuer_domains"] : 2
   holds << "independent_anchor_issuer_quorum_not_met" if domains.length<quorum
   holds << "anchor_registry_anchor_count_mismatch" if anchors.length!=required.length
   decision=bad.any? ? "quarantine" : holds.any? ? "hold" : "barrier_attested_for_review"
   report={"schema"=>"acat.independent-trust-roots-barrier-attestation-report","version"=>1,"decision"=>decision,
    "evaluation_time"=>i["evaluation_time"],"root_registry_digest"=>rd,"anchor_registry_digest"=>ad,"root_registry_sequence"=>rs,
    "anchor_registry_sequence"=>as,"required_satellite_count"=>required.length,"verified_anchor_count"=>verified.uniq.length,
    "independent_anchor_issuer_domains"=>domains.sort,"coordinator_signature_checked"=>true,"holds"=>holds.uniq.sort,
    "quarantine_reasons"=>bad.uniq.sort,"authority"=>{"trust_promotion"=>false,"anchor_registry_update"=>false,"root_rotation"=>false,
    "revocation_execution"=>false,"checkpoint_restore"=>false,"rollback_execution"=>false,"event_replay"=>false,"runtime_restart"=>false,
    "provider_calls"=>false,"database_writes"=>false,"production_mutations"=>false,"human_approval_required"=>true}}
   report["report_digest"]=sha(json(report)); report
  end
 end
end
if $PROGRAM_NAME==__FILE__
 puts JSON.pretty_generate(ACAT::IndependentTrustRootsBarrierAttestation.evaluate(JSON.parse(File.read(ARGV.fetch(0)))))
end

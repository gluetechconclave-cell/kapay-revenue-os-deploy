# frozen_string_literal: true
require "json"
require "digest"
require "time"
require "base64"
require "openssl"
module ACAT
  module FederatedRecoveryRollbackProof
    module_function
    def canonical(v)
      case v
      when Hash then v.keys.sort.each_with_object({}){|k,o|o[k]=canonical(v[k])}
      when Array then v.map{|x|canonical(x)}
      else v
      end
    end
    def json(v); JSON.generate(canonical(v)); end
    def sha(v); "sha256:#{Digest::SHA256.hexdigest(v)}"; end
    def time(v); Time.iso8601(v.to_s); rescue ArgumentError,TypeError; nil; end
    def signed_bytes(c); json(c.reject{|k,_|%w[signature checkpoint_digest].include?(k)}); end
    def digest(c); sha(json(c.reject{|k,_|k=="checkpoint_digest"})); end
    def evaluate(i)
      p=i["policy"].is_a?(Hash) ? i["policy"] : {}
      now=time(i["evaluation_time"]); tr=i["trust_registry"].is_a?(Hash) ? i["trust_registry"] : {}
      rv=i["revocation_snapshot"].is_a?(Hash) ? i["revocation_snapshot"] : {}
      m=i["recovery_manifest"].is_a?(Hash) ? i["recovery_manifest"] : {}
      cps=i["checkpoints"].is_a?(Array) ? i["checkpoints"] : []
      anchors=i["trusted_anchors"].is_a?(Hash) ? i["trusted_anchors"] : {}
      holds=[]; bad=[]; verified=[]; seen={}; digests={}; out=[]
      holds << "evaluation_time_invalid" unless now
      bad << "trust_registry_digest_mismatch" unless i["expected_trust_registry_digest"]==sha(json(tr))
      observed=time(rv["observed_at"]); expires=time(rv["expires_at"])
      holds << "revocation_snapshot_invalid" unless observed && expires && rv["revoked_key_ids"].is_a?(Array)
      if now && observed
        holds << "revocation_snapshot_future_dated" if observed>now
        max=p["max_revocation_age_seconds"].is_a?(Integer) ? p["max_revocation_age_seconds"] : 3600
        holds << "revocation_snapshot_stale" if now-observed>max
      end
      holds << "revocation_snapshot_expired" if now && expires && expires<=now
      keys={}
      (tr["keys"].is_a?(Array) ? tr["keys"] : []).each do |k|
        next unless k.is_a?(Hash)
        id=k["key_id"].to_s
        if id.empty? || keys.key?(id); bad << "trust_registry_duplicate_or_missing_key_id"; else keys[id]=k end
      end
      required=m["required_satellites"].is_a?(Array) ? m["required_satellites"] : []
      bad << "recovery_manifest_satellite_set_invalid" if required.empty? || required.uniq.length!=required.length || required.any?{|x|!x.is_a?(String)||x.empty?}
      bad << "recovery_manifest_identity_invalid" if m["recovery_id"].to_s.empty? || m["barrier_epoch"].to_s.empty?
      holds << "checkpoint_set_incomplete" if cps.length!=required.length
      cps.each_with_index do |c,n|
        unless c.is_a?(Hash); bad << "checkpoint_structure_invalid:#{n}"; next end
        id=c["satellite_id"].to_s; label=id.empty? ? n.to_s : id
        bad << "checkpoint_satellite_missing:#{n}" if id.empty?
        bad << "checkpoint_duplicate_satellite:#{id}" if seen[id]
        seen[id]=true
        bad << "checkpoint_satellite_not_in_manifest:#{id}" unless required.include?(id)
        bad << "checkpoint_recovery_id_mismatch:#{label}" unless c["recovery_id"]==m["recovery_id"]
        bad << "checkpoint_barrier_epoch_mismatch:#{label}" unless c["barrier_epoch"]==m["barrier_epoch"]
        gen=c["generation"]; seq=c["journal_sequence"]
        bad << "checkpoint_generation_invalid:#{label}" unless gen.is_a?(Integer)&&gen>0
        bad << "checkpoint_journal_sequence_invalid:#{label}" unless seq.is_a?(Integer)&&seq>=0
        %w[state_digest journal_head_digest policy_digest capability_contract_digest].each{|f|bad<<"checkpoint_#{f}_invalid:#{label}" unless c[f].is_a?(String)&&c[f].match?(/\Asha256:[0-9a-f]{64}\z/)}
        holds << "checkpoint_policy_drift:#{label}" unless i.dig("expected_policy_digests",id)==c["policy_digest"]
        holds << "checkpoint_capability_drift:#{label}" unless i.dig("expected_capability_digests",id)==c["capability_contract_digest"]
        a=anchors[id]
        if !a.is_a?(Hash)
          holds << "trusted_rollback_anchor_missing:#{label}"
        else
          bad << "checkpoint_rollback_detected:#{label}" if gen.is_a?(Integer)&&a["minimum_generation"].is_a?(Integer)&&gen<a["minimum_generation"]
          bad << "journal_rollback_detected:#{label}" if seq.is_a?(Integer)&&a["minimum_journal_sequence"].is_a?(Integer)&&seq<a["minimum_journal_sequence"]
          holds << "trusted_rollback_anchor_invalid:#{label}" unless a["minimum_generation"].is_a?(Integer)&&a["minimum_journal_sequence"].is_a?(Integer)
          bad << "checkpoint_anchor_fork:#{label}" if gen==a["minimum_generation"]&&a["checkpoint_digest"]&&c["checkpoint_digest"]!=a["checkpoint_digest"]
          bad << "journal_anchor_fork:#{label}" if seq==a["minimum_journal_sequence"]&&a["journal_head_digest"]&&c["journal_head_digest"]!=a["journal_head_digest"]
        end
        auth=c["authority"]
        unless auth.is_a?(Hash)&&auth["allowed_capabilities"].is_a?(Array)&&auth["denied_capabilities"].is_a?(Array)
          bad << "checkpoint_authority_snapshot_invalid:#{label}"
        else
          ceiling=i.dig("authority_ceiling",id)
          if !ceiling.is_a?(Hash)||!ceiling["allowed_capabilities"].is_a?(Array)||!ceiling["denied_capabilities"].is_a?(Array)
            holds << "authority_ceiling_missing:#{label}"
          else
            bad << "restored_authority_exceeds_ceiling:#{label}" unless (auth["allowed_capabilities"]-ceiling["allowed_capabilities"]).empty?
            bad << "restored_deny_constraints_weakened:#{label}" unless (ceiling["denied_capabilities"]-auth["denied_capabilities"]).empty?
          end
          %w[production_writes credential_access permission_changes external_dispatch autonomous_execution].each{|f|bad<<"unsafe_authority_flag_enabled:#{label}:#{f}" unless auth[f]==false}
        end
        ts=time(c["created_at"]); holds << "checkpoint_timestamp_invalid:#{label}" unless ts
        holds << "checkpoint_timestamp_future_dated:#{label}" if now&&ts&&ts>now
        kid=c["key_id"].to_s; k=keys[kid]
        if !k
          holds << "checkpoint_issuer_key_unknown:#{label}"
        elsif rv["revoked_key_ids"].is_a?(Array)&&rv["revoked_key_ids"].include?(kid) || k["revoked"]==true
          bad << "checkpoint_issuer_key_revoked:#{label}"
        elsif k["issuer"]!=c["issuer"]||k["provider"]!=c["provider"]||k["algorithm"]!="Ed25519"
          bad << "checkpoint_issuer_binding_mismatch:#{label}"
        else
          from=time(k["valid_from"]); until_t=time(k["valid_until"])
          if !from||!until_t||!ts
            holds << "checkpoint_key_validity_invalid:#{label}"
          elsif ts<from||ts>=until_t
            holds << "checkpoint_key_outside_validity:#{label}"
          else
            begin
              pub=OpenSSL::PKey.read(k["public_key_pem"].to_s)
              sig=Base64.strict_decode64(c.dig("signature","value").to_s)
              ok=c.dig("signature","algorithm")=="Ed25519"&&c.dig("signature","key_id")==kid&&pub.verify(nil,sig,signed_bytes(c))
              bad << "checkpoint_signature_invalid:#{label}" unless ok
              verified << id if ok
            rescue OpenSSL::PKey::PKeyError,OpenSSL::OpenSSLError,ArgumentError,TypeError
              bad << "checkpoint_signature_verification_error:#{label}"
            end
          end
        end
        d=digest(c); bad << "checkpoint_digest_mismatch:#{label}" unless c["checkpoint_digest"]==d
        bad << "checkpoint_duplicate_digest:#{label}" if digests[c["checkpoint_digest"]]
        digests[c["checkpoint_digest"]]=true
        out << {"satellite_id"=>id,"generation"=>gen,"journal_sequence"=>seq,"checkpoint_digest"=>c["checkpoint_digest"],"signature_checked"=>true}
      end
      missing=required-seen.keys; holds << "required_satellites_missing:#{missing.sort.join(',')}" unless missing.empty?
      expected=m["checkpoint_digests"].is_a?(Hash) ? m["checkpoint_digests"] : {}
      required.each do |id|
        cp=out.find{|x|x["satellite_id"]==id}
        holds << "manifest_checkpoint_missing:#{id}" unless cp
        bad << "recovery_manifest_checkpoint_digest_mismatch:#{id}" if cp&&expected[id]!=cp["checkpoint_digest"]
      end
      bad << "cross_satellite_recovery_barrier_conflict" if cps.map{|x|x.is_a?(Hash) ? [x["recovery_id"],x["barrier_epoch"]] : nil}.uniq.length>1
      decision=bad.any? ? "quarantine" : holds.any? ? "hold" : "recovery_coherent_for_review"
      report={"schema"=>"acat.federated-recovery-rollback-proof-report","version"=>1,"decision"=>decision,
        "evaluation_time"=>i["evaluation_time"],"recovery_id"=>m["recovery_id"],"barrier_epoch"=>m["barrier_epoch"],
        "required_satellite_count"=>required.length,"checkpoint_count"=>out.length,
        "cryptographically_verified_checkpoint_count"=>verified.uniq.length,"checkpoints"=>out.sort_by{|x|x["satellite_id"]},
        "holds"=>holds.uniq.sort,"quarantine_reasons"=>bad.uniq.sort,
        "recovery_plan"=>{"mode"=>"review_only","restore_authorized"=>false,"rollback_authorized"=>false,
          "checkpoint_promotion"=>false,"authority_expansion"=>false,"policy_mutation"=>false,"permission_mutation"=>false,
          "event_replay"=>false,"runtime_restart"=>false,"provider_calls"=>false,"database_writes"=>false,
          "production_mutations"=>false,"human_approval_required"=>true}}
      report["report_digest"]=sha(json(report)); report
    end
  end
end
if $PROGRAM_NAME==__FILE__
  puts JSON.pretty_generate(ACAT::FederatedRecoveryRollbackProof.evaluate(JSON.parse(File.read(ARGV.fetch(0)))))
end

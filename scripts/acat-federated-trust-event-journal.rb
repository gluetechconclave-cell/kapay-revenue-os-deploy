#!/usr/bin/env ruby
# frozen_string_literal: true
require "json"
require "digest"
require "time"
require "base64"
require "openssl"
module ACAT
  module FederatedTrustEventJournal
    module_function
    def canonical(v)
      case v
      when Hash then v.keys.sort.each_with_object({}) { |k,o| o[k]=canonical(v[k]) }
      when Array then v.map { |x| canonical(x) }
      else v
      end
    end
    def canonical_json(v) = JSON.generate(canonical(v))
    def sha256(v) = "sha256:#{Digest::SHA256.hexdigest(v)}"
    def digest_event(e) = sha256(canonical_json(e.reject { |k,_| k=="event_digest" }))
    def signed_bytes(e) = canonical_json(e.reject { |k,_| %w[signature event_digest].include?(k) })
    def parse_time(v) = Time.iso8601(v.to_s)

    def evaluate(input)
      policy=input["policy"].is_a?(Hash) ? input["policy"] : {}
      now=(begin parse_time(input["evaluation_time"]) rescue ArgumentError,TypeError; nil end)
      trust=input["trust_registry"].is_a?(Hash) ? input["trust_registry"] : {}
      rev=input["revocation_snapshot"].is_a?(Hash) ? input["revocation_snapshot"] : {}
      journals=input["journals"].is_a?(Array) ? input["journals"] : []
      reasons=[]; quarantine=[]; results=[]; verified=0
      trust_digest=sha256(canonical_json(trust))
      quarantine << "trust_registry_digest_mismatch" unless input["expected_trust_registry_digest"]==trust_digest
      reasons << "evaluation_time_invalid" unless now
      ro=(begin parse_time(rev["observed_at"]) rescue ArgumentError,TypeError; nil end)
      rx=(begin parse_time(rev["expires_at"]) rescue ArgumentError,TypeError; nil end)
      reasons << "revocation_snapshot_invalid" unless ro && rx && rev["revoked_key_ids"].is_a?(Array)
      if now && ro
        reasons << "revocation_snapshot_future_dated" if ro>now
        max_age=policy["max_revocation_age_seconds"].is_a?(Integer) ? policy["max_revocation_age_seconds"] : 3600
        reasons << "revocation_snapshot_stale" if now-ro>max_age
      end
      reasons << "revocation_snapshot_expired" if now && rx && rx<=now
      keys={}
      (trust["keys"].is_a?(Array) ? trust["keys"] : []).each do |k|
        next unless k.is_a?(Hash)
        id=k["key_id"].to_s
        if id.empty? || keys.key?(id); quarantine << "trust_registry_duplicate_or_missing_key_id"
        else keys[id]=k end
      end
      revoked=rev["revoked_key_ids"].is_a?(Array) ? rev["revoked_key_ids"] : []
      ids={}; digests={}; sequences={}; last_by_journal={}
      journals.each_with_index do |journal,ji|
        unless journal.is_a?(Hash) && journal["journal_id"].is_a?(String) && !journal["journal_id"].empty? && journal["events"].is_a?(Array)
          quarantine << "journal_structure_invalid:#{ji}"; next
        end
        jid=journal["journal_id"]; last_seq=nil; last_digest=nil; prior_input_seq=nil
        journal["events"].each_with_index do |e,ei|
          unless e.is_a?(Hash); quarantine << "event_structure_invalid:#{jid}:#{ei}"; next end
          label="#{jid}:#{ei}"; id=e["event_id"].to_s; seq=e["sequence"]
          quarantine << "event_journal_binding_mismatch:#{label}" unless e["journal_id"]==jid
          quarantine << "event_id_missing:#{label}" if id.empty?
          quarantine << "event_replay_duplicate_id:#{id}" if !id.empty? && ids[id]
          ids[id]=true unless id.empty?
          if seq.is_a?(Integer)
            sk="#{jid}:#{seq}"
            quarantine << "journal_fork_duplicate_sequence:#{sk}" if sequences.key?(sk) && sequences[sk]!=e["event_digest"]
            sequences[sk]=e["event_digest"]
            quarantine << "journal_out_of_order:#{jid}:#{seq}" if prior_input_seq && seq<=prior_input_seq
            prior_input_seq=seq
          else
            quarantine << "event_sequence_invalid:#{label}"
          end
          quarantine << "event_type_missing:#{label}" if e["event_type"].to_s.empty?
          quarantine << "event_correlation_missing:#{label}" if e["correlation_id"].to_s.empty?
          quarantine << "event_payload_invalid:#{label}" unless e["payload"].is_a?(Hash)
          ts=(begin parse_time(e["occurred_at"]) rescue ArgumentError,TypeError; nil end)
          reasons << "event_timestamp_invalid:#{label}" unless ts
          reasons << "event_timestamp_future_dated:#{label}" if now && ts && ts>now
          expected=digest_event(e)
          quarantine << "event_digest_mismatch:#{label}" unless e["event_digest"]==expected
          ed=e["event_digest"].to_s
          quarantine << "event_replay_duplicate_digest:#{label}" if !ed.empty? && digests[ed]
          digests[ed]=true unless ed.empty?
          key_id=e["key_id"].to_s; key=keys[key_id]
          if !key
            reasons << "event_issuer_key_unknown:#{label}"
          elsif revoked.include?(key_id) || key["revoked"]==true
            quarantine << "event_issuer_key_revoked:#{label}"
          elsif key["issuer"]!=e["issuer"] || key["provider"]!=e["provider"] || key["algorithm"]!="Ed25519"
            quarantine << "event_issuer_provider_binding_mismatch:#{label}"
          else
            kf=(begin parse_time(key["valid_from"]) rescue ArgumentError,TypeError; nil end)
            ku=(begin parse_time(key["valid_until"]) rescue ArgumentError,TypeError; nil end)
            reasons << "event_key_validity_invalid:#{label}" unless kf && ku
            reasons << "event_key_not_yet_valid:#{label}" if ts && kf && ts<kf
            reasons << "event_key_expired:#{label}" if ts && ku && ts>=ku
            begin
              pub=OpenSSL::PKey.read(key["public_key_pem"].to_s)
              sig=Base64.strict_decode64(e.dig("signature","value").to_s)
              ok=e.dig("signature","algorithm")=="Ed25519" && e.dig("signature","key_id")==key_id && pub.verify(nil,sig,signed_bytes(e))
              quarantine << "event_signature_invalid:#{label}" unless ok
              verified+=1 if ok && kf && ku && ts && kf<=ts && ts<ku
            rescue OpenSSL::PKey::PKeyError,OpenSSL::OpenSSLError,ArgumentError,TypeError
              quarantine << "event_signature_verification_error:#{label}"
            end
          end
          if seq.is_a?(Integer)
            if last_seq.nil?
              reasons << "journal_initial_sequence_gap:#{jid}" if seq!=1
              quarantine << "journal_genesis_link_invalid:#{jid}" if seq==1 && e["previous_event_digest"]!="GENESIS"
            elsif seq>last_seq+1
              reasons << "journal_sequence_gap:#{jid}:#{last_seq+1}-#{seq-1}"
            elsif seq==last_seq+1 && e["previous_event_digest"]!=last_digest
              quarantine << "journal_previous_digest_fork:#{label}"
            elsif seq<=last_seq
              quarantine << "journal_sequence_replay_or_regression:#{label}"
            end
            if last_seq.nil? || seq>last_seq; last_seq=seq; last_digest=ed end
          end
          results << {"journal_id"=>jid,"event_id"=>id.empty? ? nil : id,"sequence"=>seq,"event_digest"=>e["event_digest"],"signature_checked"=>true}
        end
        last_by_journal[jid]={"last_sequence"=>last_seq,"last_event_digest"=>last_digest}
      end
      decision=quarantine.any? ? "quarantine" : reasons.any? ? "hold" : "journal_coherent_for_review"
      report={"schema"=>"acat.federated-trust-event-journal-report","version"=>1,"decision"=>decision,
        "evaluation_time"=>input["evaluation_time"],"journal_count"=>journals.length,"event_count"=>results.length,
        "cryptographically_verified_event_count"=>verified,"journals"=>last_by_journal.sort.to_h,
        "events"=>results.sort_by{|e|[e["journal_id"],e["sequence"].to_i,e["event_id"].to_s]},
        "reasons"=>reasons.uniq.sort,"quarantine_reasons"=>quarantine.uniq.sort,
        "authority"=>{"trust_promoted"=>false,"revocation_executed"=>false,"policy_changed"=>false,"permissions_changed"=>false,
          "event_dispatched"=>false,"database_writes"=>false,"runtime_restarted"=>false,"provider_calls"=>false,
          "production_mutations"=>false,"automatic_execution"=>false,"human_review_required"=>true}}
      report["report_digest"]=sha256(canonical_json(report)); report
    end
  end
end
if $PROGRAM_NAME==__FILE__
  puts JSON.pretty_generate(ACAT::FederatedTrustEventJournal.evaluate(JSON.parse(File.read(ARGV.fetch(0)))))
end

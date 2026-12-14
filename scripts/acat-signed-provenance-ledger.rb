#!/usr/bin/env ruby
# frozen_string_literal: true
require "json"
require "digest"
require "base64"
require "openssl"
require "time"
module ACAT
  module SignedProvenanceLedger
    class ContractError < StandardError; end
    ALGORITHM = "ED25519".freeze
    GENESIS = "sha256:#{'0' * 64}".freeze
    module_function
    # Offline verifier only. No persistence, network, signing or provider calls.
    def verify(entries:, trusted_keys:)
      raise ContractError, "entries must be a non-empty array" unless entries.is_a?(Array) && !entries.empty?
      raise ContractError, "trusted_keys must be a non-empty object" unless trusted_keys.is_a?(Hash) && !trusted_keys.empty?
      previous = GENESIS
      verified = entries.each_with_index.map do |entry, index|
        validate_entry!(entry, index, previous)
        signer = entry.fetch("signer")
        pem = trusted_keys[signer.fetch("key_id")]
        raise ContractError, "untrusted signing key" unless pem.is_a?(String) && !pem.empty?
        key = OpenSSL::PKey.read(pem)
        raise ContractError, "signing key must be Ed25519" unless key.oid == ALGORITHM
        signature = Base64.strict_decode64(signer.fetch("signature"))
        raise ContractError, "signature verification failed" unless key.verify(nil, signature, canonical_json(signing_payload(entry)))
        calculated = "sha256:#{Digest::SHA256.hexdigest(canonical_json(entry.reject { |key, _| key == "entry_digest" }))}"
        raise ContractError, "entry digest mismatch" unless entry["entry_digest"] == calculated
        previous = calculated
        { "sequence" => entry["sequence"], "entry_digest" => calculated, "signature" => "verified" }
      rescue OpenSSL::PKey::PKeyError, ArgumentError, KeyError
        raise ContractError, "invalid signed entry"
      end
      { "contract"=>"acat.signed_provenance_ledger", "version"=>1, "verified_entries"=>verified.length,
        "head_digest"=>previous, "signature_state"=>"verified", "chain_state"=>"valid",
        "mutations"=>false, "execution"=>"not_executed" }
    end
    def signing_payload(entry)
      entry.reject { |key, _| key == "entry_digest" }.merge(
        "signer" => entry.fetch("signer").reject { |key, _| key == "signature" })
    end
    def validate_entry!(entry, index, previous)
      raise ContractError, "entry must be an object" unless entry.is_a?(Hash)
      raise ContractError, "sequence discontinuity" unless entry["sequence"] == index + 1
      raise ContractError, "previous digest mismatch" unless entry["previous_entry_digest"] == previous
      raise ContractError, "provider is not allowlisted" unless %w[github cloudflare supabase].include?(entry["provider"])
      raise ContractError, "resource required" unless entry["resource"].is_a?(String) && !entry["resource"].empty?
      raise ContractError, "invalid evidence digest" unless entry["evidence_digest"].to_s.match?(/\Asha256:[a-f0-9]{64}\z/)
      Time.iso8601(entry.fetch("observed_at"))
      signer = entry.fetch("signer")
      raise ContractError, "invalid signer metadata" unless signer.is_a?(Hash) &&
        signer["algorithm"] == ALGORITHM && signer["key_id"].is_a?(String) &&
        !signer["key_id"].empty? && signer["signature"].is_a?(String) && !signer["signature"].empty?
      raise ContractError, "invalid entry digest" unless entry["entry_digest"].to_s.match?(/\Asha256:[a-f0-9]{64}\z/)
      true
    rescue ArgumentError, KeyError
      raise ContractError, "invalid timestamp or required field"
    end
    def canonical_json(value)
      canonical_value(value).to_json
    end
    def canonical_value(value)
      case value
      when Hash then value.keys.sort.to_h { |key| [key, canonical_value(value[key])] }
      when Array then value.map { |item| canonical_value(item) }
      else value
      end
    end
    private_class_method :canonical_value
  end
end
if $PROGRAM_NAME == __FILE__
  input = JSON.parse($stdin.read)
  puts JSON.pretty_generate(ACAT::SignedProvenanceLedger.verify(
    entries: input.fetch("entries"), trusted_keys: input.fetch("trusted_keys")))
end

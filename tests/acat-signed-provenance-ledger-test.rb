# frozen_string_literal: true
require "minitest/autorun"
require "openssl"
require "base64"
require_relative "../scripts/acat-signed-provenance-ledger"
class ACATSignedProvenanceLedgerTest < Minitest::Test
  KEY_ID = "test-ed25519-2026"
  def setup
    @key = OpenSSL::PKey.generate_key("ED25519")
    @trusted = { KEY_ID => @key.public_to_pem }
  end
  def canonical(value)
    normalized = lambda do |v|
      case v
      when Hash then v.keys.sort.to_h { |k| [k, normalized.call(v[k])] }
      when Array then v.map { |item| normalized.call(item) }
      else v
      end
    end
    normalized.call(value).to_json
  end
  def signed_entry(sequence:, previous:, provider: "github", evidence_char: "a")
    entry = { "sequence"=>sequence, "observed_at"=>"2026-12-14T10:00:00Z",
      "provider"=>provider, "resource"=>"repository", "evidence_digest"=>"sha256:#{evidence_char * 64}",
      "previous_entry_digest"=>previous, "signer"=>{"key_id"=>KEY_ID,"algorithm"=>"ED25519"} }
    payload = entry.reject { |k,_| k=="entry_digest" }.merge("signer"=>entry["signer"])
    entry["signer"]["signature"] = Base64.strict_encode64(@key.sign(nil, canonical(payload)))
    entry["entry_digest"] = "sha256:#{Digest::SHA256.hexdigest(canonical(entry))}"
    entry
  end
  def ledger
    first = signed_entry(sequence:1, previous:ACAT::SignedProvenanceLedger::GENESIS)
    [first, signed_entry(sequence:2, previous:first["entry_digest"], provider:"cloudflare", evidence_char:"b")]
  end
  def verify(entries=ledger, keys=@trusted)
    ACAT::SignedProvenanceLedger.verify(entries:entries, trusted_keys:keys)
  end
  def test_valid_chain_and_signatures
    result=verify
    assert_equal 2,result["verified_entries"]
    assert_equal "verified",result["signature_state"]
    assert_equal "valid",result["chain_state"]
    refute result["mutations"]
  end
  def test_tampered_payload_fails
    entries=ledger; entries[0]["evidence_digest"]="sha256:#{"c"*64}"
    assert_raises(ACAT::SignedProvenanceLedger::ContractError){verify(entries)}
  end
  def test_tampered_signature_fails
    entries=ledger; entries[0]["signer"]["signature"]=Base64.strict_encode64("bad")
    assert_raises(ACAT::SignedProvenanceLedger::ContractError){verify(entries)}
  end
  def test_broken_chain_fails
    entries=ledger; entries[1]["previous_entry_digest"]=ACAT::SignedProvenanceLedger::GENESIS
    assert_raises(ACAT::SignedProvenanceLedger::ContractError){verify(entries)}
  end
  def test_sequence_gap_fails
    entries=ledger; entries[1]["sequence"]=3
    assert_raises(ACAT::SignedProvenanceLedger::ContractError){verify(entries)}
  end
  def test_unknown_key_fails
    assert_raises(ACAT::SignedProvenanceLedger::ContractError){verify(ledger,{})}
  end
  def test_unknown_provider_fails
    entry=signed_entry(sequence:1,previous:ACAT::SignedProvenanceLedger::GENESIS,provider:"other")
    assert_raises(ACAT::SignedProvenanceLedger::ContractError){verify([entry])}
  end
  def test_empty_ledger_fails
    assert_raises(ACAT::SignedProvenanceLedger::ContractError){verify([])}
  end
end

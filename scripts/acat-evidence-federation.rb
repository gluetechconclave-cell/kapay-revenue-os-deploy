#!/usr/bin/env ruby
# frozen_string_literal: true

require "json"
require "digest"
require "time"
require_relative "acat-capability-adapter"

module ACATEvidenceFederation
  MAX_INPUT_BYTES = 1_000_000
  MAX_OBSERVATIONS = 100
  module_function

  def fail!(message)
    raise ArgumentError, message
  end

  def canonical(value)
    case value
    when Hash
      "{" + value.keys.sort.map { |k| JSON.generate(k) + ":" + canonical(value[k]) }.join(",") + "}"
    when Array
      "[" + value.map { |v| canonical(v) }.join(",") + "]"
    else
      JSON.generate(value)
    end
  end

  def build(input)
    fail!("input must be an object") unless input.is_a?(Hash)
    generated_at = input["generated_at"]
    begin
      generated = Time.iso8601(generated_at.to_s).utc
    rescue ArgumentError
      fail!("generated_at must be ISO-8601")
    end
    observations = input["observations"]
    fail!("observations must be an array") unless observations.is_a?(Array)
    fail!("too many observations") if observations.length > MAX_OBSERVATIONS

    seen = {}
    evidence = observations.map do |item|
      fail!("observation must be an object") unless item.is_a?(Hash)
      key = [item["provider"], item["resource"]].join(":")
      fail!("duplicate provider/resource observation: #{key}") if seen[key]
      seen[key] = true
      observed = Time.iso8601(item["observed_at"].to_s).utc
      fail!("observation timestamp is in the future: #{key}") if observed > generated
      fail!("observation is older than 72 hours: #{key}") if generated - observed > 72 * 3600
      ACAT::CapabilityAdapter.normalize(item)
    rescue ACAT::CapabilityAdapter::ContractError => e
      fail!("#{key}: #{e.message}")
    rescue ArgumentError
      fail!("invalid observed_at for #{key}")
    end

    providers = evidence.map { |e| e["provider"] }.uniq.sort
    identity = {
      "schema" => "acat.evidence_federation_snapshot",
      "version" => 1,
      "generated_at" => generated.iso8601,
      "providers" => providers,
      "evidence" => evidence
    }
    digest = Digest::SHA256.hexdigest(canonical(identity))
    identity.merge(
      "snapshot_id" => "sha256:#{digest}",
      "coverage" => {
        "observation_count" => evidence.length,
        "provider_count" => providers.length,
        "by_provider" => providers.to_h { |provider| [provider, evidence.count { |e| e["provider"] == provider }] }
      },
      "execution" => {
        "network_access" => false,
        "credential_access" => false,
        "provider_actions" => false,
        "production_mutations" => false
      }
    )
  end
end

if $PROGRAM_NAME == __FILE__
  begin
    raw = $stdin.read
    raise ArgumentError, "input exceeds 1 MB" if raw.bytesize > ACATEvidenceFederation::MAX_INPUT_BYTES
    puts JSON.pretty_generate(ACATEvidenceFederation.build(JSON.parse(raw)))
  rescue JSON::ParserError => e
    warn "invalid JSON: #{e.message}"
    exit 2
  rescue ArgumentError => e
    warn "ACAT evidence federation: #{e.message}"
    exit 2
  end
end

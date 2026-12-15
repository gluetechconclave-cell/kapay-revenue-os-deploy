# frozen_string_literal: true
require "json"
require "digest"

module ACAT
  module SatelliteAdapterContract
    PROVIDERS = %w[github cloudflare supabase exa tinyfish posthog vercel n8n apps_script telegram admitad rewardful].freeze
    SIDE_EFFECTS = %w[none external irreversible customer_visible security_sensitive].freeze
    SECRET_KEYS = /token|secret|password|credential_value|private_key|api_key/i
    module_function

    def validate(manifest)
      errors = []
      return result(false, ["manifest must be an object"]) unless manifest.is_a?(Hash)
      required = %w[schema_version adapter_id contract_version provider resources capabilities scopes read_only side_effects data_classification_max cost_tier timeout_ms max_retries idempotency evidence_max_age_seconds credential_refs environments enabled]
      missing = required - manifest.keys
      errors << "missing fields: #{missing.join(",")}" unless missing.empty?
      errors << "unsupported schema version" unless manifest["schema_version"] == "1.0"
      errors << "invalid adapter_id" unless manifest["adapter_id"].to_s.match?(/\A[a-z][a-z0-9-]{2,63}\z/)
      errors << "invalid semantic version" unless manifest["contract_version"].to_s.match?(/\A\d+\.\d+\.\d+\z/)
      errors << "unknown provider" unless PROVIDERS.include?(manifest["provider"])
      errors << "resources must be non-empty unique array" unless unique_array?(manifest["resources"], min: 1)
      errors << "capabilities must be non-empty unique array" unless unique_array?(manifest["capabilities"], min: 1)
      errors << "scopes must be unique array" unless unique_array?(manifest["scopes"])
      errors << "wildcard scope prohibited" if Array(manifest["scopes"]).any? { |s| s.include?("*") }
      errors << "side effects invalid" unless unique_array?(manifest["side_effects"]) && (manifest["side_effects"] - SIDE_EFFECTS).empty?
      errors << "read_only must be boolean" unless [true, false].include?(manifest["read_only"])
      if manifest["read_only"] == true && manifest["side_effects"] != ["none"]
        errors << "read-only adapter must declare only none side effects"
      end
      errors << "paid/unknown cost not eligible for v1" unless %w[free existing_quota].include?(manifest["cost_tier"])
      errors << "invalid data classification ceiling" unless %w[public internal confidential restricted].include?(manifest["data_classification_max"])
      errors << "timeout outside bounds" unless manifest["timeout_ms"].is_a?(Integer) && manifest["timeout_ms"].between?(100, 120_000)
      errors << "retry count outside bounds" unless manifest["max_retries"].is_a?(Integer) && manifest["max_retries"].between?(0, 5)
      errors << "invalid idempotency declaration" unless %w[provider_supported adapter_enforced not_supported].include?(manifest["idempotency"])
      errors << "evidence freshness outside bounds" unless manifest["evidence_max_age_seconds"].is_a?(Integer) && manifest["evidence_max_age_seconds"].between?(1, 604_800)
      errors << "credential refs must be names only" unless unique_array?(manifest["credential_refs"]) && Array(manifest["credential_refs"]).all? { |v| v.match?(/\A[a-zA-Z0-9._\/-]+\z/) }
      errors << "environments must be unique array" unless unique_array?(manifest["environments"]) && (manifest["environments"] - %w[development preview staging production]).empty?
      errors << "enabled must default false in v1" unless manifest["enabled"] == false
      errors << "secret-like field detected" if contains_secret_key?(manifest)
      result(errors.empty?, errors, manifest)
    end

    def unique_array?(value, min: 0)
      value.is_a?(Array) && value.length >= min && value.uniq == value
    end

    def contains_secret_key?(value)
      case value
      when Hash
        value.any? { |key, child| key.to_s.match?(SECRET_KEYS) || contains_secret_key?(child) }
      when Array
        value.any? { |child| contains_secret_key?(child) }
      else false
      end
    end

    def result(valid, errors, manifest = nil)
      payload = {"schema_version"=>"1.0","valid"=>valid,"errors"=>errors,
        "execution"=>"not_executed","provider_mutations"=>false}
      payload["adapter_id"] = manifest["adapter_id"] if manifest.is_a?(Hash) && manifest["adapter_id"]
      payload["manifest_digest"] = Digest::SHA256.hexdigest(JSON.generate(canonical(manifest))) if valid
      payload
    end

    def canonical(value)
      case value
      when Hash then value.keys.sort.to_h { |k| [k, canonical(value[k])] }
      when Array then value.map { |v| canonical(v) }
      else value
      end
    end
  end
end

if $PROGRAM_NAME == __FILE__
  begin
    input = JSON.parse(STDIN.read)
    output = ACAT::SatelliteAdapterContract.validate(input)
    puts JSON.pretty_generate(output)
    exit(output["valid"] ? 0 : 1)
  rescue StandardError => e
    warn "invalid input: #{e.class}"
    exit 2
  end
end

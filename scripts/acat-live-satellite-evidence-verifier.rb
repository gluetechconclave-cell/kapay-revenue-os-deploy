# frozen_string_literal: true
require "json"
require "digest"
require "time"

module ACAT
  module LiveSatelliteEvidenceVerifier
    PROVIDERS = %w[github cloudflare supabase].freeze
    MAX_AGE_SECONDS = 86_400
    FUTURE_SKEW_SECONDS = 60
    FORBIDDEN_KEYS = /(?:access[_-]?token|api[_-]?key|authorization|client[_-]?secret|password|private[_-]?key|secret[_-]?value|service[_-]?role)/i
    module_function

    def canonical(value)
      case value
      when Hash
        value.keys.sort.each_with_object({}) { |key, result| result[key] = canonical(value[key]) }
      when Array
        value.map { |item| canonical(item) }
      else
        value
      end
    end

    def digest(value)
      Digest::SHA256.hexdigest(JSON.generate(canonical(value)))
    end

    def validate(batch, now: Time.now.utc)
      errors = []
      return report(false, ["batch_must_be_object"], []) unless batch.is_a?(Hash)
      errors << "unsupported_schema_version" unless batch["schema_version"] == "1.0"
      errors << "observation_batch_id_missing" unless nonblank?(batch["observation_batch_id"])
      batch_time = parse_time(batch["observed_at"])
      errors << "batch_observed_at_invalid" unless batch_time
      observations = batch["observations"]
      unless observations.is_a?(Array) && !observations.empty?
        return report(false, errors + ["observations_must_be_nonempty_array"], [])
      end

      ids = []
      digests = []
      observations.each_with_index do |observation, index|
        prefix = "observations[#{index}]"
        unless observation.is_a?(Hash)
          errors << "#{prefix}_must_be_object"
          next
        end
        id = observation["evidence_id"]
        errors << "#{prefix}_evidence_id_missing" unless nonblank?(id)
        errors << "#{prefix}_duplicate_evidence_id" if nonblank?(id) && ids.include?(id)
        ids << id if nonblank?(id)
        errors << "#{prefix}_provider_unsupported" unless PROVIDERS.include?(observation["provider"])
        %w[resource_type resource_id source_method].each do |field|
          errors << "#{prefix}_#{field}_missing" unless nonblank?(observation[field])
        end
        errors << "#{prefix}_status_not_observed" unless observation["status"] == "observed"
        errors << "#{prefix}_access_not_read_only" unless observation["access_mode"] == "read_only"
        errors << "#{prefix}_facts_must_be_object" unless observation["facts"].is_a?(Hash)
        errors << "#{prefix}_limitations_must_be_array" unless observation["limitations"].is_a?(Array)

        observed = parse_time(observation["observed_at"])
        if observed
          age = now.to_f - observed.to_f
          errors << "#{prefix}_evidence_from_future" if age < -FUTURE_SKEW_SECONDS
          errors << "#{prefix}_evidence_stale" if age > MAX_AGE_SECONDS
          errors << "#{prefix}_batch_time_mismatch" if batch_time && (batch_time - observed).abs > 300
        else
          errors << "#{prefix}_observed_at_invalid"
        end

        if observation["facts"].is_a?(Hash)
          errors << "#{prefix}_sensitive_key_detected" if sensitive_key?(observation["facts"])
        end
        digests << { "evidence_id" => id, "sha256" => digest(observation) } if nonblank?(id)
      end

      report(errors.empty?, errors, digests)
    end

    def report(valid, errors, digests)
      {
        "valid" => valid,
        "decision" => valid ? "candidate_for_human_review" : "hold",
        "authority_granted" => false,
        "execution" => "not_executed",
        "provider_mutations" => false,
        "production_approved" => false,
        "errors" => errors,
        "evidence_digests" => digests
      }
    end

    def sensitive_key?(value)
      case value
      when Hash
        value.any? { |key, child| key.match?(FORBIDDEN_KEYS) || sensitive_key?(child) }
      when Array
        value.any? { |child| sensitive_key?(child) }
      else
        false
      end
    end

    def parse_time(value)
      Time.iso8601(value).utc
    rescue ArgumentError, TypeError
      nil
    end

    def nonblank?(value)
      value.is_a?(String) && !value.strip.empty?
    end
  end
end

if $PROGRAM_NAME == __FILE__
  if ARGV.length != 2 || ARGV[0] != "--verify"
    warn "Usage: ruby scripts/acat-live-satellite-evidence-verifier.rb --verify PATH"
    exit 2
  end
  begin
    batch = JSON.parse(File.read(ARGV[1]))
    result = ACAT::LiveSatelliteEvidenceVerifier.validate(batch)
    puts JSON.pretty_generate(result)
    exit(result["valid"] ? 0 : 1)
  rescue JSON::ParserError, Errno::ENOENT => error
    warn "evidence_input_error: #{error.class}"
    exit 2
  end
end

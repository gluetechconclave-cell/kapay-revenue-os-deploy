#!/usr/bin/env ruby
# frozen_string_literal: true
require "json"
require "digest"
require "time"

module ACAT
  module LiveReadOnlyFederation
    class ContractError < StandardError; end
    PROVIDERS=%w[github cloudflare supabase].freeze
    STATUSES=%w[observed unavailable error].freeze
    SAFE_FACT_KEYS=%w[state status default_branch visibility archived head_sha pr_state workflow_conclusion workflow_name worker_name deployment_id workers_dev_enabled preview_enabled logs_enabled traces_enabled project_status region migration_count issue_count function_name function_status function_version verify_jwt].freeze
    module_function

    # Pure normalizer. No network, credentials, persistence, or provider invocation.
    def normalize(snapshot:, now:, max_age_seconds: 3600)
      raise ContractError,"snapshot must be an object" unless snapshot.is_a?(Hash)
      raise ContractError,"max_age_seconds must be positive integer" unless max_age_seconds.is_a?(Integer) && max_age_seconds.positive?
      instant=parse_time(now)
      observations=Array(snapshot["observations"])
      raise ContractError,"observations must be a non-empty array" if observations.empty?
      normalized=observations.map do |item|
        validate_observation!(item)
        observed=parse_time(item["observed_at"])
        age=(instant-observed).to_i
        raise ContractError,"future evidence is invalid" if age.negative?
        freshness=age<=max_age_seconds ? "fresh" : "stale"
        {
          "provider"=>item["provider"],"resource"=>item["resource"],
          "source_request_id"=>item["source_request_id"],
          "observed_at"=>observed.iso8601,"age_seconds"=>age,
          "freshness"=>freshness,"status"=>item["status"],
          "facts"=>item.fetch("facts",{}),
          "evidence_digest"=>"sha256:#{Digest::SHA256.hexdigest(canonical_json(item))}"
        }
      end
      providers=normalized.map{|o|o["provider"]}.uniq.sort
      stale=normalized.count{|o|o["freshness"]=="stale"}
      errors=normalized.count{|o|o["status"]!="observed"}
      coverage=PROVIDERS.to_h{|p|[p,providers.include?(p)]}
      {
        "contract"=>"acat.live_read_only_federation","version"=>1,
        "generated_at"=>instant.iso8601,"providers_observed"=>providers,
        "provider_coverage"=>coverage,"observation_count"=>normalized.length,
        "fresh_observation_count"=>normalized.length-stale,
        "stale_observation_count"=>stale,"non_observed_count"=>errors,
        "overall_state"=>(stale.positive? || errors.positive? || coverage.values.any?{|v|!v}) ? "degraded" : "observed",
        "execution"=>"not_executed","mutations"=>false,
        "observations"=>normalized
      }
    end

    def validate_observation!(item)
      raise ContractError,"observation must be an object" unless item.is_a?(Hash)
      raise ContractError,"provider not allowlisted" unless PROVIDERS.include?(item["provider"])
      raise ContractError,"resource required" unless item["resource"].is_a?(String) && !item["resource"].empty?
      raise ContractError,"source_request_id required" unless item["source_request_id"].is_a?(String) && !item["source_request_id"].empty?
      raise ContractError,"observed_at required" unless item["observed_at"].is_a?(String)
      raise ContractError,"invalid observation status" unless STATUSES.include?(item["status"])
      raise ContractError,"facts must be object" unless item.fetch("facts",{}).is_a?(Hash)
      forbidden=%w[token secret password authorization cookie api_key access_token refresh_token raw_body]
      keys=item.fetch("facts",{}).keys.map{|k|k.to_s.downcase}
      raise ContractError,"sensitive field name rejected" if (keys & forbidden).any?
      true
    end

    def validate_fact_tree!(value)\n      case value\n      when Hash\n        value.each do |key, child|\n          raise ContractError,"fact key not allowlisted" unless SAFE_FACT_KEYS.include?(key.to_s.downcase)\n          validate_fact_tree!(child)\n        end\n      when Array\n        value.each{|child|validate_fact_tree!(child)}\n      when String, Integer, Float, TrueClass, FalseClass, NilClass\n        true\n      else\n        raise ContractError,"unsupported fact value type"\n      end\n      true\n    end\n\n    def canonical_json(value)
      case value
      when Hash then value.keys.sort.to_h{|k|[k,canonical_value(value[k])]}.to_json
      when Array then value.map{|v|canonical_value(v)}.to_json
      else value.to_json
      end
    end
    def canonical_value(value)
      case value
      when Hash then value.keys.sort.to_h{|k|[k,canonical_value(value[k])]}
      when Array then value.map{|v|canonical_value(v)}
      else value
      end
    end
    def parse_time(value)
      Time.iso8601(value.to_s).utc
    rescue ArgumentError
      raise ContractError,"timestamp must be ISO-8601"
    end
    private_class_method :parse_time
  end
end

if $PROGRAM_NAME == __FILE__
  input=JSON.parse($stdin.read)
  puts JSON.pretty_generate(ACAT::LiveReadOnlyFederation.normalize(
    snapshot:input.fetch("snapshot"),now:input.fetch("now"),
    max_age_seconds:input.fetch("max_age_seconds",3600)))
end

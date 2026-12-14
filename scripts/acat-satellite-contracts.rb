#!/usr/bin/env ruby
# frozen_string_literal: true
require "json"
module ACAT
  module SatelliteContracts
    class ContractError < StandardError; end
    STATUSES = %w[observed_read_only candidate_unverified_in_runtime candidate_domain_isolated].freeze
    EXECUTION = %w[external_tooling_only assistant_side_only not_approved read_only_external_tooling].freeze
    REQUIRED = %w[id provider role status execution data_inputs data_outputs permissions network_access writes human_review cost_status owner].freeze
    module_function
    def validate(doc)
      fail!("root must be an object") unless doc.is_a?(Hash)
      fail!("unsupported schema") unless doc["schema"] == "acat.cognitive_satellite_contracts" && doc["version"] == 1
      p = doc["policy"]
      fail!("policy must deny authority and mutations by default") unless p.is_a?(Hash) && p["default_authority"] == "none" && p["credential_transfer"] == false && p["authority_transfer"] == false && p["provider_mutations"] == false && p["production_mutations"] == false && p["human_approval_for_scope_expansion"] == true && p["unknown_cost_means"] == "not_approved_for_execution"
      items = doc["satellites"]
      fail!("satellites must be a non-empty array") unless items.is_a?(Array) && !items.empty?
      ids = []
      items.each do |item|
        fail!("satellite must be an object") unless item.is_a?(Hash)
        missing = REQUIRED - item.keys
        fail!("missing fields: #{missing.join(',')}") unless missing.empty?
        id = item["id"]
        fail!("invalid or duplicate satellite id") unless id.is_a?(String) && id.match?(/\A[a-z0-9_.-]+\z/) && !ids.include?(id)
        ids << id
        fail!("#{id}: invalid status") unless STATUSES.include?(item["status"])
        fail!("#{id}: invalid execution") unless EXECUTION.include?(item["execution"])
        %w[data_inputs data_outputs permissions].each { |key| fail!("#{id}: invalid #{key}") unless item[key].is_a?(Array) && item[key].all? { |v| v.is_a?(String) && !v.empty? } }
        fail!("#{id}: writes must be false") unless item["writes"] == false
        fail!("#{id}: human review required") unless item["human_review"] == true
        fail!("#{id}: invalid cost status") unless %w[known_free known_paid unknown].include?(item["cost_status"])
        fail!("#{id}: unknown cost not approved for execution") if item["cost_status"] == "unknown" && !%w[external_tooling_only assistant_side_only not_approved].include?(item["execution"])
        if item["provider"] == "binance_coingecko"
          denied = item["explicit_denials"] || []
          %w[trading wallet_access fund_transfer custody].each { |cap| fail!("market data must deny #{cap}") unless denied.include?(cap) }
        end
      end
      { "valid" => true, "satellite_count" => items.length, "ids" => ids }
    end
    def fail!(message); raise ContractError, message; end
    private_class_method :fail!
  end
end
if $PROGRAM_NAME == __FILE__
  begin
    puts JSON.pretty_generate(ACAT::SatelliteContracts.validate(JSON.parse(File.read(ARGV.fetch(0)))))
  rescue KeyError, JSON::ParserError, Errno::ENOENT, ACAT::SatelliteContracts::ContractError => e
    warn "ACAT satellite contracts: #{e.message}"; exit 1
  end
end

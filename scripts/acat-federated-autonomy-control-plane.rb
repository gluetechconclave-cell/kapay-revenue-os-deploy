#!/usr/bin/env ruby
# frozen_string_literal: true
require "json"
require "digest"

module ACATFederatedAutonomyControlPlane
  module_function

  DOMAINS = %w[market_data strategy paper risk execution_adapter reconciliation observability].freeze
  DECISIONS = %w[ready_for_human_review hold quarantine].freeze

  def canonical(value)
    case value
    when Hash then value.keys.sort.each_with_object({}) { |key, out| out[key] = canonical(value[key]) }
    when Array then value.map { |item| canonical(item) }
    else value
    end
  end

  def digest(value)
    Digest::SHA256.hexdigest(JSON.generate(canonical(value)))
  end

  def report(decision, reasons, input = {})
    body = {
      "schema" => "acat.federated-autonomy-control-plane-report",
      "version" => 1,
      "decision" => decision,
      "reasons" => reasons.uniq.sort,
      "domains_checked" => input["evidence"].is_a?(Array) ? input["evidence"].length : 0,
      "authority" => {
        "paper_review_only" => true,
        "testnet_dispatch" => false,
        "live_execution" => false,
        "credentials_accessed" => false,
        "capital_moved" => false,
        "policy_mutation" => false
      }
    }
    body["report_digest"] = digest(body)
    body
  end

  def evaluate(input)
    return report("quarantine", ["invalid_schema_or_version"]) unless input.is_a?(Hash) &&
      input["schema"] == "acat.federated-autonomy-control-plane" && input["version"] == 1
    return report("quarantine", ["invalid_correlation_id"]) unless input["correlation_id"].is_a?(String) &&
      input["correlation_id"].match?(/\A[a-zA-Z0-9._:-]{8,128}\z/)
    return report("quarantine", ["invalid_evidence_array"]) unless input["evidence"].is_a?(Array)

    reasons = []
    seen = {}
    by_domain = {}
    input["evidence"].each_with_index do |item, index|
      unless item.is_a?(Hash) && %w[domain status evidence_digest source_commit observed_at].all? { |key| item.key?(key) }
        reasons << "malformed_evidence_#{index}"
        next
      end
      domain = item["domain"]
      unless DOMAINS.include?(domain)
        reasons << "unknown_domain_#{index}"
        next
      end
      reasons << "duplicate_domain_#{domain}" if by_domain.key?(domain)
      by_domain[domain] = item
      identity = [domain, item["source_commit"], item["evidence_digest"]]
      reasons << "duplicate_evidence_identity_#{domain}" if seen[identity]
      seen[identity] = true
      reasons << "invalid_status_#{domain}" unless %w[pass hold quarantine].include?(item["status"])
      reasons << "invalid_digest_#{domain}" unless item["evidence_digest"].is_a?(String) &&
        item["evidence_digest"].match?(/\Asha256:[0-9a-f]{64}\z/)
      reasons << "invalid_source_commit_#{domain}" unless item["source_commit"].is_a?(String) &&
        item["source_commit"].match?(/\A[0-9a-f]{40}\z/)
      reasons << "invalid_observed_at_#{domain}" unless item["observed_at"].is_a?(Integer) && item["observed_at"] > 0
    end

    missing = DOMAINS - by_domain.keys
    reasons.concat(missing.map { |domain| "missing_domain_#{domain}" })
    statuses = by_domain.values.map { |item| item["status"] }
    reasons << "upstream_quarantine" if statuses.include?("quarantine")
    reasons << "upstream_hold" if statuses.include?("hold")

    decision = if reasons.any? { |reason| reason.start_with?("invalid_", "malformed_", "unknown_", "duplicate_", "upstream_quarantine") }
      "quarantine"
    elsif !missing.empty? || reasons.include?("upstream_hold")
      "hold"
    else
      "ready_for_human_review"
    end
    report(decision, reasons, input)
  end
end

if $PROGRAM_NAME == __FILE__
  input = JSON.parse(STDIN.read)
  puts JSON.generate(ACATFederatedAutonomyControlPlane.evaluate(input))
end
